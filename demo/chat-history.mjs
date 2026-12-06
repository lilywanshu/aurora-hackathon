import { setCopy, setCopyAttribute } from './preferences.mjs';

export async function historyRequest(suffix = '', { method = 'GET', body, signal } = {}) {
  const response = await fetch('./api/chat-history' + suffix, {
    method,
    signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(6000)]) : AbortSignal.timeout(6000),
    ...(body === undefined ? {} : { body: JSON.stringify(body), headers: { 'Content-Type': 'application/json' } }),
  });
  if (!response.ok) throw Object.assign(new Error('Chat history request failed'), { status: response.status });
  return response.json();
}

export function mountChatHistory({ openChat, closeChat, currentStory, canNavigate, setBusy }) {
  const ids = ['history-sign-in', 'history-signed-in', 'history-new', 'history-list', 'history-more', 'history-rename',
    'history-title', 'history-cancel', 'history-notice'];
  const [signIn, signedIn, start, list, more, form, title, cancel, notice] = ids.map((id) => document.getElementById(id));
  let accountRequest = new AbortController();
  let signed = false;
  let busy = false;
  let available = false;
  let saveable = true;
  let active = null;
  let next = null;
  let editing = null;
  let conversations = [];

  function notify(text = '') {
    setCopy(notice, text);
    notice.hidden = !text;
  }

  function render() {
    signIn.hidden = signed;
    signedIn.hidden = !signed;
    start.disabled = busy || !available || !saveable;
    more.hidden = !next;
    more.disabled = busy;
    form.hidden = !editing;
    for (const field of form.elements) field.disabled = busy;
    const items = conversations.map((conversation) => {
      const row = document.createElement('li');
      const open = document.createElement('button');
      open.type = 'button';
      open.className = 'history-open';
      open.setAttribute('aria-current', String(conversation.id === active));
      open.disabled = busy;
      setCopy(open, conversation.title ?? '新聊天', { verbatim: Boolean(conversation.title) });
      if (conversation.origin === 'desktop') {
        const origin = document.createElement('span');
        origin.className = 'history-origin';
        setCopy(origin, '桌宠');
        open.append(origin);
      }
      open.addEventListener('click', () => {
        void run(async (signal) => {
          const entry = await historyRequest('/' + conversation.id, { signal });
          if (!signal.aborted) apply(entry);
        });
      });
      const rename = document.createElement('button');
      rename.type = 'button';
      rename.className = 'quiet';
      rename.disabled = busy;
      setCopy(rename, '改名');
      setCopyAttribute(rename, 'aria-label', '重命名聊天');
      rename.addEventListener('click', () => {
        editing = conversation.id;
        title.value = conversation.title ?? '';
        render();
        title.focus();
        title.select();
      });
      row.append(open, rename);
      return row;
    });
    list.replaceChildren(...items);
  }

  function update(conversation) {
    const previous = conversations.findIndex(({ id }) => id === conversation.id);
    if (previous === -1) conversations.unshift(conversation);
    else conversations[previous] = conversation;
    conversations.sort((first, second) => second.updatedAt - first.updatedAt || second.id.localeCompare(first.id));
    render();
  }

  function apply(result) {
    active = result.conversation.id;
    editing = null;
    openChat(result);
    update(result.conversation);
  }

  function resetAccount(isSignedIn) {
    accountRequest.abort();
    accountRequest = new AbortController();
    signed = isSignedIn;
    busy = false;
    available = false;
    active = next = editing = null;
    conversations = [];
    closeChat();
    setBusy(false);
    notify();
    render();
  }

  async function run(action, { initial = false } = {}) {
    if (busy || !signed || (!initial && !canNavigate())) return;
    const { signal } = accountRequest;
    busy = true;
    if (!initial) setBusy(true);
    notify();
    render();
    try {
      await action(signal);
    } catch (error) {
      if (signal.aborted) return;
      if (error.status === 401) {
        resetAccount(false);
        notify('请重新登录知乎，继续查看聊天记录。');
      } else if (error.status === 400 && editing) {
        notify('聊天名称请填 1 到 60 个字。');
      } else {
        notify('暂时无法读取或保存聊天记录，请稍后再试。');
      }
    } finally {
      if (!signal.aborted) {
        busy = false;
        if (!initial) setBusy(false);
        render();
      }
    }
  }

  function loadList({ append = false } = {}) {
    const cursor = append && next ? '?' + new URLSearchParams({ beforeId: next.id, beforeTime: next.updatedAt }) : '';
    return run(async (signal) => {
      const existing = new Map(conversations.map((entry) => [entry.id, entry]));
      const page = await historyRequest(cursor, { signal });
      if (signal.aborted) return;
      const items = new Map(page.conversations.map((entry) => [entry.id, entry]));
      for (const entry of conversations) {
        if (append || existing.get(entry.id) !== entry) items.set(entry.id, entry);
      }
      conversations = [...items.values()];
      conversations.sort((first, second) => second.updatedAt - first.updatedAt || second.id.localeCompare(first.id));
      next = page.next;
      available = true;
      if (!conversations.length) notify('你还没有保存的聊天。');
    }, { initial: !append });
  }

  document.addEventListener('zhihuaccountchange', ({ detail }) => {
    resetAccount(detail.signedIn);
    if (signed) void loadList();
  });
  document.addEventListener('zhihuaccountrefresh', () => { if (signed && !editing && canNavigate()) void loadList(); });
  start.addEventListener('click', () => {
    void run(async (signal) => {
      const story = currentStory();
      const { conversation } = await historyRequest('', { method: 'POST', body: { story }, signal });
      if (!signal.aborted) apply({ conversation, story, turns: [], next: null });
    });
  });
  more.addEventListener('click', () => { void loadList({ append: true }); });
  cancel.addEventListener('click', () => { editing = null; notify(); render(); });
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    void run(async (signal) => {
      const { conversation } = await historyRequest('/' + editing, { method: 'PATCH', body: { title: title.value }, signal });
      if (signal.aborted) return;
      editing = null;
      update(conversation);
    });
  });
  return {
    isSignedIn: () => signed,
    select(conversation) { active = conversation.id; update(conversation); },
    leave() { active = null; render(); },
    setSaveable(value) {
      if (saveable !== value) {
        saveable = value;
        start.disabled = busy || !available || !saveable;
      }
    },
  };
}
