import { createServer } from 'node:http';
import { execFile } from 'node:child_process';
import { createReadStream, existsSync, mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { readFile, stat } from 'node:fs/promises';
import { pipeline } from 'node:stream/promises';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { opening, readPath, scriptedReply } from './scenario.mjs';
import { completedStory } from './stories.mjs';
import { companionFor, isCompanion } from './companions.mjs';
import { chatInstructions } from './chat-prompt.mjs';
import { advancePet, initialPet, petAction, restorePet, settlePet } from './pet.mjs';
import { dailyKind, suggestions } from './daily.mjs';
import { outfitWeather, weatherCities, windowWeather } from './weather.mjs';
import { defaultDesktopLook, isDesktopLookPatch, wardrobeImages } from './wardrobe.mjs';
import { zhihuTopics } from './zhihu-topics.mjs';
import { searchZhihu, searchZhihuMessage } from './zhihu-search.mjs';
import { createZhihuAuth } from './zhihu-auth.mjs';
import { handleChatHistory, historyAccount, historyTicket, HistoryError, sendHistoryError } from './chat-history-api.mjs';
import { desktopOwner, handleDesktopLink } from './desktop-link-api.mjs';

const assets = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/index.html', ['index.html', 'text/html; charset=utf-8']],
  ['/style.css', ['style.css', 'text/css; charset=utf-8']],
  ['/app.mjs', ['app.mjs', 'text/javascript; charset=utf-8']],
  ['/desktop-link.mjs', ['desktop-link.mjs', 'text/javascript; charset=utf-8']],
  ['/chat-history.mjs', ['chat-history.mjs', 'text/javascript; charset=utf-8']],
  ['/zhihu-account.mjs', ['zhihu-account.mjs', 'text/javascript; charset=utf-8']],
  ['/scenario.mjs', ['scenario.mjs', 'text/javascript; charset=utf-8']],
  ['/story.mjs', ['story.mjs', 'text/javascript; charset=utf-8']],
  ['/stories.mjs', ['stories.mjs', 'text/javascript; charset=utf-8']],
  ['/reflection.mjs', ['reflection.mjs', 'text/javascript; charset=utf-8']],
  ['/companions.mjs', ['companions.mjs', 'text/javascript; charset=utf-8']],
  ['/cloud-greeting.mjs', ['cloud-greeting.mjs', 'text/javascript; charset=utf-8']],
  ['/experience.mjs', ['experience.mjs', 'text/javascript; charset=utf-8']],
  ['/preferences.mjs', ['preferences.mjs', 'text/javascript; charset=utf-8']],
  ['/zhihu-topics.mjs', ['zhihu-topics.mjs', 'text/javascript; charset=utf-8']],
  ['/vendor/opencc-cn2t.mjs', ['vendor/opencc-cn2t.mjs', 'text/javascript; charset=utf-8']],
  ['/vendor/opencc-LICENSE.txt', ['vendor/opencc-LICENSE.txt', 'text/plain; charset=utf-8']],
  ['/daily.mjs', ['daily.mjs', 'text/javascript; charset=utf-8']],
  ['/pet.mjs', ['pet.mjs', 'text/javascript; charset=utf-8']],
  ['/wardrobe.mjs', ['wardrobe.mjs', 'text/javascript; charset=utf-8']],
  ['/wardrobe.css', ['wardrobe.css', 'text/css; charset=utf-8']],
  ['/assets/aurora-icon.png', ['assets/aurora-icon.png', 'image/png']],
  ...wardrobeImages.map((file) => [`/${file}`, [file, 'image/webp']]),
  ...['campus-home', 'story-choices', 'pyd-reflection', 'free-chat', 'wardrobe'].map((name) => {
    const file = `assets/guide/${name}.jpg`;
    return [`/${file}`, [file, 'image/jpeg']];
  }),
  ...['work', 'music', 'rest', 'companion', 'chat', 'easter-eggs', 'weather-rain', 'weather-snow'].map((state) => {
    const file = `assets/guide/desktop-${state}.png`;
    return [`/${file}`, [file, 'image/png']];
  }),
  ['/assets/cloud-resting.webp', ['assets/cloud-resting.webp', 'image/webp']],
  ['/assets/tuanyun-views.webp', ['assets/tuanyun-views.webp', 'image/webp']],
  ['/assets/kanshan-idle.gif', ['assets/kanshan-idle.gif', 'image/gif']],
  ['/assets/kanshan-hello.gif', ['assets/kanshan-hello.gif', 'image/gif']],
  ['/assets/kanshan-computer.gif', ['assets/kanshan-computer.gif', 'image/gif']],
  ['/assets/kanshan-still.jpg', ['assets/kanshan-still.jpg', 'image/jpeg']],
  ['/assets/kanshan-nap.gif', ['assets/kanshan-nap.gif', 'image/gif']],
  ['/assets/kanshan-think-once.gif', ['assets/kanshan-think-once.gif', 'image/gif']],
  ['/assets/kanshan-sleep-open.png', ['assets/kanshan-sleep-open.png', 'image/png']],
  ['/assets/kanshan-sleep-closed.png', ['assets/kanshan-sleep-closed.png', 'image/png']],
  ['/assets/kanshan-sleep-yawn.png', ['assets/kanshan-sleep-yawn.png', 'image/png']],
  ['/assets/kanshan-sleep-crouch.png', ['assets/kanshan-sleep-crouch.png', 'image/png']],
  ['/assets/kanshan-sleep-curled.png', ['assets/kanshan-sleep-curled.png', 'image/png']],
  ['/assets/kanshan-sleep-motion.png', ['assets/kanshan-sleep-motion.png', 'image/png']],
  ['/assets/kanshan-sleeping.png', ['assets/kanshan-sleep-closed.png', 'image/png']],
  ['/assets/kanshan-wander.gif', ['assets/kanshan-wander.gif', 'image/gif']],
  ['/assets/kanshan-ball.gif', ['assets/kanshan-ball.gif', 'image/gif']],
]);
const modelUrl = process.env.AURORA_MODEL_BASE_URL;
const modelName = process.env.AURORA_MODEL;
const modelKey = process.env.AURORA_MODEL_KEY;
const localModelHosts = new Set(['127.0.0.1', 'localhost', '[::1]']);
const providerUrl = modelUrl && URL.canParse(modelUrl) ? new URL(modelUrl) : null;
const scenarioModel = providerUrl && modelName
  ? { url: `${providerUrl.href.replace(/\/+$/, '')}/chat/completions`, name: modelName, key: modelKey }
  : null;
