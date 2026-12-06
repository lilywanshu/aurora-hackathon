import { companionFor } from './companions.mjs';
import { dailyKind } from './daily.mjs';
import { activeCompanion, showDaily, status } from './experience.mjs';
import { mountWardrobe } from './wardrobe.mjs';
import { setCopy, setCopyAttribute, translateCopy } from './preferences.mjs';
import { mountStory } from './story.mjs';
import { completedStory } from './stories.mjs';
import { mountReflection } from './reflection.mjs';
import { zhihuQuestionId, zhihuTopics, zhihuTopicFor } from './zhihu-topics.mjs';
import { mountZhihuAccount } from './zhihu-account.mjs';
import { historyRequest, mountChatHistory } from './chat-history.mjs';
import { mountDesktopLink } from './desktop-link.mjs';

mountWardrobe(status);
mountReflection();
mountDesktopLink();
const accountStatus = mountZhihuAccount();

const elements = Object.fromEntries([
  'mode', 'restart', 'chat-scroll', 'welcome', 'chat-opening', 'example-intro', 'messages', 'pending', 'plan',
  'plan-title', 'plan-text', 'zhihu', 'zhihu-title', 'zhihu-status', 'zhihu-results', 'start', 'actions', 'paused', 'pause',
  'step-form', 'step-draft', 'step-confirm', 'step-cancel', 'step-confirmed', 'step-edit', 'step-find', 'step-reading',
  'composer', 'draft', 'send', 'chat-error', 'save-step', 'chat-quick', 'chat-story-context', 'chat-story-title', 'chat-story-prompt', 'clear-story-context',
  'chat-zhihu', 'chat-zhihu-hint', 'history-earlier',
  'kanshan', 'kanshan-home', 'kanshan-dock', 'kanshan-art', 'chat-still', 'kanshan-button', 'kanshan-greeting',
].map((id) => [id, document.getElementById(id)]));
const quickQuestions = [...elements['chat-quick'].querySelectorAll('button')];

let activeRequest = null;
let chatEnabled = false;
let paused = false;
let dialogue = [];
let nextStep = null;
let kanshanOpen = false;
let storyContext = null;
let searchRequest = null;
let searchThisMessage = false;
let currentConversation = null;
let earlier = null;
let retryTurn = null;
let historyBusy = false;
let accountReady = false;
const archive = mountChatHistory({
  openChat: openSavedChat,
  closeChat() { if (currentConversation || retryTurn) resetChat(); },
  currentStory: () => currentConversation ? null : storyContext,
  canNavigate: () => !activeRequest && !historyBusy,
  setBusy(value) { historyBusy = value; showControls(); },
});

void accountStatus.finally(() => {
  accountReady = true;
  showControls();
});

function useStoryContext(context) {
  const result = context && completedStory(context);
  storyContext = result ? context : null;
  elements['chat-story-context'].hidden = !result;
  if (result) {
    setCopy(elements['chat-story-title'], `接着聊《${result.story.title}》`);
    setCopy(elements['chat-story-prompt'], result.story.chatPrompt);
  }
}

