import { setCopy } from './preferences.mjs';

const storageKey = 'aurora-desktop-link';
const linkPattern = /^[A-Za-z0-9_-]{22}$/;

export function mountDesktopLink() {
  const login = document.getElementById('desktop-link-login');
  const form = document.getElementById('desktop-link-form');
  const code = document.getElementById('desktop-link-code');
  const submit = form.querySelector('button');
  const status = document.getElementById('desktop-link-status');
  let signed;
  let id;
  let linked = false;
  let busy = false;

  const result = new URL(location.href).searchParams.get('zhihu_login');
  if (result && !location.hash && sessionStorage.getItem(storageKey)) {
    const saved = sessionStorage.getItem(storageKey);
    sessionStorage.removeItem(storageKey);
    if (linkPattern.test(saved)) location.hash = 'desktop-link/' + saved;
  }

  function show(message) {
    setCopy(status, message);
    login.hidden = !id || signed !== false || linked;
    form.hidden = !id || signed !== true || linked;
    submit.disabled = busy;
  }

  function updateRoute() {
    const match = location.hash.match(/^#desktop-link\/([A-Za-z0-9_-]{22})$/);
    if (match?.[1] !== id) {
      id = match?.[1];
      linked = false;
      code.value = '';
    }
    show(!id ? '请从桌宠气泡菜单打开连接页面。' : linked ? '已连接。可以回到桌宠发送消息。'
      : signed === undefined ? '正在检查登录状态…' : '');
  }

  login.addEventListener('click', () => {
    if (id) sessionStorage.setItem(storageKey, id);
  });
  document.addEventListener('zhihuaccountchange', ({ detail }) => {
    signed = detail.signedIn;
    updateRoute();
  });
  window.addEventListener('hashchange', updateRoute);
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (!id || !signed || linked || busy) return;
    const current = id;
    busy = true;
    show('正在连接…');
    const response = await fetch('./api/desktop/link/confirm', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ id, code: code.value.trim() }),
      signal: AbortSignal.timeout(7000),
    }).catch(() => null);
    busy = false;
    if (id !== current) { updateRoute(); return; }
    if (response?.ok) {
      linked = true;
      show('已连接。可以回到桌宠发送消息。');
    } else if (response?.status === 401) {
      signed = false;
      show('请重新登录知乎，再完成连接。');
    } else if (response?.status === 410) {
      id = undefined;
      show('连接码已失效，请从桌宠重新打开连接。');
    } else {
      show(response?.status === 400 ? '连接码有误，请核对桌宠显示的 8 位数字。' : '暂时无法连接，请稍后重试。');
    }
  });
  updateRoute();
}