const deepSeekKey = process.env.DEEPSEEK_API_KEY?.trim();
const deepSeek = deepSeekKey ? {
  url: 'https://api.deepseek.com/chat/completions',
  name: 'deepseek-flash',
  key: deepSeekKey,
  parameters: { thinking: { type: 'enabled' }, temperature: 0.4, top_p: 1, max_tokens: 3000 },
} : null;
const localChatModel = providerUrl && ['http:', 'https:'].includes(providerUrl.protocol)
  && localModelHosts.has(providerUrl.hostname) ? scenarioModel : null;
const chatModel = deepSeek ?? localChatModel;
const modelEnabled = Boolean(scenarioModel);
const chatEnabled = Boolean(chatModel);
const chatProvider = deepSeek ? 'deepseek' : localChatModel ? 'local' : null;
const zhihuAuth = createZhihuAuth({
  appId: process.env.ZHIHU_OAUTH_APP_ID,
  appKey: process.env.ZHIHU_OAUTH_APP_KEY,
  callbackUrl: process.env.ZHIHU_OAUTH_REDIRECT_URI,
});
const historyPath = process.env.AURORA_CHAT_HISTORY_DB;
const historyStorage = historyPath ? await import('./chat-history-store.mjs') : null;
const chatHistory = historyStorage?.createChatHistory(historyPath);
const responses = new Map();
const openApp = promisify(execFile);
const desktopDownload = process.env.AURORA_DESKTOP_DOWNLOAD;
const desktopDownloadPath = '/downloads/aurora-buddy-macos.zip';
const desktopApp = fileURLToPath(new URL('../desktop/build/Aurora Buddy.app', import.meta.url));
const appearanceFile = process.env.AURORA_APPEARANCE_FILE ??
  join(homedir(), 'Library', 'Application Support', 'Aurora Buddy', 'appearance.json');
