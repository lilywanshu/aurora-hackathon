import { dailyKind } from './daily.mjs';
import { activeCompanion, showDaily, status } from './experience.mjs';
import { mountWardrobe } from './wardrobe.mjs';
import { setCopy, setCopyAttribute } from './preferences.mjs';
import { mountStory } from './story.mjs';
import { completedStory } from './stories.mjs';
import { mountReflection } from './reflection.mjs';
import { zhihuTopics, zhihuTopicFor } from './zhihu-topics.mjs';
import { mountZhihuAccount } from './zhihu-account.mjs';

mountWardrobe(status);
mountReflection();
mountZhihuAccount();

const elements = Object.fromEntries([
  'mode', 'restart', 'chat-scroll', 'welcome', 'chat-opening', 'example-intro', 'messages', 'pending', 'plan',
  'plan-title', 'plan-text', 'zhihu', 'topic', 'zhihu-status', 'zhihu-results', 'start', 'actions', 'paused', 'pause',
  'composer', 'draft', 'send', 'chat-error', 'save-step', 'chat-quick', 'chat-story-context', 'chat-story-title', 'chat-story-prompt', 'clear-story-context',
  'chat-zhihu', 'chat-zhihu-hint',
  'kanshan', 'kanshan-home', 'kanshan-dock', 'kanshan-art', 'chat-still', 'kanshan-button', 'kanshan-greeting',
].map((id) => [id, document.getElementById(id)]));
const quickQuestions = [...elements['chat-quick'].querySelectorAll('button')];

let activeRequest = null;
let chatEnabled = false;
let paused = false;
let dialogue = [];
let savedLine = null;
let kanshanOpen = false;
let storyContext = null;
let searchRequest = null;
let searchThisMessage = false;

function useStoryContext(context) {
  const result = context && completedStory(context);
  storyContext = result ? context : null;
  elements['chat-story-context'].hidden = !result;
  if (result) {
    setCopy(elements['chat-story-title'], `接着聊《${result.story.title}》`);
    setCopy(elements['chat-story-prompt'], result.story.chatPrompt);
  }
}

mountStory(appendMessage, useStoryContext);
elements['clear-story-context'].addEventListener('click', () => {
  useStoryContext(null);
  (elements.composer.hidden ? elements.start : elements.draft).focus();
});

void status.then((result) => {
  chatEnabled = result.chatEnabled === true;
  elements['example-intro'].hidden = chatEnabled;
  setCopy(elements.mode, chatEnabled ? '自由聊天' : '实时聊天暂不可用');
  showControls();
});

function appendMessage(host, speaker, text, { source, verbatim = false } = {}) {
  const message = document.createElement('article');
  message.className = speaker ? 'message aurora' : 'message student';
  if (speaker) message.dataset.speaker = speaker.id;
  const label = document.createElement('div');
  label.className = 'speaker';
  setCopy(label, speaker?.name ?? '你');
  if (source) {
    const marker = document.createElement('span');
    marker.className = 'source';
    setCopy(marker, source === 'model' ? '模型生成' : '预设回应');
    label.append(marker);
  }
  const bubble = document.createElement('div');
  bubble.className = 'bubble';
  const paragraph = document.createElement('p');
  setCopy(paragraph, text, { verbatim });
  bubble.append(paragraph);
  message.append(label, bubble);
  host.append(message);
  return message;
}

function scrollToLatest() {
  elements['chat-scroll'].scrollTop = elements['chat-scroll'].scrollHeight;
}

function showCompanion() {
  const companion = activeCompanion();
  const docked = elements.welcome.hidden;
  const parent = elements[docked ? 'kanshan-dock' : 'kanshan-home'];
  if (elements.kanshan.parentElement !== parent) parent.append(elements.kanshan);
  elements['kanshan-dock'].hidden = !docked;
  elements['kanshan-button'].disabled = Boolean(activeRequest);
  if (activeRequest) kanshanOpen = false;
  elements['kanshan-greeting'].hidden = !kanshanOpen;
  setCopyAttribute(elements['kanshan-button'], 'aria-label', `和${companion.name}打招呼`);
  elements['kanshan-button'].setAttribute('aria-expanded', String(kanshanOpen));
  const image = activeRequest && companion.id === 'kanshan' ? 'assets/kanshan-computer.gif'
    : kanshanOpen ? companion.hello : companion.idle;
  if (elements['kanshan-art'].getAttribute('src') !== image) elements['kanshan-art'].src = image;
  elements['chat-still'].srcset = companion.still;
  setCopy(elements['kanshan-greeting'], companion.greeting);
  setCopy(elements['chat-opening'], companion.welcome);
  setCopyAttribute(elements.draft, 'placeholder', `对${companion.shortName}说说你挂在心里的事…`);
}

