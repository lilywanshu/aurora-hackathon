import { setCopy, setCopyAttribute } from './preferences.mjs';

const companions = [
  { id: 'kanshan', name: '看山', note: '知乎赛事角色' },
  { id: 'cloud', name: '团云', note: 'Aurora 原创伙伴' },
];
const everyday = [
  { id: 'classic', name: '原本的样子' },
  { id: 'hoodie', name: '薄荷帽衫' },
  { id: 'scarf', name: '麦黄围巾' },
  { id: 'pajamas', name: '星星睡衣' },
  { id: 'raincoat', name: '鹅黄雨衣' },
];
const holidays = [
  { id: 'christmas', name: '圣诞帽和毛衣' },
  { id: 'halloween', name: '万圣斗篷' },
  { id: 'new-year', name: '春节小袄' },
  { id: 'mid-autumn', name: '中秋披肩' },
];
const outfits = [...everyday, ...holidays];
const scenes = [
  { id: 'dorm', name: '晨光宿舍' },
  { id: 'library', name: '雨后图书馆' },
  { id: 'track', name: '晚霞操场' },
  { id: 'lamp', name: '深夜台灯' },
];
const windowScenes = [
  { id: 'auto', name: '跟随属地天气' },
  { id: 'sunrise', name: '日出' },
  { id: 'day', name: '白天' },
  { id: 'noon', name: '正午' },
  { id: 'sunset', name: '日落' },
  { id: 'night', name: '夜晚' },
  { id: 'sunny', name: '晴天' },
  { id: 'cloudy', name: '多云' },
  { id: 'rain', name: '雨天' },
  { id: 'snow', name: '下雪' },
];
const defaults = { companion: 'kanshan', outfit: 'classic', scene: 'dorm', windowScene: 'auto' };
const sets = { companion: companions, outfit: outfits, scene: scenes, windowScene: windowScenes };
export const defaultDesktopLook = { ...defaults, room: false };

export function isDesktopLookPatch(patch, weatherPlaces) {
  if (!patch || typeof patch !== 'object' || Array.isArray(patch)) return false;
  const fields = Object.entries(patch);
  return fields.length > 0 && fields.every(([key, value]) => {
    if (key === 'room') return typeof value === 'boolean';
    if (key === 'weatherPlace') return weatherPlaces?.has(value) === true;
    return Object.hasOwn(sets, key) && sets[key].some(({ id }) => id === value);
  });
}
const storageKey = 'aurora-wardrobe';
const characterArt = (companion, outfit) => `assets/wardrobe/${companion}-${outfit}.webp`;
const sceneArt = (scene) => `assets/wardrobe/scene-${scene}.webp`;

export const wardrobeImages = [
  ...companions.flatMap(({ id }) => outfits.map((outfit) => characterArt(id, outfit.id))),
  ...scenes.map(({ id }) => sceneArt(id)),
];

function readSelection() {
  const selection = { ...defaults };
  try {
    const saved = JSON.parse(localStorage.getItem(storageKey));
    for (const [key, options] of Object.entries(sets)) {
      if (options.some(({ id }) => id === saved?.[key])) selection[key] = saved[key];
    }
  } catch {
    // The wardrobe remains usable with browser storage disabled.
  }
  return selection;
}

