import assert from 'node:assert/strict';
import test from 'node:test';

test('search results show distinct questions and preserve the selected answer links', async (t) => {
  const previousSecret = process.env.ZHIHU_ACCESS_SECRET;
  process.env.ZHIHU_ACCESS_SECRET = 'test-only';
  t.after(() => {
    if (previousSecret === undefined) delete process.env.ZHIHU_ACCESS_SECRET;
    else process.env.ZHIHU_ACCESS_SECRET = previousSecret;
  });

  const first = 'https://www.zhihu.com/question/123/answer/456?utm_source=demo';
  const second = 'https://www.zhihu.com/question/124/answer/789';
  const third = 'https://www.zhihu.com/question/125';
  const candidates = [
    first,
    'https://www.zhihu.com/question/123/answer/457',
    'https://www.zhihu.com/question/123',
    'https://zhuanlan.zhihu.com/p/999',
    second,
    third,
    'https://www.zhihu.com/question/126/answer/900',
  ];
  t.mock.method(globalThis, 'fetch', async (endpoint) => {
    if (endpoint.pathname.endsWith('/quota')) {
      return Response.json({ Code: 0, Data: [{ APIID: 'zhihu_search', RemainingQuota: 5 }] });
    }
    assert.equal(endpoint.pathname, '/api/v1/content/zhihu_search');
    return Response.json({ Code: 0, Data: { Items: candidates.map((Url, index) => ({
      Url, Title: `问题 ${index + 1}`, AuthorName: `作者 ${index + 1}`, ContentText: '模拟的知乎问答摘要。',
    })) } });
  });
  const { searchZhihu } = await import('./zhihu-search.mjs');
  const results = await searchZhihu('track');
  assert.deepEqual(results.map(({ url }) => url), [first, second, third]);
  assert.deepEqual(results.map(({ author }) => author), ['作者 1', '作者 5', '作者 6']);
});
