import { advancePet, initialPet, petAction, poses, settlePet, sleepDuration } from './pet.mjs';
import { suggestions } from './daily.mjs';
import { companionFor } from './companions.mjs';
import { mountCloudGreeting } from './cloud-greeting.mjs';
import { localizeCopy, mountPreferences, setCopy, setCopyAttribute } from './preferences.mjs';

export const status = fetch('./api/status', { signal: AbortSignal.timeout(3000) })
  .then(response => response.ok ? response.json() : {})
  .catch(() => ({}));

await mountPreferences();

const companionKey = 'aurora-companion';
let companion = companionFor();
try { companion = companionFor(localStorage.getItem(companionKey)); } catch { /* storage is optional */ }
export function activeCompanion() { return companion; }

const companionButtons = [...document.querySelectorAll('[data-select-companion]')];
const companionCopy = [...document.querySelectorAll('[data-companion-copy]')];
const homeButton = document.getElementById('home-mascot-button');
const homeArt = document.getElementById('home-art');
const homeStill = document.getElementById('home-still');
const homeHello = document.getElementById('home-hello');
const homeView = document.getElementById('home-view');
let homeMotion;

function showCompanion() {
  const { id, name, shortName, hello, still, play } = companion;
  const cloud = id === 'cloud';
  const copy = {
    freeChatIntro: `和${shortName}聊聊学习、心情或日常。`,
    chat: `和${shortName}聊聊`, play: `和${shortName}玩会儿`, playIntro: play,
    touch: `点一下${shortName}打盹，再点一下叫醒`, ask: `问${shortName}一个小问题`,
    feed: cloud ? '💧 喂一滴露珠' : '🐟 喂小鱼干',
    game: cloud ? '☁ 抛个云团' : '🏀 一起玩球',
  };
  setCopy(document.querySelector('title'), `Aurora · ${name} AI 学习伙伴`);
  document.documentElement.dataset.companion = id;
  for (const button of companionButtons) button.setAttribute('aria-pressed', String(button.dataset.selectCompanion === id));
  for (const item of companionCopy) setCopy(item, copy[item.dataset.companionCopy]);
  homeMotion?.cancel();
  homeStill.srcset = still;
  if (homeArt.getAttribute('src') !== hello) homeArt.src = hello;
  setCopyAttribute(homeButton, 'aria-label', `和${name}打招呼`);
  setCopy(homeHello, name);
  document.getElementById('play-still').srcset = still;
  paintPet(pet);
  cloudGreeting.refresh();
  document.dispatchEvent(new Event('companionchange'));
}

for (const button of companionButtons) {
  button.addEventListener('click', () => {
    const next = companionFor(button.dataset.selectCompanion);
    if (next === companion) return;
    companion = next;
    try { localStorage.setItem(companionKey, next.id); } catch { /* storage is optional */ }
    showCompanion();
  });
}

homeButton.addEventListener('click', () => {
  setCopy(homeHello, companion.greeting);
  if (companion.id === 'cloud' && cloudGreeting.wave()) return;
  if (reduceMotion.matches) return;
  homeMotion?.cancel();
  homeMotion = homeArt.animate([
    { transform: 'none' },
    { transform: 'translateY(-9%) rotate(-6deg) scale(1.03)', offset: .35 },
    { transform: 'translateY(0) rotate(3deg)', offset: .7 },
    { transform: 'none' },
  ], { duration: 720, easing: 'ease-in-out' });
});

const views = [...document.querySelectorAll('[data-view]')];
function showView(focus = false) {
  const route = location.hash.slice(1).split('/')[0];
  const viewName = route === 'catch' ? 'desktop' : route;
  const active = views.find(view => view.dataset.view === viewName) ?? views[0];
  for (const view of views) view.hidden = view !== active;
  cloudGreeting.refresh();
  if (focus) {
    window.scrollTo(0, 0);
    active.querySelector('h1').focus({ preventScroll: true });
  }
  if (active.dataset.view === 'play') void syncPet();
}

