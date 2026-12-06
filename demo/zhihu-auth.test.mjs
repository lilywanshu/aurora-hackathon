import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import test from 'node:test';
import { createZhihuAuth } from './zhihu-auth.mjs';

test('Aurora routes use the registered callback and keep tokens out of the browser', async (t) => {
  const callbackUrl = 'https://example.org/aurora-s3/';
  let exchanges = 0;
  const { handle } = createZhihuAuth({
    appId: '1368', appKey: 'fixture-app-key', callbackUrl,
    fetcher: async (url, options) => {
      if (url.endsWith('/access_token')) {
        exchanges++;
        assert.equal(options.body.get('app_id'), '1368');
        assert.equal(options.body.get('app_key'), 'fixture-app-key');
        assert.equal(options.body.get('redirect_uri'), callbackUrl);
        assert.equal(options.body.get('code'), 'fixture-code');
        return Response.json({ access_token: 'fixture-token', expires_in: 1200 });
      }
      assert.equal(url, 'https://openapi.zhihu.com/user');
      assert.equal(options.headers.Authorization, 'Bearer fixture-token');
      return new Response('{"uid":969570047710216201,"fullname":"演示账号","avatar_path":"https://picx.zhimg.com/fixture.jpg","email":"private@example.org"}');
    },
  });
  const server = createServer(async (request, response) => {
    if (!await handle(request, response, request.url.split('?')[0])) response.writeHead(404).end();
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => server.close());
  const origin = 'http://127.0.0.1:' + server.address().port;
  const request = (path, options) => fetch(origin + path, { redirect: 'manual', ...options });
  async function start() {
    const login = await request('/auth/zhihu/login');
    const url = new URL(login.headers.get('location'));
    assert.equal(url.searchParams.get('redirect_uri'), callbackUrl);
    assert.equal(url.searchParams.get('response_type'), 'code');
    const cookie = login.headers.get('set-cookie');
    assert.match(cookie, /Path=\/aurora-s3\/; Max-Age=600; Secure; HttpOnly; SameSite=Lax/);
    return { url, headers: { Cookie: cookie.split(';')[0] } };
  }

  const missing = await start();
  const rejected = await request('/?authorization_code=fixture-code', { headers: missing.headers });
  assert.equal(rejected.headers.get('location'), '/aurora-s3/?zhihu_login=state');
  assert.equal(exchanges, 0);

  const valid = await start();
  const path = '/?authorization_code=fixture-code&state=' + valid.url.searchParams.get('state');
  const loggedIn = await request(path, { headers: valid.headers });
  assert.equal(loggedIn.headers.get('location'), '/aurora-s3/?zhihu_login=success');
  assert.equal(exchanges, 1);
  assert.equal((await request(path, { headers: valid.headers })).headers.get('location'), '/aurora-s3/?zhihu_login=state');
  assert.equal(exchanges, 1);

  const session = loggedIn.headers.getSetCookie().find((entry) => entry.startsWith('aurora_zhihu_session='));
  assert.doesNotMatch(session, /fixture-token|fixture-app-key/);
  const headers = { Cookie: session.split(';')[0] };
  const status = await request('/api/auth/zhihu', { headers });
  const { sessionTag, ...publicStatus } = await status.json();
  assert.match(sessionTag, /^[a-zA-Z0-9_-]{43}$/);
  assert.notEqual(sessionTag, session.split(';')[0].split('=')[1]);
  assert.deepEqual(publicStatus, { configured: true, user: { name: '演示账号', avatar: 'https://picx.zhimg.com/fixture.jpg' } });
  assert.equal((await request('/auth/zhihu/logout', { method: 'POST', headers: { ...headers, Origin: 'https://unrelated.example.org' } })).status, 403);
  assert.equal((await request('/auth/zhihu/logout', { method: 'POST', headers: { ...headers, Origin: 'https://example.org' } })).status, 204);
  assert.deepEqual(await (await request('/api/auth/zhihu', { headers })).json(), { configured: true, user: null, sessionTag: null });
});