const weatherPlaces = new Set(['auto', ...weatherCities.map(({ id }) => id)]);
let appearance = { ...defaultDesktopLook };
try {
  const stored = JSON.parse(readFileSync(appearanceFile, 'utf8'));
  if (isDesktopLookPatch(stored, weatherPlaces)) appearance = { ...appearance, ...stored };
} catch { /* The default appearance is usable without saved preferences. */ }

function saveAppearance(patch) {
  const next = { ...appearance, ...patch };
  const temporary = `${appearanceFile}.${process.pid}.tmp`;
  mkdirSync(dirname(appearanceFile), { recursive: true });
  try {
    writeFileSync(temporary, JSON.stringify(next), { mode: 0o600 });
    renameSync(temporary, appearanceFile);
  } finally {
    if (existsSync(temporary)) unlinkSync(temporary);
  }
  appearance = next;
  return next;
}
let pet = initialPet;
if (process.env.AURORA_PET_RESUME) {
  try { pet = restorePet(JSON.parse(process.env.AURORA_PET_RESUME)); } catch { /* discard invalid local snapshot */ }
}
const headers = {
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Content-Security-Policy': "default-src 'self'; style-src 'self'; img-src 'self' data: https://zhimg.com https://*.zhimg.com; object-src 'none'; base-uri 'none'; frame-ancestors 'none'",
};

function send(response, status, body) {
  response.writeHead(status, { ...headers, 'Content-Type': 'application/json; charset=utf-8' });
  response.end(JSON.stringify(body));
}

