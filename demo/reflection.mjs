import { setCopy } from './preferences.mjs';

// Chinese PYD-VSF, 16-item version validated by Huang et al. (2022).
const pydQuestions = [
  '我有很多朋友。',
  '我很满意我的身高和体重。',
  '我大部分时间对自己是满意的。',
  '我觉得我比同龄人更擅长体育运动。',
  '我觉得自己的学业表现很好。',
  '总的来说，我很高兴我就是我。',
  '我想要让这个世界变得更美好。',
  '当犯错或惹上麻烦时，我会为自己的行为负责。',
  '我喜欢和那些与我不同的人相处（如地域、性别和民族）。',
  '当我看到有人被不公平对待时，我想帮助他们。',
  '当我看到有人被欺负的时候，我为他们感到难过。',
  '当我看到有人受伤或沮丧时，我为他们感到难过。',
  '在学校里，我得到很多鼓励。',
  '在家里，我觉得自己是有用和重要的。',
  '在我所在的城镇/城市里，长辈们让我感到自己很重要。',
  '我觉得我的朋友们是好的朋友。',
];

// Response labels are given in Huang et al. (2022), section 1.2.1.
const pydAnswers = new Map([
  ['1', '非常不符合'],
  ['2', '不符合'],
  ['3', '不确定'],
  ['4', '符合'],
  ['5', '非常符合'],
]);

// Mantak Yuen's Chinese translation distributed on Ed Diener's SWLS website.
const swlsQuestions = [
  '我的生活大致符合我的理想。',
  '我的生活状况非常圆满。',
  '我满意自己的生活。',
  '直至现在为止，我都能够得到我在生活上希望拥有的重要东西。',
  '如果我能重新活过，差不多没有东西我想改变。',
];
const swlsAnswers = new Map([
  ['1', '非常不同意'],
  ['2', '不同意'],
  ['3', '少许不同意'],
  ['4', '中立'],
  ['5', '少许同意'],
  ['6', '同意'],
  ['7', '非常同意'],
]);
// Interpretation bands printed on the original English SWLS response form.
const swlsBands = [
  [5, 9, '极不满意'],
  [10, 14, '不满意'],
  [15, 19, '略不满意'],
  [20, 20, '中立'],
  [21, 25, '略满意'],
  [26, 30, '满意'],
  [31, 35, '非常满意'],
];

function mountQuestionnaire(panel, questions, answers, describeScore) {
  const form = panel.querySelector('form');
  const fields = form.querySelector('.reflection-questions');
  const result = panel.querySelector('.reflection-results');
  const notice = form.querySelector('[role="status"]');
  const heading = result.querySelector('h3');
  const summary = result.querySelector('p');
  const notes = result.querySelector('ol');

  for (const [index, prompt] of questions.entries()) {
    const card = document.createElement('div');
    card.className = 'reflection-question';
    const group = document.createElement('fieldset');
    const legend = document.createElement('legend');
    const options = document.createElement('div');
    options.className = 'reflection-options';
    setCopy(legend, `${index + 1}. ${prompt}`);
    for (const [value, caption] of answers) {
      const label = document.createElement('label');
      const input = document.createElement('input');
      const text = document.createElement('span');
      input.type = 'radio';
      input.name = `item-${index + 1}`;
      input.value = value;
      setCopy(text, `${value} ${caption}`);
      label.append(input, text);
      options.append(label);
    }
    group.append(legend, options);
    card.append(group);
    fields.append(card);
  }

  function hideReview() {
    notice.hidden = true;
    result.hidden = true;
  }

  form.addEventListener('change', hideReview);
  form.addEventListener('reset', hideReview);
  form.addEventListener('submit', (event) => {
    event.preventDefault();
    const selected = new FormData(form);
    notes.replaceChildren();
    let total = 0;
    for (const [index, prompt] of questions.entries()) {
      const value = selected.get(`item-${index + 1}`);
      const choice = answers.get(value);
      if (!choice) continue;
      total += Number(value);
      const item = document.createElement('li');
      item.value = index + 1;
      setCopy(item, `${prompt}（${choice}）`);
      notes.append(item);
    }
    const answered = notes.childElementCount;
    result.hidden = answered === 0;
    notice.hidden = answered !== 0;
    if (answered === 0) return;
    setCopy(summary, answered === questions.length
      ? describeScore(total)
      : `已答 ${answered} / ${questions.length} 题。全部答完后可查看总分。`);
    heading.focus();
  });
}

export function mountReflection() {
  const panels = [...document.querySelectorAll('[data-scale-panel]')];
  const links = [...document.querySelectorAll('[data-scale-link]')];
  const pyd = panels.find(panel => panel.dataset.scalePanel === 'pyd');
  const swls = panels.find(panel => panel.dataset.scalePanel === 'swls');

  mountQuestionnaire(pyd, pydQuestions, pydAnswers, total => `总分 ${total} 分，范围 16–80 分。`);
  mountQuestionnaire(swls, swlsQuestions, swlsAnswers, total => {
    const [, , caption] = swlsBands.find(([, max]) => total <= max);
    return `总分 ${total} 分。按原量表的描述区间，你的作答为「${caption}」。`;
  });

  const bands = swls.querySelector('.swls-bands');
  for (const [min, max, caption] of swlsBands) {
    const range = document.createElement('dt');
    const name = document.createElement('dd');
    setCopy(range, min === max ? `${min} 分` : `${min}–${max} 分`);
    setCopy(name, caption);
    bands.append(range, name);
  }

  function selectScale() {
    const [view, scale] = location.hash.slice(1).split('/');
    if (view !== 'reflection') return;
    const active = panels.find(panel => panel.dataset.scalePanel === scale) ?? pyd;
    for (const panel of panels) panel.hidden = panel !== active;
    for (const link of links) {
      if (link.dataset.scaleLink === active.dataset.scalePanel) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
  }

  window.addEventListener('hashchange', selectScale);
  selectScale();
}