function showControls({ focus = false } = {}) {
  elements.composer.hidden = !chatEnabled || paused;
  elements['chat-zhihu'].hidden = elements.composer.hidden;
  elements['chat-zhihu'].disabled = Boolean(activeRequest);
  elements['chat-zhihu'].setAttribute('aria-pressed', String(searchThisMessage));
  elements['chat-zhihu-hint'].hidden = elements.composer.hidden || !searchThisMessage;
  elements.draft.readOnly = Boolean(activeRequest);
  elements.send.disabled = Boolean(activeRequest) || !elements.draft.value.trim();
  elements.start.hidden = chatEnabled;
  const lastLine = elements.messages.lastElementChild?.classList.contains('aurora') ? dialogue.at(-2)?.content : null;
  elements['save-step'].hidden = Boolean(activeRequest || paused) || !lastLine || lastLine === savedLine ||
    !/(?:打算|准备|準備|计划|計[畫劃]|决定|決定|明天|今晚|课后|課後|下节课|下節課|想先|先花|下一步)/.test(lastLine);
  elements.paused.hidden = !paused;
  elements.pause.hidden = Boolean(activeRequest) || !dialogue.length;
  setCopy(elements.pause, paused ? '继续对话' : '先暂停');
  showCompanion();
  if (focus) {
    const target = elements.composer.hidden ? elements.pause : elements.draft;
    target.focus({ preventScroll: true });
  }
}

function showPlan(text, topicId) {
  const topic = zhihuTopics[topicId];
  setCopy(elements['plan-text'], text, { verbatim: true });
  const url = new URL('https://www.zhihu.com/search');
  url.search = new URLSearchParams({ type: 'content', q: topic });
  elements.zhihu.href = url.href;
  setCopy(elements.topic, topic);
  elements.plan.hidden = false;
  void loadZhihuResults(topicId);
}

async function loadZhihuResults(topic) {
  searchRequest?.abort();
  const request = new AbortController();
  searchRequest = request;
  const list = elements['zhihu-results'];
  const notice = elements['zhihu-status'];
  list.replaceChildren();
  list.hidden = true;
  notice.hidden = false;
  setCopy(notice, '正在找与你这一步相关的知乎问答…');

  const data = await fetch(`./api/zhihu-search?${new URLSearchParams({ topic })}`, {
    signal: AbortSignal.any([request.signal, AbortSignal.timeout(6500)]),
  }).then((response) => response.ok ? response.json() : null).catch(() => null);
  if (request.signal.aborted) return;
  searchRequest = null;
  if (!data?.items?.length) {
    setCopy(notice, data ? '暂时没有找到相关问答。' : '暂时无法加载知乎问答。');
    return;
  }
  fillZhihuResults(list, data.items);
  notice.hidden = true;
  list.hidden = false;
}

function fillZhihuResults(list, results) {
  for (const { title, author, summary, url } of results) {
    const item = document.createElement('li');
    const link = document.createElement('a');
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    setCopy(link, title, { verbatim: true });
    const byline = document.createElement('small');
    setCopy(byline, author, { verbatim: true });
    const excerpt = document.createElement('p');
    setCopy(excerpt, summary, { verbatim: true });
    item.append(link, byline, excerpt);
    list.append(item);
  }
}

function appendZhihuReading(message, results) {
  const section = document.createElement('section');
  section.className = 'zhihu-reading';
  const heading = document.createElement('h3');
  setCopy(heading, '知乎相关问答');
  section.append(heading);
  if (results?.length) {
    const list = document.createElement('ul');
    list.className = 'zhihu-results';
    list.setAttribute('role', 'list');
    fillZhihuResults(list, results);
    section.append(list);
  } else {
    const notice = document.createElement('p');
    setCopy(notice, results ? '暂时没有找到相关问答。' : '这次没能加载知乎问答。');
    section.append(notice);
  }
  message.append(section);
}

