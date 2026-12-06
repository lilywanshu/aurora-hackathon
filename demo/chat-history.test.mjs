import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { DatabaseSync } from 'node:sqlite';
import { accountKey, createChatHistory } from './chat-history-store.mjs';

test('saved chats are private, survive restart, and keep the identity of each companion', async (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'aurora-test-'));
  const path = join(dir, 'chat.sqlite3');
  const base = 'https://test.example.org';
  Object.assign(process.env, {
    PORT: '0', HOST: '127.0.0.1', AURORA_CHAT_HISTORY_DB: path,
    ZHIHU_OAUTH_APP_ID: '200', ZHIHU_OAUTH_APP_KEY: 'fake-oauth-key',
    ZHIHU_OAUTH_REDIRECT_URI: base + '/', DEEPSEEK_API_KEY: 'fake-chat-key',
  });
  const localFetch = globalThis.fetch;
  let modelCalls = 0;
  let modelAvailable = true;
  globalThis.fetch = async (url, options) => {
    if (url === 'https://openapi.zhihu.com/access_token') {
      return Response.json({ access_token: options.body.get('code'), expires_in: 1200 });
    }
    if (url === 'https://openapi.zhihu.com/user') {
      const id = options.headers.Authorization.split(' ')[1];
      return Response.json({ hash_id: id, fullname: '演示用户' });
    }
    assert.equal(url, 'https://api.deepseek.com/chat/completions');
    modelCalls++;
    if (!modelAvailable) return Response.json({ choices: [] });
    if (modelCalls === 2) {
      const prompt = JSON.parse(options.body);
      assert.ok(prompt.messages.some(({ content }) => content === '今天想聊聊学习'));
    }
    return Response.json({ choices: [{ finish_reason: 'stop', message: { content: '可以先从你想说的那一件事聊起。' } }] });
  };
  t.after(() => { globalThis.fetch = localFetch; rmSync(dir, { recursive: true, force: true }); });
  const { server } = await import('./server.mjs');
  if (!server.listening) await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const local = 'http://127.0.0.1:' + server.address().port;
  const request = (route, options = {}) => localFetch(local + route, { redirect: 'manual', ...options });

  async function signIn(id) {
    const login = await request('/auth/zhihu/login');
    const state = new URL(login.headers.get('location')).searchParams.get('state');
    const callback = await request('/?' + new URLSearchParams({ code: id, state }), {
      headers: { Cookie: login.headers.get('set-cookie').split(';')[0] },
    });
    const session = callback.headers.getSetCookie().find((entry) => entry.startsWith('aurora_zhihu_session='));
    assert.ok(session);
    return { Cookie: session.split(';')[0], Origin: base, 'Content-Type': 'application/json' };
  }
  const root = '/api/chat-history';
  const alice = await signIn('fixture-alice');
  const bob = await signIn('fixture-bob');
  assert.equal((await request(root)).status, 401);
  assert.equal((await request(root, { method: 'POST', headers: { ...alice, Origin: 'https://other.test' }, body: '{}' })).status, 403);

  const start = await request(root, { method: 'POST', headers: alice, body: '{}' });
  assert.equal(start.status, 201);
  const { conversation } = await start.json();
  const thread = root + '/' + conversation.id;
  assert.equal((await request(thread, { headers: bob })).status, 404);
  assert.equal((await request(thread, { method: 'PATCH', headers: bob, body: '{"title":"越权改名"}' })).status, 404);

  function send(content, companion, revision, turnId = randomUUID(), headers = alice) {
    const body = JSON.stringify({
      messages: [{ role: 'user', content }], companion,
      conversation: { id: conversation.id, revision, turnId },
    });
    return request('/api/chat', { method: 'POST', body, headers });
  }

  const first = randomUUID();
  assert.equal((await send('今天想聊聊学习', 'kanshan', 0, first, bob)).status, 404);
  assert.equal((await send('今天想聊聊学习', 'kanshan', 0, first)).status, 200);
  assert.equal((await send('今天想聊聊学习', 'kanshan', 0, first)).status, 200);
  assert.equal(modelCalls, 1);
  assert.equal((await send('另外一条消息', 'kanshan', 0)).status, 409);
  assert.equal((await send('我想从作业说起', 'cloud', 1)).status, 200);
  assert.equal((await (await send('今天吃什么', 'cloud', 2)).json()).source, 'daily');
  assert.equal(modelCalls, 2);

  const rename = await request(thread, { method: 'PATCH', headers: alice, body: '{"title":"学习安排"}' });
  assert.equal((await rename.json()).conversation.title, '学习安排');
  const loaded = await (await request(thread, { headers: await signIn('fixture-alice') })).json();
  assert.deepEqual(loaded.turns.map(({ companion }) => companion), ['kanshan', 'cloud', 'cloud']);
  assert.equal(loaded.turns[0].content, '今天想聊聊学习');
  assert.equal(loaded.conversation.revision, 3);
  assert.deepEqual((await (await request(root, { headers: bob })).json()).conversations, []);

  const reopened = createChatHistory(path);
  try {
    assert.deepEqual(reopened.read('fixture-alice', conversation.id), loaded);
    assert.equal(reopened.summaries('fixture-alice').conversations[0].title, '学习安排');
  } finally {
    reopened.close();
  }

  const newTurn = randomUUID();
  const startAutomatically = (headers, content = '聊聊社团') => request('/api/chat', {
    method: 'POST', headers, body: JSON.stringify({
      startTurnId: newTurn,
      messages: [{ role: 'user', content }],
      companion: 'cloud',
    }),
  });
  assert.equal((await startAutomatically({ 'Content-Type': 'application/json' })).status, 401);
  assert.equal((await startAutomatically({ ...bob, Origin: 'https://other.test' })).status, 403);

  modelAvailable = false;
  assert.equal((await startAutomatically(bob)).status, 502);
  assert.deepEqual((await (await request(root, { headers: bob })).json()).conversations, []);
  modelAvailable = true;

  const [firstAuto, repeatAuto] = await Promise.all([startAutomatically(bob), startAutomatically(bob)]);
  assert.equal(firstAuto.status, 200);
  assert.equal(repeatAuto.status, 200);
  const autoChat = (await firstAuto.json()).conversation;
  assert.deepEqual((await repeatAuto.json()).conversation, autoChat);
  assert.equal(autoChat.title, '聊聊社团');
  assert.equal(autoChat.revision, 1);

  const continued = await request('/api/chat', {
    method: 'POST', headers: bob,
    body: JSON.stringify({
      messages: [{ role: 'user', content: '想先打个招呼' }],
      companion: 'kanshan',
      conversation: { id: autoChat.id, revision: 1, turnId: randomUUID() },
    }),
  });
  assert.equal(continued.status, 200);
  const autoRoute = root + '/' + autoChat.id;
  assert.equal((await request(autoRoute, { headers: alice })).status, 404);
  const { turns: savedTurns } = await (await request(autoRoute, { headers: bob })).json();
  assert.equal(savedTurns.length, 2);
  assert.deepEqual(savedTurns.map(({ content }) => content), ['聊聊社团', '想先打个招呼']);
  const list = (await (await request(root, { headers: bob })).json()).conversations;
  assert.equal(list.length, 1);
  assert.equal(list[0].id, autoChat.id);
  assert.equal(list[0].revision, 2);
  assert.equal((await startAutomatically(bob, '重复的编号')).status, 409);


  const connect = '/api/desktop/link';
  const desktopRoute = '/api/desktop/chat';
  const startDevice = await request(connect, { method: 'POST' });
  assert.equal(startDevice.status, 201);
  const pair = await startDevice.json();
  const native = { Authorization: 'Bearer ' + pair.key, 'Content-Type': 'application/json' };
  const confirm = (headers, code) => request(connect + '/confirm', {
    method: 'POST', headers, body: JSON.stringify({ id: pair.id, code }),
  });
  const desktopStartId = randomUUID();
  const desktopPrompt = JSON.stringify({
    messages: [{ role: 'user', content: '想练习社团开场。\n我也想聊下节课。' }],
    companion: 'cloud', intent: 'listen', startTurnId: desktopStartId,
  });
  assert.equal((await request(connect, { headers: native })).status, 401);
  assert.equal((await request(desktopRoute, { method: 'POST', headers: native, body: desktopPrompt })).status, 401);
  assert.equal((await confirm({}, pair.code)).status, 401);
  assert.equal((await confirm({ ...alice, Origin: 'https://other.test' }, pair.code)).status, 403);
  assert.equal((await confirm(alice, pair.code === '00000000' ? '00000001' : '00000000')).status, 400);
  assert.equal((await confirm(alice, pair.code)).status, 200);
  assert.equal((await confirm(bob, pair.code)).status, 410);
  assert.equal((await request(connect, { headers: native })).status, 200);
  assert.equal((await request(root, { headers: native })).status, 401);

  const desktopResult = await request(desktopRoute, { method: 'POST', headers: native, body: desktopPrompt });
  assert.equal(desktopResult.status, 200);
  const desktopConversation = (await desktopResult.json()).conversation;
  assert.equal(desktopConversation.title, '想练习社团开场。');
  assert.equal(desktopConversation.origin, 'desktop');
  assert.notEqual(desktopConversation.id, conversation.id);
  const repeatedDesktop = await request(desktopRoute, { method: 'POST', headers: native, body: desktopPrompt });
  assert.deepEqual((await repeatedDesktop.json()).conversation, desktopConversation);

  const currentItems = (await (await request(root, { headers: alice })).json()).conversations;
  assert.equal(currentItems.length, 2);
  assert.equal(currentItems.find((item) => item.id === conversation.id).origin, 'web');
  assert.ok(currentItems.some((item) => item.id === desktopConversation.id && item.origin === 'desktop'));
  const desktopPath = root + '/' + desktopConversation.id;
  assert.equal((await request(desktopPath, { headers: alice })).status, 200);
  assert.equal((await request(desktopPath, { headers: bob })).status, 404);

  function continueFromDesktop(id, revision) {
    const body = JSON.stringify({
      messages: [{ role: 'user', content: '再练习一句' }], companion: 'kanshan',
      conversation: { id, revision, turnId: randomUUID() },
    });
    return request(desktopRoute, { method: 'POST', headers: native, body });
  }
  assert.equal((await continueFromDesktop(conversation.id, 3)).status, 404);
  const nextDeviceTurn = await continueFromDesktop(desktopConversation.id, 1);
  assert.equal(nextDeviceTurn.status, 200);
  assert.equal((await nextDeviceTurn.json()).conversation.revision, 2);
  const deviceRename = await request(desktopPath, { method: 'PATCH', headers: alice, body: '{"title":"开场练习"}' });
  assert.equal((await deviceRename.json()).conversation.title, '开场练习');

  assert.equal((await request(connect, { method: 'DELETE', headers: native })).status, 200);
  assert.equal((await request(connect, { headers: native })).status, 401);
  assert.equal((await continueFromDesktop(desktopConversation.id, 2)).status, 401);
  assert.equal((await request(desktopPath, { headers: alice })).status, 200);

});


test('chat history migration preserves existing web conversations', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'aurora-history-migration-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const path = join(dir, 'chat.sqlite3');
  const db = new DatabaseSync(path);
  db.exec(`
    CREATE TABLE conversations (
      id TEXT PRIMARY KEY NOT NULL, owner TEXT NOT NULL, title TEXT,
      revision INTEGER NOT NULL DEFAULT 0, story TEXT, updatedAt INTEGER NOT NULL
    ) STRICT;
  `);
  const id = randomUUID();
  db.prepare('INSERT INTO conversations (id, owner, title, updatedAt) VALUES (?, ?, ?, ?)').run(
    id, accountKey('fixture-legacy'), '原来的网页聊天', 1,
  );
  db.close();

  const migrated = createChatHistory(path);
  try {
    assert.deepEqual(migrated.summaries('fixture-legacy').conversations[0], {
      id, title: '原来的网页聊天', origin: 'web', revision: 0, updatedAt: 1,
    });
  } finally {
    migrated.close();
  }
});