mountStory(appendMessage, (context) => {
  useStoryContext(context);
  showControls();
});
elements['clear-story-context'].addEventListener('click', () => {
  useStoryContext(null);
  showControls();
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
  const busy = Boolean(activeRequest || historyBusy);
  elements.composer.hidden = !chatEnabled || paused;
  archive.setSaveable(!busy);
  elements.restart.disabled = historyBusy;
  setCopy(elements.restart, currentConversation ? '退出这段聊天' : '重新开始');
  elements['history-earlier'].hidden = !earlier;
  elements['history-earlier'].disabled = busy;
  elements['chat-zhihu'].hidden = elements.composer.hidden;
  elements['chat-zhihu'].disabled = busy;
  elements['chat-zhihu'].setAttribute('aria-pressed', String(searchThisMessage));
  elements['chat-zhihu-hint'].hidden = elements.composer.hidden || !searchThisMessage;
  elements.draft.readOnly = busy;
  elements.send.disabled = !accountReady || Boolean(activeRequest || historyBusy) || !elements.draft.value.trim();
  elements.start.hidden = chatEnabled;
  elements['save-step'].hidden = busy || paused || !elements.plan.hidden || (!storyContext && !dialogue.length);
  elements.paused.hidden = !paused;
  elements.pause.hidden = Boolean(activeRequest) || !dialogue.length;
  setCopy(elements.pause, paused ? '继续对话' : '先暂停');
  showCompanion();
  if (focus) {
    const target = elements.composer.hidden ? elements.pause : elements.draft;
    target.focus({ preventScroll: true });
  }
}

function renderStep(editing) {
  elements.plan.hidden = !editing && !nextStep;
  elements['step-form'].hidden = !editing;
  elements['step-confirmed'].hidden = editing || !nextStep;
}

function updateStepConfirm() {
  elements['step-confirm'].disabled = !elements['step-draft'].value.trim();
}

function editStep() {
  const story = storyContext && completedStory(storyContext);
  elements['step-draft'].value = nextStep?.text ?? translateCopy(story?.ending ?? '');
  updateStepConfirm();
  renderStep(true);
  showControls();
  scrollToLatest();
  elements['step-draft'].focus({ preventScroll: true });
}

function resetStepReading() {
  searchRequest?.abort();
  searchRequest = null;
  elements['step-reading'].hidden = true;
  elements['step-find'].hidden = false;
  elements['zhihu-results'].replaceChildren();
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
  const seen = new Set();
  for (const { title, author, summary, url } of results) {
    const question = zhihuQuestionId(url);
    if (!question || seen.has(question)) continue;
    seen.add(question);
    const item = document.createElement('li');
    const link = document.createElement('a');
    link.href = url;
    link.target = '_blank';
    link.rel = 'noopener noreferrer';
    setCopy(link, title.replace(/\s*-\s*知乎$/, ''), { verbatim: true });
    const byline = document.createElement('small');
    setCopy(byline, author, { verbatim: true });
    const excerpt = document.createElement('p');
    const characters = Array.from(summary);
    const shortSummary = characters.length > 90 ? `${characters.slice(0, 90).join('').trimEnd()}…` : summary;
    setCopy(excerpt, shortSummary, { verbatim: true });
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
  if (!accountReady || activeRequest || historyBusy || paused || (!chatEnabled && !kind) || !content) return;
  const startSaved = !currentConversation && archive.isSignedIn();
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

  if (kind && !currentConversation && !startSaved) {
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
    messages: startSaved ? [userMessage] : [...dialogue.slice(-8), userMessage],
    companion: speaker.id,
    language: document.documentElement.lang,
  };
  if (storyContext) body.story = storyContext;
  if (search) body.searchZhihu = true;
  if (currentConversation || startSaved) {
    const key = JSON.stringify([currentConversation?.id, currentConversation?.revision, content, speaker.id, search, storyContext]);
    if (retryTurn?.key !== key) retryTurn = { key, id: crypto.randomUUID() };
    if (currentConversation) {
      body.conversation = { id: currentConversation.id, revision: currentConversation.revision, turnId: retryTurn.id };
    } else {
      body.startTurnId = retryTurn.id;
    }
  }
  const result = await fetch('./api/chat', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    signal: AbortSignal.any([request.signal, AbortSignal.timeout(28_000)]),
    body: JSON.stringify(body),
  }).then(async (response) => ({ status: response.status, reply: response.ok ? await response.json() : null })).catch(() => ({}));
  if (request.signal.aborted) return;
  const { status: responseStatus, reply } = result;
  activeRequest = null;
  elements.pending.hidden = true;

  if (['model', 'script', 'daily'].includes(reply?.source) && typeof reply.text === 'string' && reply.text.trim()) {
    if (reply.source !== 'daily') dialogue.push(userMessage, { role: 'assistant', content: reply.text, companion: speaker.id });
    if (fromDraft) elements.draft.value = '';
    appendSavedReply(elements.messages, speaker, reply, search);
    if (search) searchThisMessage = false;
    if (reply.conversation) {
      currentConversation = reply.conversation;
      retryTurn = null;
      archive.select(currentConversation);
    }
  } else {
    messageElement.remove();
    if (!elements.messages.childElementCount) {
      elements.welcome.hidden = false;
      elements.restart.hidden = !currentConversation;
      elements.actions.hidden = true;
      elements.messages.hidden = true;
    }
    const message = responseStatus === 401
      ? '登录已过期。文字仍在输入框里，请先复制，再重新登录。'
      : responseStatus === 409
        ? '这段聊天有更新。请在聊天记录里重新打开它，再发送这句话。'
        : (currentConversation || startSaved) && responseStatus === 503
          ? '暂时无法保存聊天。文字已保留，请稍后重试。'
          : '模型暂时没有回应。文字已保留，可以再发送一次。';
    setCopy(elements['chat-error'], message);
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

elements.draft.addEventListener('input', () => { elements.send.disabled = !accountReady || Boolean(activeRequest || historyBusy) || !elements.draft.value.trim(); });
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
elements['save-step'].addEventListener('click', editStep);
elements['step-edit'].addEventListener('click', editStep);
elements['step-draft'].addEventListener('input', updateStepConfirm);
elements['step-cancel'].addEventListener('click', () => {
  renderStep(false);
  showControls();
  (nextStep ? elements['step-edit'] : elements['save-step']).focus();
});
elements['step-form'].addEventListener('submit', (event) => {
  event.preventDefault();
  const text = elements['step-draft'].value.trim();
  if (!text) return;
  const topic = zhihuTopicFor(text, storyContext?.id);
  if (text !== nextStep?.text || topic !== nextStep?.topic) resetStepReading();
  nextStep = { text, topic };
  setCopy(elements['plan-text'], text, { verbatim: true });
  renderStep(false);
  showControls();
  scrollToLatest();
  elements['plan-title'].focus({ preventScroll: true });
});
elements['step-find'].addEventListener('click', () => {
  if (!nextStep) return;
  const url = new URL('https://www.zhihu.com/search');
  url.search = new URLSearchParams({ type: 'content', q: zhihuTopics[nextStep.topic] });
  elements.zhihu.href = url.href;
  elements['step-reading'].hidden = false;
  elements['step-find'].hidden = true;
  void loadZhihuResults(nextStep.topic);
  elements['zhihu-title'].focus();
});

document.addEventListener('companionchange', () => {
  kanshanOpen = false;
  showCompanion();
});

elements.pause.addEventListener('click', (event) => {
  paused = !paused;
  showControls({ focus: !paused && event.detail === 0 });
});
function appendSavedReply(host, speaker, reply, search = reply.searched) {
  if (reply.source === 'daily') {
    void showDaily(host, reply.kind, { speaker, snapshot: reply.daily });
    return;
  }
  const message = appendMessage(host, speaker, reply.text, { source: reply.source });
  if (search) appendZhihuReading(message.querySelector('.bubble'), reply.zhihuItems);
}

function displayTurns(host, turns) {
  for (const { content, reply, companion } of turns) {
    appendMessage(host, null, content, { verbatim: true });
    appendSavedReply(host, companionFor(companion), reply);
  }
}

function openSavedChat({ conversation, story, turns, next }) {
  const draft = currentConversation?.id === conversation.id ? elements.draft.value : '';
  resetChat();
  currentConversation = conversation;
  earlier = next;
  useStoryContext(story);
  elements.draft.value = draft;
  elements.restart.hidden = false;
  if (turns.length) {
    elements.welcome.hidden = true;
    elements.messages.hidden = false;
    elements.actions.hidden = false;
    dialogue = turns.filter(({ reply }) => reply.source !== 'daily').slice(-4).flatMap(({ content, reply, companion }) => [
      { role: 'user', content },
      { role: 'assistant', content: reply.text, companion },
    ]);
    displayTurns(elements.messages, turns);
  }
  showControls();
  scrollToLatest();
}

elements['history-earlier'].addEventListener('click', async () => {
  if (!currentConversation || !earlier || activeRequest || historyBusy) return;
  const id = currentConversation.id;
  historyBusy = true;
  showControls();
  try {
    const { turns, next } = await historyRequest('/' + id + '?' + new URLSearchParams({ before: earlier }));
    if (currentConversation?.id !== id) return;
    const scroller = elements['chat-scroll'];
    const height = scroller.scrollHeight;
    const top = scroller.scrollTop;
    const before = document.createDocumentFragment();
    displayTurns(before, turns);
    elements.messages.prepend(before);
    earlier = next;
    showControls();
    scroller.scrollTop = top + scroller.scrollHeight - height;
  } catch {
    if (currentConversation?.id === id) {
      setCopy(elements['chat-error'], '暂时无法加载更早的消息，请稍后重试。');
      elements['chat-error'].hidden = false;
    }
  } finally {
    if (currentConversation?.id === id) {
      historyBusy = false;
      showControls();
    }
  }
});

function resetChat() {
  currentConversation = null;
  earlier = null;
  retryTurn = null;
  activeRequest?.abort();
  activeRequest = null;
  resetStepReading();
  dialogue = [];
  nextStep = null;
  renderStep(false);
  elements['step-draft'].value = '';
  searchThisMessage = false;
  kanshanOpen = false;
  paused = false;
  useStoryContext(null);
  elements.draft.value = '';
  elements.messages.replaceChildren();
  for (const name of ['messages', 'actions', 'restart', 'pending', 'chat-error']) elements[name].hidden = true;
  elements.welcome.hidden = false;
  scrollToLatest();
}
elements.restart.addEventListener('click', () => {
  resetChat();
  archive.leave();
  showControls();
  (chatEnabled ? elements.draft : elements.start).focus({ preventScroll: true });
});
