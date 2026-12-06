import { createHash, randomUUID } from 'node:crypto';
import { mkdirSync, chmodSync } from 'node:fs';
import { dirname } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

import { HistoryError } from './chat-history-api.mjs';

export function accountKey(account) {
  return createHash('sha256').update('aurora-chat-history\0' + account).digest('hex');
}

function publicConversation({ id, title, revision, updatedAt, origin }) {
  return { id, title, revision, updatedAt, origin };
}

function publicTurn(row) {
  return {
    id: row.id, sequence: row.sequence, content: row.content,
    reply: { text: row.reply, source: row.source, ...JSON.parse(row.details) },
    companion: row.companion,
  };
}

function autoTitle(text) {
  const title = text.split(/\r?\n/).find((line) => line.trim())?.trim() ?? text.trim();
  const characters = [...title.replace(/\s+/g, ' ')];
  return characters.slice(0, 28).join('') + (characters.length > 28 ? '…' : '');
}

export function createChatHistory(path) {
  if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true, mode: 0o700 });
  const db = new DatabaseSync(path);
  if (path !== ':memory:') chmodSync(path, 0o600);

  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA busy_timeout = 5000;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS conversations (
      id TEXT PRIMARY KEY NOT NULL,
      owner TEXT NOT NULL,
      title TEXT,
      revision INTEGER NOT NULL DEFAULT 0,
      story TEXT,
      origin TEXT NOT NULL DEFAULT 'web',
      updatedAt INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS conversations_owner_last
      ON conversations(owner, updatedAt DESC, id DESC);
    CREATE TABLE IF NOT EXISTS chat_turns (
      conversation TEXT NOT NULL REFERENCES conversations(id),
      sequence INTEGER NOT NULL,
      id TEXT NOT NULL,
      content TEXT NOT NULL,
      reply TEXT NOT NULL,
      companion TEXT NOT NULL,
      source TEXT NOT NULL,
      details TEXT NOT NULL,
      PRIMARY KEY (conversation, sequence),
      UNIQUE (conversation, id)
    ) STRICT;
    CREATE TABLE IF NOT EXISTS desktop_links (
      keyHash TEXT PRIMARY KEY NOT NULL,
      owner TEXT NOT NULL,
      expiresAt INTEGER NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS desktop_links_expiry ON desktop_links(expiresAt);
    CREATE INDEX IF NOT EXISTS chat_turns_first_id ON chat_turns(id) WHERE sequence = 1;
  `);

  if (!db.prepare('PRAGMA table_info(conversations)').all().some(({ name }) => name === 'origin')) {
    db.exec("ALTER TABLE conversations ADD COLUMN origin TEXT NOT NULL DEFAULT 'web'");
  }
  const addDevice = db.prepare('INSERT INTO desktop_links (keyHash, owner, expiresAt) VALUES (?, ?, ?)');
  const linkedDevice = db.prepare('SELECT owner FROM desktop_links WHERE keyHash = ? AND expiresAt > ?');
  const removeDevice = db.prepare('DELETE FROM desktop_links WHERE keyHash = ?');
  const removeExpiredDevices = db.prepare('DELETE FROM desktop_links WHERE expiresAt <= ?');

  const get = db.prepare('SELECT * FROM conversations WHERE owner = ? AND id = ?');
  const list = db.prepare(`
    SELECT id, title, revision, updatedAt, origin FROM conversations
    WHERE owner = ? AND (updatedAt, id) < (?, ?)
    ORDER BY updatedAt DESC, id DESC LIMIT 21
  `);
  const insert = db.prepare('INSERT INTO conversations (id, owner, story, updatedAt, origin) VALUES (?, ?, ?, ?, ?)');
  const rename = db.prepare('UPDATE conversations SET title = ? WHERE owner = ? AND id = ?');
  const getTurns = db.prepare(`
    SELECT * FROM chat_turns WHERE conversation = ? AND sequence < ?
    ORDER BY sequence DESC LIMIT 41
  `);
  const context = db.prepare(`
    SELECT content, reply, companion FROM chat_turns
    WHERE conversation = ? AND source IN ('model', 'script') ORDER BY sequence DESC LIMIT 4
  `);
  const findStarted = db.prepare(`
    SELECT c.* FROM chat_turns t JOIN conversations c ON c.id = t.conversation
    WHERE t.id = ? AND t.sequence = 1 AND c.owner = ? AND c.origin = ?
  `);
  const findTurn = db.prepare('SELECT * FROM chat_turns WHERE conversation = ? AND id = ?');
  const addTurn = db.prepare(`
    INSERT INTO chat_turns (conversation, sequence, id, content, reply, companion, source, details)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
  `);
  const advance = db.prepare(`
    UPDATE conversations SET revision = ?, title = COALESCE(title, ?), story = ?, updatedAt = ?
    WHERE owner = ? AND id = ? AND revision = ?
  `);

  function requireConversation(owner, id) {
    const row = get.get(owner, id);
    if (!row) throw new HistoryError(404, 'not-found');
    return row;
  }

  function createConversation(owner, story, origin = 'web') {
    const id = randomUUID();
    insert.run(id, owner, story ? JSON.stringify(story) : null, Date.now(), origin);
    return requireConversation(owner, id);
  }

  function start(account, story) {
    return publicConversation(createConversation(accountKey(account), story));
  }

  function summaries(account, before) {
    const rows = list.all(accountKey(account), before?.updatedAt ?? Number.MAX_SAFE_INTEGER, before?.id ?? 'z');
    const more = rows.length > 20;
    if (more) rows.pop();
    const last = rows.at(-1);
    return { conversations: rows.map(publicConversation), next: more ? { id: last.id, updatedAt: last.updatedAt } : null };
  }

  function read(account, id, before) {
    const conversation = requireConversation(accountKey(account), id);
    const rows = getTurns.all(id, before ?? Number.MAX_SAFE_INTEGER);
    const more = rows.length > 40;
    if (more) rows.pop();
    const next = more ? rows.at(-1).sequence : null;
    return {
      conversation: publicConversation(conversation),
      story: conversation.story ? JSON.parse(conversation.story) : null,
      turns: rows.reverse().map(publicTurn),
      next,
    };
  }

  function changeTitle(account, id, title) {
    const owner = accountKey(account);
    if (!rename.run(title, owner, id).changes) throw new HistoryError(404, 'not-found');
    return publicConversation(requireConversation(owner, id));
  }

  function resolveTurn(owner, ticket, content, companion, origin) {
    const conversation = ticket.id ? requireConversation(owner, ticket.id) : findStarted.get(ticket.turnId, owner, origin);
    if (!conversation) return { previous: null, conversation: null };
    if (origin === 'desktop' && conversation.origin !== 'desktop') throw new HistoryError(404, 'not-found');
    const previous = findTurn.get(conversation.id, ticket.turnId);
    if (previous) {
      if (previous.content !== content || previous.companion !== companion) throw new HistoryError(409, 'conflict');
      return { previous, conversation };
    }
    if (conversation.revision !== ticket.revision) throw new HistoryError(409, 'conflict');
    return { previous: null, conversation };
  }

  function prepare(owner, ticket, content, companion, origin) {
    const { previous, conversation } = resolveTurn(owner, ticket, content, companion, origin);
    if (previous) return { savedReply: { ...publicTurn(previous).reply, conversation: { ...publicConversation(conversation), revision: previous.sequence } } };
    const messages = (conversation ? context.all(conversation.id) : []).reverse().flatMap((turn) => [
      { role: 'user', content: turn.content },
      { role: 'assistant', content: turn.reply, companion: turn.companion },
    ]);
    return { messages };
  }

  function save(owner, ticket, content, companion, reply, story, origin) {
    db.exec('BEGIN IMMEDIATE');
    try {
      const { previous, conversation } = resolveTurn(owner, ticket, content, companion, origin);
      if (previous) {
        db.exec('COMMIT');
        return { ...publicTurn(previous).reply, conversation: { ...publicConversation(conversation), revision: previous.sequence } };
      }
      const { id } = conversation ?? createConversation(owner, story, origin);
      const sequence = ticket.revision + 1;
      const { text, source, ...details } = reply;
      addTurn.run(id, sequence, ticket.turnId, content, text, companion, source, JSON.stringify(details));
      advance.run(sequence, autoTitle(content), story ? JSON.stringify(story) : null, Date.now(), owner, id, ticket.revision);
      const updated = publicConversation(requireConversation(owner, id));
      db.exec('COMMIT');
      return { ...reply, conversation: updated };
    } catch (error) {
      db.exec('ROLLBACK');
      throw error;
    }
  }

  function linkDesktop(keyHash, account, expiresAt) {
    removeExpiredDevices.run(Date.now());
    addDevice.run(keyHash, accountKey(account), expiresAt);
  }

  return {
    start, summaries, read, changeTitle, prepare, save, linkDesktop,
    desktopOwner: (keyHash) => linkedDevice.get(keyHash, Date.now())?.owner ?? null,
    unlinkDesktop: (keyHash) => { removeDevice.run(keyHash); },
    close: () => db.close(),
  };
}
