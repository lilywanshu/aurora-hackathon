import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';

const provider = 'https://openapi.zhihu.com';
const pendingCookie = 'aurora_zhihu_pending';
const sessionCookie = 'aurora_zhihu_session';
const maxEntries = 1000;
const loginLifetime = 600;
const sessionLifetime = 8 * 60 * 60;
const nonce = () => randomBytes(32).toString('base64url');

function cookieValue(request, name) {
  return (request.headers.cookie ?? '').split(';').map((entry) => entry.trim())
    .find((entry) => entry.startsWith(name + '='))?.slice(name.length + 1);
}

function discardExpired(store) {
  const now = Date.now();
  for (const [id, item] of store) {
    if (item.expiresAt <= now) store.delete(id);
  }
}

function stateMatches(expected, actual) {
  if (!expected || typeof actual !== 'string' || !/^[\w-]{43}$/.test(actual)) return false;
  return timingSafeEqual(Buffer.from(expected), Buffer.from(actual));
}

async function providerJson(fetcher, path, options) {
  const upstream = await fetcher(provider + path, {
    ...options, redirect: 'error', signal: AbortSignal.timeout(9000),
  });
  if (!upstream.ok) throw new Error('Zhihu request failed');
  return JSON.parse(await upstream.text(), (_key, value, context) => {
    if (typeof value === 'number' && !Number.isSafeInteger(value) && /^\d+$/.test(context?.source ?? '')) return context.source;
    return value;
  });
}

function avatarUrl(value) {
  const url = typeof value === 'string' ? URL.parse(value) : null;
  if (url?.protocol !== 'https:' || url.username || url.password || url.port ||
      !(url.hostname === 'zhimg.com' || url.hostname.endsWith('.zhimg.com'))) return null;
  return url.href;
}

function userFromResponse(payload) {
  const status = payload?.code ?? payload?.Code;
  if (status != null && !['0', '20000'].includes(String(status))) throw new Error('Zhihu did not return an identity');
  const info = payload?.data ?? payload?.Data ?? payload?.user ?? payload;
  const id = typeof info?.hash_id === 'string' && info.hash_id.trim()
    ? info.hash_id : /^\d{1,20}$/.test(String(info?.uid ?? '')) ? String(info.uid) : null;
  if (!id) throw new Error('Zhihu did not return an identity');
  const label = info.fullname ?? info.name ?? info.Fullname;
  return {
    id,
    name: typeof label === 'string' && label.trim() ? label.trim().slice(0, 80) : '知乎用户',
    avatar: avatarUrl(info.avatar_path ?? info.avatar_url ?? info.AvatarUrl),
  };
}

