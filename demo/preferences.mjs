const languageKey = 'aurora-site-language';
const fontKey = 'aurora-site-font';
const simplified = 'zh-Hans';
const traditional = 'zh-Hant';
const validFonts = new Set(['sans', 'serif', 'kai']);
const textSources = new WeakMap();
const attributeSources = new WeakMap();
const displayAttributes = ['aria-label', 'alt', 'placeholder', 'title'];
let currentLanguage = simplified;
let convert;

function savedPreference(key) {
  try { return localStorage.getItem(key); } catch { return null; }
}

function savePreference(key, value) {
  try { localStorage.setItem(key, value); } catch { /* preferences are optional */ }
}

export function translateCopy(value) {
  return currentLanguage === traditional ? convert(value) : value;
}

export function setCopy(element, value, { verbatim = false } = {}) {
  const source = String(value ?? '');
  const render = verbatim ? source : translateCopy(source);
  if (verbatim) element.translate = false;
  else if (!element.translate) element.removeAttribute('translate');
  if (element.textContent !== render) element.textContent = render;
  if (element.firstChild) textSources.set(element.firstChild, source);
}

export function setCopyAttribute(element, name, value) {
  let sources = attributeSources.get(element);
  if (!sources) {
    sources = new Map();
    attributeSources.set(element, sources);
  }
  sources.set(name, value);
  element.setAttribute(name, translateCopy(value));
}

export function localizeCopy(root) {
  if (root.nodeType === Node.TEXT_NODE) {
    const source = textSources.get(root) ?? root.data;
    textSources.set(root, source);
    const render = translateCopy(source);
    if (root.data !== render) root.data = render;
    return;
  }
  if (root.nodeType !== Node.ELEMENT_NODE || root.matches('[translate="no"], script, style, template')) return;
  for (const name of displayAttributes) {
    if (!root.hasAttribute(name)) continue;
    const source = attributeSources.get(root)?.get(name) ?? root.getAttribute(name);
    setCopyAttribute(root, name, source);
  }
  // Textarea values are user input. Only localize their interface attributes.
  if (root.nodeName !== 'TEXTAREA') {
    for (const child of root.childNodes) localizeCopy(child);
  }
}

export async function mountPreferences() {
  const root = document.documentElement;
  const panel = document.getElementById('display-settings');
  const language = document.getElementById('site-language');
  const font = document.getElementById('site-font');

  function useFont(value) {
    const selected = validFonts.has(value) ? value : 'sans';
    root.dataset.font = selected;
    font.value = selected;
    savePreference(fontKey, selected);
  }

  async function useLanguage(value, updateUrl = false) {
    language.disabled = true;
    try {
      if (value === traditional && !convert) {
        const { default: OpenCC } = await import('./vendor/opencc-cn2t.mjs');
        convert = OpenCC.Converter({ from: 'cn', to: 'hk' });
      }
      currentLanguage = value;
      root.lang = value;
      localizeCopy(root);
      savePreference(languageKey, value);
      if (updateUrl) {
        const url = new URL(location.href);
        url.searchParams.set('lang', value);
        history.replaceState(history.state, '', url);
      }
    } catch {
      // On a failed download, keep the currently readable language.
    } finally {
      language.value = currentLanguage;
      language.disabled = false;
    }
  }

  useFont(savedPreference(fontKey));
  font.addEventListener('change', () => useFont(font.value));
  language.addEventListener('change', () => { void useLanguage(language.value, true); });
  document.addEventListener('pointerdown', (event) => {
    if (panel.open && !panel.contains(event.target)) panel.open = false;
  });
  panel.addEventListener('keydown', (event) => {
    if (event.key !== 'Escape' || !panel.open) return;
    panel.open = false;
    panel.querySelector('summary').focus();
  });
  const fromUrl = new URLSearchParams(location.search).get('lang');
  const requested = [simplified, traditional].includes(fromUrl) ? fromUrl : savedPreference(languageKey);
  await useLanguage(requested === traditional ? traditional : simplified);
}