const template = document.getElementById('daily-template');
export async function showDaily(host, kind, { replace = false, speaker = companion, snapshot } = {}) {
  const card = template.content.firstElementChild.cloneNode(true);
  localizeCopy(card);
  const title = card.querySelector('[data-daily-title]');
  const context = card.querySelector('[data-daily-context]');
  const options = card.querySelector('[data-daily-options]');
  const reroll = card.querySelector('[data-daily-reroll]');
  const source = card.querySelector('[data-weather-source]');
  const outfit = kind === 'outfit';
  let previous = [];
  setCopy(title, `${speaker.shortName}的${outfit ? '穿搭建议' : '今日吃饭建议'}`);
  if (replace) host.replaceChildren(card);
  else host.append(card);

  function render(result) {
    const weather = result.weather;
    const rain = weather?.chance == null ? '' : ` · 今日最高降雨概率 ${weather.chance}%`;
    const city = result.location?.label ?? '香港';
    const forecast = weather ? `${city} ${weather.time} · ${weather.temperature}°C · 体感 ${weather.feelsLike}°C${rain}`
      : `暂时读不到${city}天气，先给你三款方便添减的穿搭。`;
    setCopy(context, outfit ? forecast : '');
    source.hidden = !weather;
    options.replaceChildren();
    for (const { title: name, detail } of result.items) {
      const item = document.createElement('li');
      const label = document.createElement('strong');
      setCopy(label, name);
      const description = document.createElement('span');
      setCopy(description, detail);
      item.append(label, description);
      options.append(item);
    }
    previous = result.items.map(item => item.title);
    reroll.disabled = false;
  }

  async function refresh() {
    reroll.disabled = true;
    setCopy(context, outfit ? '正在查看天气…' : `${speaker.shortName}在想今天吃什么…`);
    const params = new URLSearchParams({ kind });
    for (const name of previous) params.append('previous', name);
    const data = await fetch(`./api/daily?${params}`, { signal: AbortSignal.timeout(8500) })
      .then(response => response.ok ? response.json() : null)
      .catch(() => null);
    const result = data ?? suggestions(kind, null, previous);
    render(result);
  }

  if (snapshot) {
    reroll.hidden = true;
    render(snapshot);
    return;
  }

  reroll.addEventListener('click', () => { void refresh(); });
  await refresh();
}

const playDaily = document.getElementById('play-daily-result');
for (const button of document.querySelectorAll('[data-play-daily]')) {
  button.addEventListener('click', () => { void showDaily(playDaily, button.dataset.playDaily, { replace: true }); });
}

let pet = initialPet;
let changingPet = false;
let poseTimer;
let feedingTimer;
let sleepAnimation;
let renderedSleepFrame = -1;
const petLabel = document.querySelector('[data-pet-label]');
const petTouch = document.querySelector('.pet-touch');
const petImage = document.querySelector('[data-pet-art]');
const petArtwork = document.querySelector('[data-pet-artwork]');
const petTreat = document.querySelector('.pet-treat');
const petSymbol = document.querySelector('[data-pet-symbol]');
const petControls = [...document.querySelectorAll('[data-pet-action]')];
const counts = [...document.querySelectorAll('[data-pet-count]')];
const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
const cloudGreeting = mountCloudGreeting({
  canvas: document.getElementById('home-cloud-greeting'),
  button: homeButton,
  enabled: () => companion.id === 'cloud' && !homeView.hidden,
  reduceMotion,
});
// Keep the authored frames available for a future update.
const playsCurlTransition = false;
const sleepColumns = 15;
const sleepFrames = 150;
const sleepAtlas = new Image();
const sleepCanvas = document.querySelector('canvas.pet-resting');
sleepAtlas.src = 'assets/kanshan-sleep-motion.png?v=10';

function sleepProgress() {
  if (!playsCurlTransition || reduceMotion.matches || pet.sleepStartedAt == null) return 1;
  return Math.max(0, Math.min(1, (Date.now() - pet.sleepStartedAt) / sleepDuration));
}

function playSleep() {
  cancelAnimationFrame(sleepAnimation);
  if (pet.pose !== 'sleep' || companion.id === 'cloud') return;

  const progress = sleepProgress();
  const frame = Math.min(sleepFrames - 1, Math.floor(progress * sleepFrames));
  if (sleepAtlas.naturalWidth && frame !== renderedSleepFrame) {
    const context = sleepCanvas.getContext('2d');
    const { width, height } = sleepCanvas;
    context.clearRect(0, 0, width, height);
    context.drawImage(sleepAtlas, frame % sleepColumns * width, Math.floor(frame / sleepColumns) * height,
      width, height, 0, 0, width, height);
    renderedSleepFrame = frame;
  }
  if (progress < 1) sleepAnimation = requestAnimationFrame(playSleep);
  else if (petArtwork.dataset.sleepReady !== 'true') paintPet(pet);
}

sleepAtlas.addEventListener('load', playSleep);
reduceMotion.addEventListener('change', playSleep);

