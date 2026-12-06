import { completedStory } from './stories.mjs';

export const validChatId = (id) => typeof id === 'string' &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(id);

export class HistoryError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

export function sendHistoryError(response, send, error) {
  if (response.destroyed) return;
  if (error instanceof HistoryError) send(response, error.status, { error: error.code });
  else {
    console.error('Chat history operation failed', error?.code ?? error?.name);
    send(response, 503, { error: 'history-unavailable' });
  }
}

export function historyAccount(request, auth, store, mutation = true) {
  const account = auth.accountFor(request);
  if (!account) throw new HistoryError(401, 'sign-in-required');
  if (mutation && !auth.sameOrigin(request)) throw new HistoryError(403, 'same-origin-required');
  if (!store) throw new HistoryError(503, 'history-unavailable');
  return account;
}

export function historyTicket(ticket, startTurnId) {
  if (startTurnId != null) {
    if (ticket != null || !validChatId(startTurnId)) throw new HistoryError(400, 'invalid-turn');
    return { id: null, revision: 0, turnId: startTurnId };
  }
  if (!validChatId(ticket?.id) || !validChatId(ticket?.turnId) ||
    !Number.isSafeInteger(ticket?.revision) || ticket.revision < 0) {
    throw new HistoryError(400, 'invalid-turn');
  }
  return ticket;
}

const root = '/api/chat-history';

export async function readHistoryBody(request) {
  if (!request.headers['content-type']?.startsWith('application/json')) throw new HistoryError(415, 'json-required');
  const chunks = [];
  let length = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    length += chunk.length;
    if (length > 4096) throw new HistoryError(413, 'body-too-large');
    chunks.push(chunk);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw new HistoryError(400, 'invalid-json'); }
}

function positiveInteger(value) {
  const number = Number(value);
  if (!Number.isSafeInteger(number) || number <= 0) throw new HistoryError(400, 'invalid-cursor');
  return number;
}

export async function handleChatHistory(request, response, route, store, auth, send) {
  if (route !== root && !route?.startsWith(root + '/')) return false;
  const id = route === root ? null : route.slice(root.length + 1);
  const method = request.method;
  try {
    if (id !== null && !validChatId(id)) throw new HistoryError(404, 'not-found');
    if (method !== 'GET' && !(id ? method === 'PATCH' : method === 'POST')) {
      throw new HistoryError(405, 'method-not-allowed');
    }
    const account = historyAccount(request, auth, store, method !== 'GET');
    if (method === 'GET') {
      const query = new URLSearchParams(request.url.split('?')[1]);
      if (id) {
        send(response, 200, store.read(account, id, query.has('before') ? positiveInteger(query.get('before')) : null));
      } else {
        let before = null;
        if (query.has('beforeTime') || query.has('beforeId')) {
          const cursorId = query.get('beforeId');
          if (!validChatId(cursorId)) throw new HistoryError(400, 'invalid-cursor');
          before = { id: cursorId, updatedAt: positiveInteger(query.get('beforeTime')) };
        }
        send(response, 200, store.summaries(account, before));
      }
    } else {
      const body = await readHistoryBody(request);
      if (method === 'POST') {
        if (body?.story != null && !completedStory(body.story)) throw new HistoryError(400, 'invalid-story');
        const story = body?.story ? { id: body.story.id, choices: body.story.choices } : null;
        send(response, 201, { conversation: store.start(account, story) });
      } else {
        const title = typeof body?.title === 'string' ? body.title.replace(/\s+/g, ' ').trim() : '';
        if (!title || [...title].length > 60) throw new HistoryError(400, 'invalid-title');
        send(response, 200, { conversation: store.changeTitle(account, id, title) });
      }
    }
  } catch (error) {
    request.resume();
    sendHistoryError(response, send, error);
  }
  return true;
}
