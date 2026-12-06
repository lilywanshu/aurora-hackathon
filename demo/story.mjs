import { activeCompanion } from './experience.mjs';
import { setCopy } from './preferences.mjs';
import { campusStories, completedStory, storyById, storyDimensions } from './stories.mjs';

export function mountStory(appendMessage, continueChat) {
  const get = (name) => document.getElementById(`story-${name}`);
  const messages = get('messages');
  const choices = get('choices');
  const ending = get('ending');
  const scroll = get('scroll');
  const restart = get('restart');
  const cards = document.getElementById('home-episodes');
  const action = document.getElementById('home-story-action');
  const sessions = new Map();
  let selected = campusStories[0];

  for (const story of campusStories) {
    const card = document.createElement('button');
    card.type = 'button';
    card.className = 'episode-card';
    card.dataset.episode = story.id;
    const image = document.createElement('img');
    image.src = story.image;
    image.alt = '';
    const title = document.createElement('span');
    setCopy(title, story.title);
    card.append(image, title);
    card.addEventListener('click', () => {
      selected = story;
      updateHome();
    });
    cards.append(card);
  }

  function storyContext(session) {
    return { id: selected.id, choices: session.turns.map(({ index }) => index) };
  }

  function updateHome() {
    const companion = activeCompanion();
    const session = sessions.get(selected.id);
    for (const card of cards.children) card.setAttribute('aria-pressed', String(card.dataset.episode === selected.id));
    document.getElementById('home-view').dataset.episode = selected.id;
    setCopy(document.getElementById('home-story-time'), selected.location);
    setCopy(document.getElementById('home-title'), selected.title);
    setCopy(document.getElementById('home-story-lede'), selected.lede);
    setCopy(document.getElementById('home-story-from'), selected.messageFrom);
    setCopy(document.getElementById('home-story-message'), selected.message);
    setCopy(document.getElementById('home-story-arrival'), selected.arrivals[companion.id]);
    action.parentElement.href = selected.id === 'report' ? '#story' : `#story/${selected.id}`;
    let label = `把第一句话说给${companion.shortName}听`;
    if (session) label = session.turns.length === selected.stages.length
      ? '回看这一段故事' : `和${companion.shortName}接着聊这一段`;
    setCopy(action, label);
  }

  function updatePortrait() {
    const companion = activeCompanion();
    const portrait = get('portrait');
    if (portrait.getAttribute('src') !== companion.still) portrait.src = companion.still;
  }

  function appendTurn(stageIndex, { index, companion }) {
    const stage = selected.stages[stageIndex];
    const turn = stage.choices[index];
    setCopy(get('chapter'), stage.chapter);
    setCopy(get('scene-line'), turn.scene);
    appendMessage(messages, null, turn.label);
    appendMessage(messages, companion, turn[companion.id]);
  }

  function showChoices(session) {
    const stage = selected.stages[session.turns.length];
    get('controls').hidden = !stage;
    choices.replaceChildren(...(stage?.choices ?? []).map(({ label }, index) => {
      const button = document.createElement('button');
      button.className = 'choice';
      button.type = 'button';
      setCopy(button, label);
      button.addEventListener('click', (event) => {
        if (selected.stages[session.turns.length] !== stage) return;
        const turn = { index, companion: activeCompanion() };
        session.turns.push(turn);
        appendTurn(session.turns.length - 1, turn);
        showChoices(session);
        if (session.turns.length === selected.stages.length) showEnding(session);
        scroll.scrollTop = scroll.scrollHeight;
        if (event.detail === 0) (choices.firstElementChild ?? get('ending-title')).focus({ preventScroll: true });
      });
      return button;
    }));
  }

  function showEnding(session) {
    const conclusion = completedStory(storyContext(session));
    setCopy(get('ending-title'), selected.ending);
    setCopy(get('draft'), conclusion.ending);
    const reflection = get('reflection');
    reflection.replaceChildren();
    for (const [index, choice] of conclusion.choices.entries()) {
      const dimension = document.createElement('dt');
      const example = document.createElement('dd');
      setCopy(dimension, storyDimensions[index]);
      setCopy(example, choice.reflection);
      reflection.append(dimension, example);
    }
    restart.hidden = false;
    ending.hidden = false;
    updateHome();
  }

  function renderStory(session) {
    const companion = session.openingCompanion;
    setCopy(get('title'), selected.title);
    setCopy(get('time'), selected.location);
    get('image').src = selected.image;
    updatePortrait();
    setCopy(get('chapter'), selected.opening.chapter);
    setCopy(get('scene-line'), selected.arrivals[companion.id]);
    messages.replaceChildren();
    appendMessage(messages, null, selected.opening.line);
    appendMessage(messages, companion, selected.opening[companion.id]);
    session.turns.forEach((turn, index) => appendTurn(index, turn));
    ending.hidden = true;
    ending.querySelector('details').open = false;
    restart.hidden = true;
    showChoices(session);
    if (session.turns.length === selected.stages.length) showEnding(session);
    scroll.scrollTop = session.turns.length ? scroll.scrollHeight : 0;
  }

  function openStory() {
    const [route, id] = location.hash.slice(1).split('/');
    if (route !== 'story') return;
    selected = storyById(id) ?? campusStories[0];
    if (!sessions.has(selected.id)) sessions.set(selected.id, { openingCompanion: activeCompanion(), turns: [] });
    updateHome();
    renderStory(sessions.get(selected.id));
  }

  restart.addEventListener('click', () => {
    const session = { openingCompanion: activeCompanion(), turns: [] };
    sessions.set(selected.id, session);
    updateHome();
    renderStory(session);
    choices.firstElementChild.focus({ preventScroll: true });
  });
  get('continue').addEventListener('click', () => continueChat(storyContext(sessions.get(selected.id))));
  document.addEventListener('companionchange', () => {
    updatePortrait();
    updateHome();
  });
  window.addEventListener('hashchange', openStory);
  updateHome();
  openStory();
}