function localOrigin(request) {
  if (!['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(request.socket.remoteAddress)) return null;
  const origin = URL.parse(`http://${request.headers.host ?? ''}`);
  return origin && localModelHosts.has(origin.hostname) ? origin.origin : null;
}

async function complete(messages, { timeout, maxTokens, signal, provider = scenarioModel }) {
  if (!provider) return '';
  const deadline = AbortSignal.timeout(timeout);
  const modelResponse = await fetch(provider.url, {
    method: 'POST',
    redirect: 'error',
    headers: {
      'Content-Type': 'application/json',
      ...(provider.key ? { Authorization: `Bearer ${provider.key}` } : {}),
    },
    signal: signal ? AbortSignal.any([deadline, signal]) : deadline,
    body: JSON.stringify({
      model: provider.name,
      messages,
      temperature: 0,
      max_tokens: maxTokens,
      ...provider.parameters,
    }),
  }).catch(() => null);
  if (!modelResponse?.ok) return '';
  const result = await modelResponse.json().catch(() => null);
  const choice = result?.choices?.[0];
  return choice?.finish_reason === 'stop' && typeof choice.message?.content === 'string' ? choice.message.content.trim() : '';
}

async function generate(history, companion) {
  const turn = history.at(-1);
  const fallback = scriptedReply(turn, companion);
  if (!modelEnabled || !turn.guidance) return fallback;
  const earlierLines = history.length === 1 ? [] : [opening, ...history.slice(1, -1).map(({ line }) => line)];
  const reply = await complete([
    {
      role: 'system',
      content: `你是 Aurora 里的${companion.name}。${companion.voice} 用第二人称“你”陪一位虚构大学生聊学习、心情或小组合作。根据本轮指引，用自己的话写 1 到 2 句简短自然的简体中文。聚焦学生刚说的话，保留事实、时态和选择。尚未完成的计划请用“你打算”或类似表述。只写回应，不提问、不诊断、不夸奖、不安排新任务、不使用“我”。`,
    },
    {
      role: 'user',
      content: `前文：${earlierLines.join('\n') || '（对话刚开始）'}\n学生刚说：${turn.line ?? opening}\n本轮指引：${turn.guidance}`,
    },
  ], { timeout: 14_000, maxTokens: 140 });
  const invalidFormat = reply.length < 24 || reply.length > 130 || !reply.includes('你');
  const disallowedPhrasing = /[我?？<>\n]|https?:|^(?:Aurora|回复|学生)[：:]|需要治疗|一定会|可以减少.{0,8}挫败|成绩.{0,4}(?:没有|没能)(?:提高|进步)|继续努力|试试看|比什么都强/;
  const planConfirmed = !turn.plan || /打算|准备|决定|计划|你.{0,8}(?:想|选)|你.{0,12}定在/.test(reply);
  if (invalidFormat || disallowedPhrasing.test(reply) || !planConfirmed || !turn.evidence.every((pattern) => pattern.test(reply))) {
    return fallback;
  }
  return { text: reply, source: 'model' };
}

const speakerName = '(?:[刘劉]?看山|[团團][云雲])';
const speakerPrefix = new RegExp(String.raw`^(?:(?:【\s*${speakerName}\s*】|\[\s*${speakerName}\s*\])\s*[:：]?\s*|${speakerName}\s*[:：]\s*)+`);

function chatText(text) {
  return text.trim().replace(speakerPrefix, '');
}

function readChat(body, currentCompanion) {
  const messages = body?.messages;
  if (!Array.isArray(messages) || messages.length > 9 || messages.length % 2 !== 1) return null;
  const valid = messages.every((message, index) => (
    message && message.role === (index % 2 === 0 ? 'user' : 'assistant') &&
    typeof message.content === 'string' && message.content.trim().length > 0 &&
    message.content.length <= (message.role === 'user' ? 360 : 500)
  ));
  if (!valid) return null;
  const history = messages.map(({ role, content, companion }) => {
    const text = role === 'assistant' ? chatText(content) || content.trim() : content.trim();
    const label = role === 'assistant' && isCompanion(companion) && companion !== currentCompanion.id
      ? `【${companionFor(companion).name}】` : '';
    return { role, content: label + text };
  });
  let size = history.reduce((bytes, message) => bytes + Buffer.byteLength(message.content), 0);
  while (size > 1400 && history.length > 1) {
    size -= history.splice(0, 2).reduce((bytes, message) => bytes + Buffer.byteLength(message.content), 0);
  }
  return history;
}

const listeningPrompt = '\n学生这会儿想倾诉。优先遵循安全指引；日常倾诉时只写一两句承接感受的话。不问问题，不给建议，不引导他做下一步。';
const nextStepPrompt = '\n学生想一起想一个下一步。回应他明确提到的一件事，然后帮助他把问题缩到一个做得到的行动。最多问一个贴合具体细节的问题，邀请他自己选择。学生已经选好行动时，简短确认即可，不追加问题。';
const listenOnly = /只想.{0,6}(?:[倾傾][诉訴]|[说說説](?:一)?[说說説]|吐槽|有人[听聽]|[说說説]出[来來])|先[听聽]我[说說説]|不想[复復][盘盤]|不用追[问問]|[别別]追[问問]|(?:不需要|先不用|[别別][给給])(?:[给給]我)?建[议議]/;
const stepRequested = /一起想一步|下一步.{0,5}怎[么麼麽样樣]|(?:陪我|[帮幫]我)想.{0,5}(?:一步|[办辦]法)/;
const listeningOverreach = /[？?（(]|(?:建议你|要不要|愿不愿|愿意.{0,5}说说|可以.{0,6}想想|试试看|错得离谱)/;

async function dailySuggestion(request, kind, previous = [], selectedPlace) {
  if (kind === 'meal') return suggestions(kind, null, previous);
  const local = Boolean(localOrigin(request));
  const place = selectedPlace ?? (local ? appearance.weatherPlace ?? 'auto' : null);
  const { weather, location } = await outfitWeather(place, local);
  return { ...suggestions(kind, weather, previous), location, window: windowWeather(weather) };
}

export const server = createServer(async (request, response) => {
  const route = request.url?.split('?')[0];
  if (await zhihuAuth.handle(request, response, route)) return;
  if (await handleDesktopLink(request, response, route, chatHistory, zhihuAuth, send)) return;
  if (await handleChatHistory(request, response, route, chatHistory, zhihuAuth, send)) return;

  if (['GET', 'HEAD'].includes(request.method) && route === desktopDownloadPath) {
    const file = desktopDownload && await stat(desktopDownload).catch(() => null);
    if (!file?.isFile()) {
      send(response, 404, { error: 'Mac preview unavailable' });
      return;
    }
    response.writeHead(200, {
      'Content-Type': 'application/zip',
      'Content-Disposition': 'attachment; filename="aurora-buddy-macos.zip"',
      'Content-Length': file.size,
      'Cache-Control': 'public, max-age=3600',
      'X-Content-Type-Options': 'nosniff',
    });
    if (request.method === 'HEAD') response.end();
    else await pipeline(createReadStream(desktopDownload), response).catch(() => {});
    return;
  }

  if (request.method === 'GET' && assets.has(route)) {
    const [file, type] = assets.get(route);
    try {
      const content = await readFile(new URL(file, import.meta.url));
      const cache = type.startsWith('image/') ? { 'Cache-Control': 'public, max-age=86400' } : {};
      response.writeHead(200, { ...headers, ...cache, 'Content-Type': type });
      response.end(content);
    } catch {
      send(response, 500, { error: 'Preview file unavailable' });
    }
    return;
  }

  if (request.method === 'GET' && route === '/api/status') {
    const local = Boolean(localOrigin(request));
    send(response, 200, { modelEnabled, chatEnabled, chatProvider, localPet: local, desktopEnabled: local && process.platform === 'darwin' && existsSync(desktopApp), desktopDownload: Boolean(desktopDownload && existsSync(desktopDownload)) });
    return;
  }

  if (request.method === 'GET' && route === '/api/zhihu-search') {
    const topic = new URLSearchParams(request.url.split('?')[1]).get('topic');
    if (!Object.hasOwn(zhihuTopics, topic)) {
      send(response, 400, { error: 'Unknown search topic' });
      return;
    }
    const items = await searchZhihu(topic);
    if (response.destroyed) return;
    send(response, items ? 200 : 503, { items: items ?? [] });
    return;
  }

  if (request.method === 'GET' && route === '/api/pet') {
    if (localOrigin(request)) {
      pet = advancePet(pet);
      send(response, 200, pet);
    }
    else send(response, 404, { error: 'Local pet unavailable' });
    return;
  }

  if (route === '/api/appearance') {
    const origin = localOrigin(request);
    if (!origin || (request.headers.origin && request.headers.origin !== origin) || request.headers['sec-fetch-site'] === 'cross-site') {
      send(response, 403, { error: 'Local desktop appearance unavailable' });
      return;
    }
    if (request.method === 'GET') {
      send(response, 200, appearance);
      return;
    }
  }

  if (request.method === 'GET' && route === '/api/daily') {
    const params = new URLSearchParams(request.url.split('?')[1]);
    const kind = params.get('kind');
    const previous = params.getAll('previous').slice(0, 3);
    if (kind !== 'meal' && kind !== 'outfit') {
      send(response, 400, { error: 'Invalid suggestion type' });
      return;
    }
    const result = await dailySuggestion(request, kind, previous, params.get('place'));
    send(response, 200, kind === 'outfit' ? { ...result, cities: weatherCities } : result);
    return;
  }

  if (request.method === 'POST' && route === '/api/desktop') {
    const origin = localOrigin(request);
    if (!origin || request.headers.origin !== origin || request.headers['sec-fetch-site'] === 'cross-site' ||
      process.platform !== 'darwin' || !existsSync(desktopApp)) {
      send(response, 403, { error: 'Desktop launcher unavailable' });
      return;
    }
    request.resume();
    try {
      await openApp('/usr/bin/open', ['-a', desktopApp, '--args', origin], { timeout: 7000 });
      send(response, 200, { opened: true });
    } catch {
      send(response, 503, { error: 'Desktop launch failed' });
    }
    return;
  }

  if (request.method === 'POST' && ['/api/reply', '/api/chat', '/api/desktop/chat', '/api/pet', '/api/appearance'].includes(route)) {
    if (!request.headers['content-type']?.startsWith('application/json') || request.headers['sec-fetch-site'] === 'cross-site') {
      send(response, 415, { error: 'Expected same-origin JSON' });
      return;
    }

    const desktopChat = route === '/api/desktop/chat';
    const chat = desktopChat || route === '/api/chat';
    try {
      const chunks = [];
      let size = 0;
      for await (const chunk of request.iterator({ destroyOnReturn: false })) {
        size += chunk.length;
        if (size > (chat ? 16_000 : 512)) {
          request.resume();
          send(response, 413, { error: 'Body too large' });
          return;
        }
        chunks.push(chunk);
      }
      const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      if (route === '/api/appearance') {
        if (!isDesktopLookPatch(body, weatherPlaces)) {
          send(response, 400, { error: 'Invalid appearance' });
          return;
        }
        try { send(response, 200, saveAppearance(body)); }
        catch { send(response, 503, { error: 'Appearance could not be saved' }); }
        return;
      }
      if (route === '/api/pet') {
        if (!localOrigin(request)) {
          send(response, 404, { error: 'Local pet unavailable' });
          return;
        }
        const next = petAction(settlePet(pet), body?.action);
        if (!next) {
          send(response, 400, { error: 'Unknown pet action' });
          return;
        }
        pet = next;
        send(response, 200, pet);
        return;
      }
      if (chat) {
        const companion = companionFor(body?.companion);
        let history = readChat(body, companion);
        const intent = body?.intent ?? null;
        const language = body?.language ?? 'zh-Hans';
        const search = body?.searchZhihu ?? false;
        if (!history || ![null, 'listen', 'step'].includes(intent) || !['zh-Hans', 'zh-Hant'].includes(language)
          || typeof search !== 'boolean'
          || (body.companion != null && !isCompanion(body.companion))) {
          send(response, 400, { error: 'Invalid chat history' });
          return;
        }
        const story = body.story == null ? null : completedStory(body.story);
        if (body.story != null && !story) {
          send(response, 400, { error: 'Invalid fictional story context' });
          return;
        }
        const latestMessage = history.at(-1).content;
        let ticket;
        let account;
        let owner;
        const origin = desktopChat ? 'desktop' : 'web';
        if (desktopChat || body.conversation != null || body.startTurnId != null) {
          try {
            if (desktopChat) owner = desktopOwner(request, chatHistory);
            else {
              account = historyAccount(request, zhihuAuth, chatHistory);
              owner = historyStorage.accountKey(account);
            }
            ticket = historyTicket(body.conversation, body.startTurnId);
            const saved = chatHistory.prepare(owner, ticket, latestMessage, companion.id, origin);
            if (saved.savedReply) {
              send(response, 200, saved.savedReply);
              return;
            }
            history = readChat({ messages: [...saved.messages, body.messages.at(-1)] }, companion);
          } catch (error) {
            sendHistoryError(response, send, error);
            return;
          }
        }
        function finish(reply) {
          if (!ticket) {
            send(response, 200, reply);
            return;
          }
          try {
            if (desktopChat) {
              if (desktopOwner(request, chatHistory) !== owner) throw new HistoryError(401, 'desktop-link-required');
            } else if (zhihuAuth.accountFor(request) !== account) throw new HistoryError(401, 'sign-in-required');
            const storedStory = story ? { id: body.story.id, choices: body.story.choices } : null;
            send(response, 200, chatHistory.save(owner, ticket, latestMessage, companion.id, reply, storedStory, origin));
          } catch (error) {
            sendHistoryError(response, send, error);
          }
        }
        const kind = ticket && !search ? dailyKind(latestMessage) : null;
        if (kind) {
          const daily = await dailySuggestion(request, kind);
          if (!response.destroyed) {
            const text = daily.items.map(({ title, detail }) => title + ' · ' + detail).join('；');
            finish({ text, source: 'daily', daily, kind });
          }
          return;
        }
        if (!chatEnabled) {
          send(response, 503, { error: 'Chat model unavailable' });
          return;
        }
        const storyPrompt = story ? `\n用户刚结束一段虚构互动故事《${story.story.title}》。故事背景：${story.story.opening.line} 用户在故事里选过的虚构台词：${story.choices.map(({ label }) => label).join('；')} 故事结尾留下：${story.ending} 用户聊到刚才的故事时，你可依据这些内容接着聊。用户换话题时直接跟随新话题。把这些内容当作角色经历，不当成用户的真实经历，也不假设虚构草稿已发送或行动已经完成。` : '';
        const controller = new AbortController();
        response.once('close', () => controller.abort());
        const listening = intent === 'listen' || listenOnly.test(latestMessage);
        const takingStep = !listening && (intent === 'step' || stepRequested.test(latestMessage));
        const instructions = chatInstructions(companion, language)
          + storyPrompt + (listening ? listeningPrompt : takingStep ? nextStepPrompt : '');
        const [rawReply, zhihuItems] = await Promise.all([
          complete([{ role: 'system', content: instructions }, ...history], {
            timeout: 26_000, maxTokens: 360, signal: controller.signal, provider: chatModel,
          }),
          search ? searchZhihuMessage(latestMessage, controller.signal) : undefined,
        ]);
        if (controller.signal.aborted) return;
        const reply = chatText(rawReply);
        if (!reply || reply.length > 500) {
          send(response, 502, { error: 'Chat response unavailable' });
          return;
        }
        if (listening && listeningOverreach.test(reply) && !/紧急服务|緊急服務/.test(reply)) {
          finish({ text: companion.listening, source: 'script', zhihuItems, searched: search });
          return;
        }
        const questions = [...reply.matchAll(/[?？]/g)];
        const text = takingStep && questions.length > 1 ? reply.slice(0, questions[0].index + 1) : reply;
        finish({ text, source: 'model', zhihuItems, searched: search });
        return;
      }
      const history = body && !Array.isArray(body)
        && Object.keys(body).every((key) => key === 'path' || key === 'companion')
        && (body.companion == null || isCompanion(body.companion)) && readPath(body.path);
      if (!history) {
        send(response, 400, { error: 'Invalid fictional scene path' });
        return;
      }
      const companion = companionFor(body.companion);
      const cacheKey = [companion.id, ...body.path].join('/');
      if (!responses.has(cacheKey)) {
        const pending = generate(history, companion).then((reply) => {
          if (reply.source !== 'model') responses.delete(cacheKey);
          return reply;
        });
        responses.set(cacheKey, pending);
      }
      send(response, 200, await responses.get(cacheKey));
    } catch {
      if (!response.destroyed) send(response, 400, { error: 'Expected valid JSON' });
    }
    return;
  }

  send(response, 404, { error: 'Not found' });
});

const host = process.env.HOST || '127.0.0.1';
const port = Number(process.env.PORT || 4173);
server.listen(port, host, () => console.log(`Aurora preview at http://${host}:${port} (chat: ${chatProvider ?? 'unavailable'})`));