async function chat(content, { fromDraft = false } = {}) {
  const search = fromDraft && searchThisMessage;
  const kind = search ? null : dailyKind(content);
  if (activeRequest || paused || (!chatEnabled && !kind) || !content) return;
  const speaker = activeCompanion();
  const request = new AbortController();
  activeRequest = request;
  elements.welcome.hidden = true;
  elements.restart.hidden = false;
  elements.actions.hidden = false;
  elements.messages.hidden = false;
  elements.pending.hidden = false;
  elements['chat-error'].hidden = true;
  const messageElement = appendMessage(elements.messages, null, content, { verbatim: fromDraft });
  showControls();
  if (!elements.composer.hidden) elements.draft.focus({ preventScroll: true });
  scrollToLatest();

  if (kind) {
    elements.pending.hidden = true;
    const ready = showDaily(elements.messages, kind, { speaker });
    scrollToLatest();
    await ready;
    if (request.signal.aborted) return;
    activeRequest = null;
    if (fromDraft) elements.draft.value = '';
    showControls();
    scrollToLatest();
    return;
  }

  const userMessage = { role: 'user', content };
  const body = {
    messages: [...dialogue.slice(-8), userMessage],
    companion: speaker.id,
    language: document.documentElement.lang,
  };
  if (storyContext) body.story = storyContext;
  if (search) body.searchZhihu = true;
  const reply = await fetch('./api/chat', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    signal: AbortSignal.any([request.signal, AbortSignal.timeout(28_000)]),
    body: JSON.stringify(body),
  }).then((response) => response.ok ? response.json() : null).catch(() => null);
  if (request.signal.aborted) return;
  activeRequest = null;
  elements.pending.hidden = true;

  if (['model', 'script'].includes(reply?.source) && typeof reply.text === 'string' && reply.text.trim()) {
    dialogue.push(userMessage, { role: 'assistant', content: reply.text, companion: speaker.id });
    if (fromDraft) elements.draft.value = '';
    const message = appendMessage(elements.messages, speaker, reply.text, { source: reply.source });
    if (search) {
      searchThisMessage = false;
      appendZhihuReading(message.querySelector('.bubble'), reply.zhihuItems);
    }
  } else {
    messageElement.remove();
    if (!elements.messages.childElementCount) {
      elements.welcome.hidden = false;
      elements.restart.hidden = true;
      elements.actions.hidden = true;
      elements.messages.hidden = true;
    }
    setCopy(elements['chat-error'], '模型暂时没有回应。文字已保留，可以再发送一次。');
    elements['chat-error'].hidden = false;
  }
  showControls();
  scrollToLatest();
}

elements['kanshan-button'].addEventListener('click', () => {
  kanshanOpen = !kanshanOpen;
  showCompanion();
});
document.addEventListener('pointerdown', (event) => {
  if (!kanshanOpen || elements.kanshan.contains(event.target)) return;
  kanshanOpen = false;
  showCompanion();
});
elements.kanshan.addEventListener('keydown', (event) => {
  if (event.key !== 'Escape' || !kanshanOpen) return;
  kanshanOpen = false;
  showCompanion();
  elements['kanshan-button'].focus({ preventScroll: true });
});

elements.draft.addEventListener('input', () => { elements.send.disabled = Boolean(activeRequest) || !elements.draft.value.trim(); });
elements.draft.addEventListener('keydown', (event) => {
  if (event.key !== 'Enter' || event.shiftKey || event.isComposing || event.keyCode === 229) return;
  event.preventDefault();
  elements.composer.requestSubmit();
});
elements.composer.addEventListener('submit', (event) => {
  event.preventDefault();
  void chat(elements.draft.value.trim(), { fromDraft: true });
});
elements['chat-zhihu'].addEventListener('click', () => {
  searchThisMessage = !searchThisMessage;
  showControls();
});
for (const button of quickQuestions) button.addEventListener('click', () => { void chat(button.dataset.chatQuestion); });
elements['save-step'].addEventListener('click', () => {
  savedLine = dialogue.at(-2)?.content;
  if (!savedLine) return;
  showPlan(savedLine, zhihuTopicFor(savedLine, storyContext?.id));
  showControls();
  elements['plan-title'].focus({ preventScroll: true });
  scrollToLatest();
});

document.addEventListener('companionchange', () => {
  kanshanOpen = false;
  showCompanion();
});

elements.pause.addEventListener('click', (event) => {
  paused = !paused;
  showControls({ focus: !paused && event.detail === 0 });
});
elements.restart.addEventListener('click', () => {
  activeRequest?.abort();
  activeRequest = null;
  searchRequest?.abort();
  searchRequest = null;
  dialogue = [];
  savedLine = null;
  searchThisMessage = false;
  kanshanOpen = false;
  paused = false;
  useStoryContext(null);
  elements.draft.value = '';
  elements.messages.replaceChildren();
  for (const name of ['messages', 'plan', 'actions', 'restart', 'pending', 'chat-error']) elements[name].hidden = true;
  elements.welcome.hidden = false;
  showControls();
  (chatEnabled ? elements.draft : elements.start).focus({ preventScroll: true });
  scrollToLatest();
});