export function mountWardrobe(status) {
  const form = document.getElementById('wardrobe-form');
  if (!form) return;
  const wardrobeView = document.getElementById('wardrobe-view');
  const selection = readSelection();
  const stageScene = document.getElementById('wardrobe-backdrop');
  const portrait = document.getElementById('wardrobe-portrait');
  const captionName = document.getElementById('wardrobe-current-name');
  const captionLook = document.getElementById('wardrobe-current-look');
  const reset = document.getElementById('wardrobe-reset');
  const sync = document.getElementById('wardrobe-sync');
  const syncHelp = document.getElementById('wardrobe-sync-help');
  const syncStatus = document.getElementById('wardrobe-sync-status');
  const windowPreview = document.getElementById('wardrobe-window-preview');
  const windowPortrait = document.getElementById('wardrobe-window-portrait');
  const windowStatus = document.getElementById('wardrobe-window-status');
  const choices = [];
  let saved = null;
  let localSync = false;
  let forecast = null;
  let loadingWeather = false;
  let nextForecastAt = 0;
  const syncKeys = ['companion', 'outfit', 'windowScene'];
  void status.then(({ localPet, desktopDownload }) => {
    localSync = localPet;
    sync.hidden = !localPet && !desktopDownload;
    syncHelp.hidden = localPet || !desktopDownload;
  });

  for (const [name, group, options] of [
    ['companion', 'wardrobe-companions', companions],
    ['outfit', 'wardrobe-everyday', everyday],
    ['outfit', 'wardrobe-holidays', holidays],
    ['scene', 'wardrobe-scenes', scenes],
    ['windowScene', 'wardrobe-window-scenes', windowScenes],
  ]) {
    const parent = document.getElementById(group);
    for (const option of options) {
      const label = document.createElement('label');
      label.className = `wardrobe-choice wardrobe-choice-${name}`;
      const input = document.createElement('input');
      input.type = 'radio';
      input.name = name;
      input.value = option.id;
      const card = document.createElement('span');
      card.className = 'wardrobe-choice-card';
      const image = name === 'windowScene' ? null : document.createElement('img');
      if (image) {
        image.alt = '';
        image.loading = 'lazy';
        card.append(image);
      }
      const description = document.createElement('span');
      description.className = 'wardrobe-choice-copy';
      const title = document.createElement('span');
      title.className = 'wardrobe-choice-name';
      setCopy(title, option.name);
      description.append(title);
      if (option.note) {
        const note = document.createElement('small');
        setCopy(note, option.note);
        description.append(note);
      }
      card.append(description);
      label.append(input, card);
      parent.append(label);
      choices.push({ input, image });
    }
  }

  function showImage(image, source) {
    if (image.getAttribute('src') !== source) image.src = source;
  }

  function renderWindow() {
    const automatic = selection.windowScene === 'auto';
    const localHour = new Date().getHours();
    const fallback = localHour === 6 ? 'sunrise'
      : localHour >= 11 && localHour < 14 ? 'noon'
      : localHour >= 17 && localHour < 19 ? 'sunset'
      : localHour < 6 || localHour >= 19 ? 'night' : 'day';
    const sky = automatic ? forecast?.window?.kind ?? fallback : selection.windowScene;
    const dark = automatic ? forecast?.window?.dark ?? sky === 'night' : sky === 'night';
    const weatherOutfit = sky === 'rain' ? 'raincoat' : sky === 'snow' ? 'christmas' : null;
    const name = windowScenes.find(({ id }) => id === sky)?.name;
    windowPreview.dataset.sky = sky;
    windowPreview.dataset.dark = String(dark);
    showImage(windowPortrait, characterArt(selection.companion, weatherOutfit ?? selection.outfit));
    let detail = `${name}预览`;
    if (automatic && forecast?.window) {
      const { label, source } = forecast.location;
      const city = source === 'default' ? `${label}示例` : source === 'fallback' ? `暂按${label}` : label;
      detail = `${city} · ${name}`;
    } else if (automatic) {
      detail = loadingWeather ? '正在查看属地天气…' : `暂时查不到天气 · ${detail}`;
    }
    const message = weatherOutfit ? `${detail} · 已换上${weatherOutfit === 'raincoat' ? '雨衣' : '圣诞装'}` : detail;
    setCopy(windowStatus, message);
  }

  async function refreshWeather() {
    if (wardrobeView.hidden || document.hidden || selection.windowScene !== 'auto' ||
        loadingWeather || Date.now() < nextForecastAt) return;
    loadingWeather = true;
    renderWindow();
    let result = null;
    try {
      const response = await fetch('./api/daily?kind=outfit', { signal: AbortSignal.timeout(11_000) });
      if (response.ok) result = await response.json();
    } catch {
      // Keep the last good forecast while a weather request is unavailable.
    }
    const now = Date.now();
    if (result?.window && result.location) {
      forecast = { ...result, receivedAt: now };
      nextForecastAt = now + 180_000;
    } else {
      nextForecastAt = now + 60_000;
      if (forecast && now - forecast.receivedAt > 30 * 60_000) forecast = null;
    }
    loadingWeather = false;
    renderWindow();
  }

  function render() {
    const companion = companions.find(({ id }) => id === selection.companion);
    const outfit = outfits.find(({ id }) => id === selection.outfit);
    const scene = scenes.find(({ id }) => id === selection.scene);
    showImage(stageScene, sceneArt(scene.id));
    showImage(portrait, characterArt(companion.id, outfit.id));
    setCopyAttribute(portrait, 'alt', outfit.id === 'classic' ? companion.name : `${companion.name}穿着${outfit.name}`);
    setCopy(captionName, companion.name);
    setCopy(captionLook, `${outfit.name} · ${scene.name}`);
    for (const { input, image } of choices) {
      input.checked = selection[input.name] === input.value;
      switch (input.name) {
        case 'companion': showImage(image, characterArt(input.value, 'classic')); break;
        case 'outfit': showImage(image, characterArt(companion.id, input.value)); break;
        case 'scene': showImage(image, sceneArt(input.value)); break;
      }
    }
    reset.disabled = Object.keys(defaults).every((key) => selection[key] === defaults[key]);
    const synced = saved && syncKeys.every((key) => selection[key] === saved[key]);
    setCopy(syncStatus, synced ? '已同步伙伴、衣服和窗景' : '');
    renderWindow();
  }

  function remember() {
    try { localStorage.setItem(storageKey, JSON.stringify(selection)); } catch { /* optional storage */ }
    render();
    void refreshWeather();
  }

  form.addEventListener('change', (event) => {
    const { name, value } = event.target;
    if (!sets[name]?.some(({ id }) => id === value)) return;
    selection[name] = value;
    remember();
  });
  reset.addEventListener('click', () => {
    Object.assign(selection, defaults);
    remember();
  });
  sync.addEventListener('click', async () => {
    const look = Object.fromEntries(syncKeys.map((key) => [key, selection[key]]));
    if (!localSync) {
      setCopy(syncStatus, '如浏览器提示，请选择打开 Aurora Buddy。');
      window.location.href = `aurora-buddy://wardrobe?${new URLSearchParams(look)}`;
      return;
    }
    sync.disabled = true;
    setCopy(syncStatus, '正在同步…');
    try {
      const response = await fetch('./api/appearance', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ ...look, room: true }),
        signal: AbortSignal.timeout(5000),
      });
      if (response.status === 403) {
        setCopy(syncStatus, '请在这台 Mac 上打开本地试衣间同步。');
        return;
      }
      if (!response.ok) throw new Error('Sync failed');
      saved = await response.json();
      render();
    } catch {
      setCopy(syncStatus, '同步未完成，请再试一次。');
    } finally {
      sync.disabled = false;
    }
  });
  render();
  void refreshWeather();
  window.addEventListener('hashchange', () => { void refreshWeather(); });
  document.addEventListener('visibilitychange', () => { void refreshWeather(); });
  window.setInterval(() => { void refreshWeather(); }, 60_000);
}
