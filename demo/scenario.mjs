export const opening = '打开小组报告的文档半天了，我还是不知道怎么开头，觉得自己拖慢了大家。';

const turns = {
  start: {
    phase: 0,
    reply: '嗯哼，我听到了。报告找不到开头，你还惦记着小组进度，两件事叠在一起，确实让人犯难。',
    cloudReply: '呼～团云在这儿。文档还没写下第一句，你又怕拖慢小组，两件事一起挤在心里，一下子很难理开。',
    prompt: '你想先说说最让你揪心的地方，还是先在这里缓一缓？',
    choices: ['rehearsal', 'team', 'listen'],
    guidance: '回应写报告开头卡住和担心小组进度，先留空间。',
    evidence: [/报告|文档|开头/, /卡住|挫败|压力|担心|小组/],
  },
  listen: {
    phase: 0,
    line: '我现在还不想复盘，只想先缓一缓。',
    label: '我想先缓一缓',
    reply: '好，我们先停在这里。想到报告还是有点堵，也可以先给自己一点时间。',
    cloudReply: '那就陪你停一会儿。心里还有点堵，也可以等想说了再说。',
    choices: ['rehearsal', 'team'],
  },
  rehearsal: {
    phase: 1,
    line: '资料已经看了不少，可一变成写报告，我就不知道第一句从哪里起。',
    label: '我不知道第一句从哪里起',
    reply: '你已经看了不少资料，真要在文档里写第一句时，起点还是模糊。这一小段挺费力。',
    cloudReply: '资料看了一堆，第一句话还是没冒出来。卡在这一小段，也挺磨人的。',
    prompt: '以前有没有一次，你把一件不知道从哪里开始的事写下去了？',
    choices: ['practice', 'ask'],
    guidance: '回应看过资料却不知道第一句怎么写的处境。',
    evidence: [/资料|报告|文档/, /第一句|起点|开头|开始/],
  },
  team: {
    phase: 1,
    line: '更难受的是队友在等我的那一段，我怕大家要为我多等一天。',
    label: '我怕拖累队友',
    reply: '你知道队友在等这一段，也顾虑自己会影响大家的安排。这种压力容易让空白文档看起来更难下笔。',
    cloudReply: '队友在等，你心里也惦记着他们。写报告和怕耽误大家挤到一块儿，第一句就更难落下去了。',
    prompt: '之前卡住的时候，有没有一次你和别人一起找到过起点？',
    choices: ['practice', 'ask'],
    guidance: '回应队友在等和担心耽误大家。依据学生说过的话。',
    evidence: [/队友|大家|团队/],
  },
  practice: {
    phase: 2,
    line: '以前写作业时，我先随手列出三个关键词，想到什么写什么，后来就写下去了。',
    label: '以前我用三个关键词打开过思路',
    reply: '那次你先列出三个关键词，再顺着它们写下去。你已经用过一个给空白页找入口的办法。',
    cloudReply: '你那次从三个关键词开始，后面的句子才慢慢冒出来。这个办法，你已经用顺过一回了。',
    prompt: '如果今晚只准备一个用得上的小动作，你想选什么？',
    choices: ['rehearse', 'backup'],
    guidance: '回扣学生列关键词打开思路的经历。避免安排新任务。',
    evidence: [/关键词/, /写|思路|起点/],
  },
  ask: {
    phase: 2,
    line: '上次写组会材料时，我找队友对了一下提纲，才发现自己负责的部分只要讲清一个例子。',
    label: '以前和队友一起对过提纲',
    reply: '那次你找队友对过提纲，把自己要写的范围缩小到一个例子。这个过程中，你用上了队友的支持。',
    cloudReply: '上次你和队友对过提纲，一大团要写的东西，就理成了一个例子。你已经试过怎么请别人帮着理一理了。',
    prompt: '这次你想和队友先确认哪一件小事？',
    choices: ['cue', 'message'],
    guidance: '回应和队友对提纲、缩小写作范围的经历。',
    evidence: [/队友/, /提纲|例子/],
  },
  rehearse: {
    phase: 3,
    line: '今晚，我想花十分钟先列三个关键词，给开头找个起点。',
    label: '花十分钟列三个关键词',
    reply: '你定下的是今晚的十分钟，给报告先列三个关键词。这一步做完，就有材料可以接着写了。',
    cloudReply: '今晚留十分钟，先列三个关键词。让这三个词在纸上待一会儿，你就有个地方接着写了。',
    plan: '今晚 · 花 10 分钟列出三个关键词',
    pydNote: '能力和信心。你想起自己已经用过一个办法，也有了一段具体的经历，提醒自己曾经写下去过。',
    topic: '大学 小组报告 写作 开头 提纲',
    guidance: '用未来语气确认今晚、十分钟、列关键词。不要提问。',
    evidence: [/今晚/, /十分钟|10\s*分钟/, /关键词/],
  },
  backup: {
    phase: 3,
    line: '晚饭后，我想先写一句不要求完美的开头，留着明天再改。',
    label: '晚饭后只写一句开头',
    reply: '晚饭后你先写一句开头，明天再看它还能怎么改。今天做到这句，就完成自己选的那一步了。',
    cloudReply: '那就晚饭后先留一句开头。它可以先待在文档里，等明天的你回来慢慢改。',
    plan: '晚饭后 · 先留下一句可以修改的开头',
    pydNote: '能力和关怀。你把会做的事缩小成一句话，也给今天的自己留了明天再改的余地。',
    topic: '大学 小组报告 怎么写开头',
    guidance: '确认晚饭后写一句开头，明天再改。不要提问。',
    evidence: [/晚饭/, /一句|第一句/, /开头/],
  },
  cue: {
    phase: 3,
    line: '下次小组讨论之前，我想和队友对一下我负责的提纲。',
    label: '小组讨论前和队友对一下提纲',
    reply: '你打算在小组讨论前，和队友对一下你负责的提纲。确认这一小段的范围，接下来就有一个明确的写作起点。',
    cloudReply: '你想在下次小组讨论前，和队友一起看看你那段的提纲。范围理清了，你就知道该从哪儿写起。',
    plan: '下次小组讨论前 · 和队友确认提纲',
    pydNote: '联结和品格。你想起队友曾和你一起理清提纲，也愿意把自己负责的范围说清楚。',
    topic: '大学 小组报告 分工 提纲',
    guidance: '确认下次小组讨论前对提纲，保留未来时态。不要提问。',
    evidence: [/讨论/, /提纲/, /队友/],
  },
  message: {
    phase: 3,
    line: '今晚我想发条消息问队友，我负责的部分先用哪个例子会比较合适。',
    label: '今晚发消息问队友用哪个例子',
    reply: '你想今晚先发一条消息，和队友确认用哪个例子。问题已经够具体，可以从这一句开始。',
    cloudReply: '你打算今晚发条消息，请队友一起定下那个例子。先把这一个小问题说清楚，就够今天往前挪一点了。',
    plan: '今晚 · 发消息确认报告里用哪个例子',
    pydNote: '联结。你想起和队友一起确定例子的经历，把求助变成了一句具体的问题。',
    topic: '大学 小组报告 团队沟通 分工',
    guidance: '确认今晚发消息请队友一起选例子，保留未来时态。',
    evidence: [/今晚/, /消息/, /队友/],
  },
};

export const phases = ['说说感受', '回看片段', '选一个小步', '带走下一步'];

export function scriptedReply(turn, companion) {
  return { text: companion.id === 'cloud' ? turn.cloudReply : turn.reply, source: 'script' };
}

export function readPath(path) {
  if (!Array.isArray(path) || path.length < 1 || path.length > 5 || path[0] !== 'start') return null;
  const history = [{ id: 'start', ...turns.start }];
  for (const id of path.slice(1)) {
    if (!history.at(-1).choices?.includes(id)) return null;
    history.push({ id, ...turns[id] });
  }
  return history;
}

export function getChoices(path) {
  return readPath(path)?.at(-1).choices?.map((id) => ({ id, label: turns[id].label })) ?? [];
}
