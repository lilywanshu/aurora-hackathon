import { zhihuTopics } from './zhihu-topics.mjs';

const accessSecret = process.env.ZHIHU_ACCESS_SECRET?.trim();
const cache = new Map();
const resultLifetime = 4 * 60 * 60 * 1000;
const retryDelay = 60 * 1000;
const zhihuApi = 'https://developer.zhihu.com/api/v1/';
const quotaDayFormat = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' });
let searchQueue = Promise.resolve();
let searchesQueued = 0;
let quotaDay;
let remainingToday = Infinity;

function plainText(value) {
  return typeof value === 'string' ? value.replace(/<\/?[a-z][^>]*>/gi, '').replace(/\s+/g, ' ').trim() : '';
}

async function requestZhihu(path, params, signal) {
  const endpoint = new URL(path, zhihuApi);
  endpoint.search = new URLSearchParams(params);
  const response = await fetch(endpoint, {
    redirect: 'error',
    signal,
    headers: {
      Authorization: `Bearer ${accessSecret}`,
      'X-Request-Timestamp': String(Math.floor(Date.now() / 1000)),
      'Content-Type': 'application/json',
    },
  });
  if (!response.ok) return null;
  const data = await response.json();
  return data?.Code === 0 ? data.Data : null;
}

async function fetchResults(query, signal) {
  const day = quotaDayFormat.format(new Date());
  if (day !== quotaDay) {
    quotaDay = day;
    remainingToday = Infinity;
  }
  if (remainingToday === 0) return null;
  const quotas = await requestZhihu('quota', { APIIDs: 'zhihu_search' }, signal);
  const remaining = Array.isArray(quotas)
    ? quotas.find((quota) => quota?.APIID === 'zhihu_search')?.RemainingQuota
    : null;
  if (!Number.isSafeInteger(remaining) || remaining <= 0 || quotaDayFormat.format(new Date()) !== day) return null;
  // Count each attempted search locally in case the provider has not updated its quota yet.
  remainingToday = Math.min(remainingToday, remaining) - 1;
  const data = await requestZhihu('content/zhihu_search', { Query: query, Count: '10' }, signal);
  if (!Array.isArray(data?.Items)) return null;

  const results = new Map();
  for (const item of data.Items) {
    const link = URL.parse(item?.Url ?? '');
    if (link?.protocol !== 'https:' || link.hostname !== 'www.zhihu.com' || link.username || link.password ||
      !/^\/question\/\d+(?:\/answer\/\d+)?\/?$/.test(link.pathname) || results.has(link.pathname)) continue;
    const title = plainText(item.Title);
    const author = plainText(item.AuthorName);
    const summary = plainText(item.ContentText);
    if (!title || !author || !summary) continue;
    results.set(link.pathname, {
      title,
      author,
      summary: summary.length > 180 ? `${summary.slice(0, 180)}…` : summary,
      url: link.href,
    });
    if (results.size === 3) break;
  }
  return [...results.values()];
}

function queueSearch(query, clientSignal) {
  if (!accessSecret || searchesQueued >= 6) return Promise.resolve(null);
  const deadline = AbortSignal.timeout(5500);
  const signal = clientSignal ? AbortSignal.any([deadline, clientSignal]) : deadline;
  searchesQueued++;
  const result = searchQueue.then(() => fetchResults(query, signal)).catch(() => null).finally(() => { searchesQueued--; });
  searchQueue = result;
  return result;
}

export function searchZhihu(topic) {
  if (!accessSecret) return null;
  const existing = cache.get(topic);
  if (existing && existing.expiresAt > Date.now()) return existing.result;
  const entry = { expiresAt: Infinity };
  entry.result = queueSearch(zhihuTopics[topic]).then((items) => {
    entry.expiresAt = Date.now() + (items ? resultLifetime : retryDelay);
    return items;
  });
  cache.set(topic, entry);
  return entry.result;
}

export function searchZhihuMessage(message, signal) {
  return queueSearch(message.replace(/\s+/g, ' ').trim(), signal);
}