function paintPet(next) {
  const pose = poses[next?.pose];
  if (!pose || next.revision < pet.revision) return;
  const changed = next.revision !== pet.revision;
  const feeding = next.pose === 'eating' && changed && (pet.pose !== 'eating' || next.snacks > pet.snacks);
  const sleepChanged = next.pose !== pet.pose || next.sleepStartedAt !== pet.sleepStartedAt;
  const sleeping = next.pose === 'sleep';
  const cloud = companion.id === 'cloud';
  pet = next;
  const settling = sleeping && !cloud && sleepProgress() < 1;
  if (changed) {
    clearTimeout(poseTimer);
    if (next.expiresAt) {
      poseTimer = setTimeout(() => {
        const resting = settlePet(pet);
        if (resting !== pet) paintPet(resting);
      }, Math.max(0, next.expiresAt - Date.now()) + 1);
    }
  }
  petArtwork.dataset.pose = next.pose;
  petArtwork.dataset.sleepReady = String(sleeping && !settling);
  setCopyAttribute(petTouch, 'aria-label', sleeping ? `叫醒${companion.name}` : `让${companion.name}打个盹`);
  if (sleepChanged || sleeping) playSleep();
  if (!sleeping) {
    const replay = next.pose === 'thinking' ? `?turn=${next.revision}` : '';
    const src = cloud ? companion.idle : `assets/kanshan-${pose.asset}.gif${replay}`;
    if (petImage.getAttribute('src') !== src) petImage.src = src;
  }
  petTreat.textContent = cloud ? '💧' : '🐟';
  if (feeding) {
    clearTimeout(feedingTimer);
    petArtwork.classList.remove('is-feeding');
    void petArtwork.offsetWidth;
    petArtwork.classList.add('is-feeding');
    feedingTimer = setTimeout(() => petArtwork.classList.remove('is-feeding'), 1150);
  } else if (changed && next.pose !== 'eating') {
    clearTimeout(feedingTimer);
    petArtwork.classList.remove('is-feeding');
  }
  petSymbol.textContent = pose.symbol ?? '';
  petSymbol.hidden = settling || !pose.symbol;
  const cloudPoses = { idle: '团云在旁边', hello: '团云醒啦', eating: '在喝露珠', play: '在抛小云团', thinking: '在望着露珠发呆', wander: '轻轻飘过' };
  const restingLabel = next.pose === 'idle' && next.lastAction === 'feed'
    ? cloud ? '露珠喝完啦' : '小鱼干吃完啦'
    : cloud ? cloudPoses[next.pose] ?? pose.label : pose.label;
  const label = settling ? '在打哈欠，准备睡觉' : restingLabel;
  setCopy(petLabel, label);
  for (const count of counts) count.textContent = String(pet[count.dataset.petCount]);
}

async function syncPet() {
  const { localPet } = await status;
  if (changingPet || document.hidden) return;
  if (!localPet) {
    const next = advancePet(pet);
    if (next !== pet) paintPet(next);
    return;
  }
  const data = await fetch('./api/pet', { signal: AbortSignal.timeout(2500) })
    .then(response => response.ok ? response.json() : null).catch(() => null);
  if (data && !changingPet) paintPet(data);
}

async function act(action) {
  if (changingPet) return;
  changingPet = true;
  for (const button of petControls) button.disabled = true;
  try {
    const next = (await status).localPet ? await fetch('./api/pet', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action }), signal: AbortSignal.timeout(3000),
    }).then(response => response.ok ? response.json() : null) : petAction(pet, action);
    if (!next) throw Error('Pet action failed');
    paintPet(next);
  } catch {
    setCopy(petLabel, `${companion.shortName}刚才没收到，再试一下。`);
  } finally {
    changingPet = false;
    for (const button of petControls) button.disabled = false;
  }
}

for (const button of petControls) {
  button.addEventListener('click', () => { void act(button.dataset.petAction); });
}
petTouch.addEventListener('click', () => {
  void act(pet.pose === 'sleep' ? 'wake' : 'sleep');
});

const launcher = document.getElementById('launch-desktop');
const desktopFeedback = document.getElementById('desktop-feedback');
void status.then(({ desktopEnabled, desktopDownload }) => {
  launcher.hidden = !desktopEnabled;
  document.getElementById('download-desktop').hidden = !desktopDownload;
  document.getElementById('desktop-download-help').hidden = !desktopDownload;
  desktopFeedback.hidden = Boolean(desktopDownload && !desktopEnabled);
  if (desktopEnabled) setCopy(desktopFeedback, '打开后，可以在屏幕右下方找到你的伙伴。');
});
launcher.addEventListener('click', async () => {
  launcher.disabled = true;
  setCopy(desktopFeedback, '正在打开桌宠…');
  const response = await fetch('./api/desktop', { method: 'POST', signal: AbortSignal.timeout(8000) }).catch(() => null);
  setCopy(desktopFeedback, response?.ok ? '桌宠开好了。去屏幕右下方找找你的伙伴。' : '桌宠暂时没打开，可以再试一次。');
  launcher.disabled = false;
});

window.addEventListener('hashchange', () => showView(true));
window.setInterval(() => {
  if (location.hash === '#play') void syncPet();
}, 3000);
showCompanion();
showView();
