export const zhihuTopics = {
  report: '大学 小组报告 写作 提纲',
  exam: '大学 考试失利 错题复盘',
  track: '大学 第一次参加社团 怎么开口',
  teamwork: '大学 小组作业 分工 沟通',
  study: '大学 学习计划 怎么开始',
};

const topicsByAction = [
  ['exam', /測驗|测验|考試|考试|[錯错][題题]|[試试]卷|[講讲][評评]/],
  ['track', /社[團团]|招新|迎新|[簽签]到|跑[團团]|自我介[紹绍]/],
  ['report', /[報报]告|提[綱纲]|[簡简][報报]|文[檔档]/],
  ['teamwork', /助教|[隊队]友|同[學学]|小[組组]|office hour/i],
];

export function zhihuTopicFor(text, storyId) {
  const matched = topicsByAction.find(([, pattern]) => pattern.test(text));
  return matched?.[0] ?? (Object.hasOwn(zhihuTopics, storyId) ? storyId : 'study');
}

export function zhihuQuestionId(url) {
  return /^https:\/\/www\.zhihu\.com\/question\/(\d+)(?:\/answer\/\d+)?\/?(?:[?#].*)?$/i.exec(url)?.[1];
}