export function createZhihuAuth({ appId, appKey, callbackUrl, fetcher = fetch }) {
  const callback = typeof callbackUrl === 'string' ? URL.parse(callbackUrl) : null;
  const dedicatedCallback = '/auth/zhihu/callback';
  const configured = Boolean(/^\d+$/.test(appId ?? '') && appKey && callback?.protocol === 'https:' &&
    !callback.username && !callback.password && !callback.search && !callback.hash &&
    (callback.pathname.endsWith('/') || callback.pathname.endsWith(dedicatedCallback)));
  const hasDedicatedCallback = configured && callback.pathname.endsWith(dedicatedCallback);
  const basePath = configured
    ? hasDedicatedCallback ? callback.pathname.slice(0, -dedicatedCallback.length) + '/' : callback.pathname
    : '/';
  const pending = new Map();
  const sessions = new Map();

  const cookie = (name, value, maxAge) =>
    name + '=' + value + '; Path=' + basePath + '; Max-Age=' + maxAge + '; Secure; HttpOnly; SameSite=Lax';

  function redirect(response, destination, cookies = []) {
    response.writeHead(303, {
      Location: destination,
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'no-referrer',
      ...(cookies.length ? { 'Set-Cookie': cookies } : {}),
    });
    response.end();
  }

  function finish(response, message, cookies = []) {
    redirect(response, basePath + '?zhihu_login=' + message, [cookie(pendingCookie, '', 0), ...cookies]);
  }

  function currentSession(request) {
    const id = cookieValue(request, sessionCookie);
    const session = sessions.get(id);
    if (session && session.expiresAt > Date.now()) return session;
    sessions.delete(id);
    return null;
  }

  function sameOrigin(request) {
    const site = request.headers['sec-fetch-site'];
    const origin = request.headers.origin;
    return Boolean(configured && site !== 'cross-site' &&
      (origin ? origin === callback.origin : site === 'same-origin'));
  }

  function sendStatus(response, request) {
    const session = currentSession(request);
    const user = session?.user;
    response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'private, no-store' });
    response.end(JSON.stringify({
      configured,
      user: user ? { name: user.name, avatar: user.avatar } : null,
      sessionTag: session?.tag ?? null,
    }));
  }

  async function handle(request, response, route) {
    if (request.method === 'GET' && route === '/api/auth/zhihu') {
      sendStatus(response, request);
      return true;
    }

    if (request.method === 'GET' && route === '/auth/zhihu/login') {
      if (!configured) {
        redirect(response, '../../?zhihu_login=setup');
        return true;
      }
      discardExpired(pending);
      pending.delete(cookieValue(request, pendingCookie));
      if (pending.size >= maxEntries) {
        finish(response, 'busy');
        return true;
      }
      const id = nonce();
      const state = nonce();
      pending.set(id, { state, expiresAt: Date.now() + loginLifetime * 1000 });
      const authorize = new URL('/authorize', provider);
      authorize.search = new URLSearchParams({
        app_id: appId, redirect_uri: callback.href, response_type: 'code', state,
      });
      redirect(response, authorize.href, [cookie(pendingCookie, id, loginLifetime)]);
      return true;
    }

    if (request.method === 'POST' && route === '/auth/zhihu/logout') {
      if (!sameOrigin(request)) {
        response.writeHead(403, { 'Cache-Control': 'no-store' }).end();
      } else {
        sessions.delete(cookieValue(request, sessionCookie));
        response.writeHead(204, { 'Cache-Control': 'no-store', 'Set-Cookie': cookie(sessionCookie, '', 0) }).end();
      }
      return true;
    }

    const callbackRoute = hasDedicatedCallback ? dedicatedCallback : '/';
    if (!configured || request.method !== 'GET' || route !== callbackRoute) return false;
    const query = new URL(request.url, callback.origin).searchParams;
    const code = query.get('authorization_code') || query.get('code');
    if (!code && !query.has('error') && route === '/') return false;
    const attemptId = cookieValue(request, pendingCookie);
    const attempt = pending.get(attemptId);
    pending.delete(attemptId);
    if (!attempt || attempt.expiresAt <= Date.now() || !stateMatches(attempt.state, query.get('state'))) {
      finish(response, 'state');
      return true;
    }
    if (!code || code.length > 4096 || query.has('error')) {
      finish(response, 'cancelled');
      return true;
    }

    try {
      const payload = await providerJson(fetcher, '/access_token', {
        method: 'POST',
        body: new URLSearchParams({ app_id: appId, app_key: appKey, code, grant_type: 'authorization_code', redirect_uri: callback.href }),
      });
      const access = payload?.data ?? payload?.Data ?? payload;
      const token = access?.access_token;
      const lifetime = Math.min(sessionLifetime, Math.floor(Number(access?.expires_in)));
      if (typeof token !== 'string' || !token.trim() || !Number.isFinite(lifetime) || lifetime < 1) throw new Error('No usable Zhihu token');
      const user = userFromResponse(await providerJson(fetcher, '/user', { headers: { Authorization: 'Bearer ' + token } }));
      discardExpired(sessions);
      sessions.delete(cookieValue(request, sessionCookie));
      if (sessions.size >= maxEntries) {
        finish(response, 'busy');
        return true;
      }
      const sessionId = nonce();
      const tag = createHash('sha256').update(sessionId).digest('base64url');
      sessions.set(sessionId, { user, tag, expiresAt: Date.now() + lifetime * 1000 });
      finish(response, 'success', [cookie(sessionCookie, sessionId, lifetime)]);
    } catch {
      finish(response, 'upstream');
    }
    return true;
  }
  return { configured, handle, sameOrigin, accountFor: (request) => currentSession(request)?.user.id ?? null };
}
