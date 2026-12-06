import { setCopy } from './preferences.mjs';

const messages = {
  setup: '这个预览还未配置知乎登录。',
  state: '知乎登录回调未通过安全验证。可以关闭这个页面，再从 Aurora 发起登录。',
  cancelled: '这次知乎授权没有完成。',
  upstream: '知乎暂时未能完成登录，请稍后再试。',
  busy: '登录请求较多，请稍后再试。',
  success: '已登录知乎。',
};

export function mountZhihuAccount() {
  const login = document.getElementById('zhihu-login');
  const account = document.getElementById('zhihu-account');
  const avatar = document.getElementById('zhihu-account-avatar');
  const fallback = document.getElementById('zhihu-account-fallback');
  const name = document.getElementById('zhihu-account-name');
  const logout = document.getElementById('zhihu-logout');
  const notice = document.getElementById('zhihu-account-notice');

  function notify(text) {
    setCopy(notice, text);
    notice.hidden = !text;
  }

  const url = new URL(location.href);
  const result = url.searchParams.get('zhihu_login');
  if (Object.hasOwn(messages, result)) {
    notify(messages[result]);
    url.searchParams.delete('zhihu_login');
    history.replaceState(history.state, '', url);
  }

  let revision = 0;
  let sessionTag;
  async function refresh() {
    const requested = ++revision;
    const data = await fetch('./api/auth/zhihu', { signal: AbortSignal.timeout(4000) })
      .then((response) => response.ok ? response.json() : null).catch(() => null);
    if (!data || requested !== revision) return;
    const user = data.user;
    const nextTag = data.sessionTag ?? null;
    if (nextTag !== sessionTag) {
      sessionTag = nextTag;
      document.dispatchEvent(new CustomEvent('zhihuaccountchange', { detail: { signedIn: Boolean(user) } }));
    }
    login.hidden = Boolean(user);
    account.hidden = !user;
    if (!user) { account.open = false; return; }
    avatar.hidden = !user.avatar;
    if (user.avatar) avatar.src = user.avatar;
    fallback.hidden = Boolean(user.avatar);
    setCopy(fallback, [...user.name][0] ?? '知', { verbatim: true });
    setCopy(name, user.name, { verbatim: true });
    document.dispatchEvent(new Event('zhihuaccountrefresh'));
  }

  logout.addEventListener('click', async () => {
    logout.disabled = true;
    const response = await fetch('./auth/zhihu/logout', { method: 'POST', signal: AbortSignal.timeout(4000) }).catch(() => null);
    if (response?.ok) { notify('已退出知乎账号。'); await refresh(); }
    else notify('暂时无法退出，请稍后再试。');
    logout.disabled = false;
  });

  window.addEventListener('focus', () => { void refresh(); });
  document.addEventListener('click', (event) => {
    if (account.open && !account.contains(event.target)) account.open = false;
  });
  return refresh();
}
