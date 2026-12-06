import { createHash, randomBytes, randomInt, timingSafeEqual } from 'node:crypto';
import { HistoryError, historyAccount, readHistoryBody, sendHistoryError } from './chat-history-api.mjs';

const root = '/api/desktop/link';
const pendingLifetime = 5 * 60 * 1000;
const connectedLifetime = 30 * 24 * 60 * 60 * 1000;
const pending = new Map();

function digest(key) {
  return createHash('sha256').update(key).digest('hex');
}

function readKeyHash(request) {
  const token = request.headers.authorization?.match(/^Bearer ([A-Za-z0-9_-]{43})$/)?.[1];
  if (!token) throw new HistoryError(401, 'desktop-link-required');
  return digest(token);
}

export function desktopOwner(request, store) {
  const keyHash = readKeyHash(request);
  const owner = store?.desktopOwner(keyHash);
  if (!owner) throw new HistoryError(401, 'desktop-link-required');
  return owner;
}

export async function handleDesktopLink(request, response, route, store, auth, send) {
  if (route !== root && route !== root + '/confirm') return false;
  try {
    if (!store || !auth.configured) throw new HistoryError(503, 'history-unavailable');
    if (route.endsWith('/confirm') && request.method === 'POST') {
      const account = historyAccount(request, auth, store);
      const { id, code } = (await readHistoryBody(request)) ?? {};
      const pair = typeof id === 'string' ? pending.get(id) : null;
      if (!pair || pair.expiresAt <= Date.now()) throw new HistoryError(410, 'desktop-link-expired');
      if (typeof code !== 'string' || !/^\d{8}$/.test(code) ||
        !timingSafeEqual(Buffer.from(code), Buffer.from(pair.code))) {
        if (++pair.attempts >= 5) pending.delete(id);
        throw new HistoryError(400, 'desktop-code-invalid');
      }
      store.linkDesktop(pair.keyHash, account, Date.now() + connectedLifetime);
      pending.delete(id);
      send(response, 200, { linked: true });
    } else if (route === root && request.method === 'POST') {
      if (request.headers.origin || request.headers['sec-fetch-site']) throw new HistoryError(403, 'desktop-client-required');
      request.resume();
      const now = Date.now();
      for (const [id, entry] of pending) if (entry.expiresAt <= now) pending.delete(id);
      if (pending.size >= 256) throw new HistoryError(429, 'too-many-pending-links');
      const id = randomBytes(16).toString('base64url');
      const key = randomBytes(32).toString('base64url');
      const code = String(randomInt(100000000)).padStart(8, '0');
      pending.set(id, { keyHash: digest(key), code, attempts: 0, expiresAt: now + pendingLifetime });
      send(response, 201, { id, key, code, expiresIn: pendingLifetime / 1000 });
    } else if (route === root && request.method === 'GET') {
      desktopOwner(request, store);
      send(response, 200, { linked: true });
    } else if (route === root && request.method === 'DELETE') {
      store.unlinkDesktop(readKeyHash(request));
      send(response, 200, { linked: false });
    } else {
      throw new HistoryError(405, 'method-not-allowed');
    }
  } catch (error) {
    request.resume();
    sendHistoryError(response, send, error);
  }
  return true;
}
