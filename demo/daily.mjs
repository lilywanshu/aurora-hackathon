const meals = [
  ['烧味饭', '叉烧或烧鸡配菜心，想清爽一点可以把汁分开。'],
  ['番茄牛肉米线', '酸酸暖暖，如果想吃点汤水可以选它。'],
  ['鱼蛋河粉', '清汤加一份青菜，适合来不及慢慢吃的时候。'],
  ['日式咖喱饭', '鸡肉或豆腐配土豆胡萝卜，咖喱汁按自己口味加。'],
  ['粟米鸡粒饭', '一份饭加一小碗汤，简单就吃得完整。'],
  ['港式茶餐厅套餐', '火腿蛋三明治或菠萝包，小份也能先垫垫。'],
  ['菌菇意粉', '想吃素时可以点番茄或蒜香口味。'],
  ['海南鸡饭', '黄瓜加鸡汤，辣酱另放。'],
  ['照烧豆腐饭', '加毛豆和时蔬，多两种口感。'],
  ['鸡丝拌面', '芝麻酱和辣油分开，搭点黄瓜丝。'],
  ['杂粮饭团', '想带去上课，可以配一盒无糖豆浆。'],
  ['云吞面', '加一碟灼菜，留些时间慢慢吃。'],
];

const outfits = {
  hot: [
    ['轻薄三明治', '吸汗短袖 → 薄衬衫 → 防晒外层，室内可脱。'],
    ['清爽出门', '透气 Polo＋直筒薄长裤＋舒服的运动鞋。'],
    ['走动方便', '棉麻短袖＋轻薄裤＋可折叠帽。'],
    ['空调备用', '短袖＋透气长裙或薄裤，包里放一件薄开衫。'],
    ['出门轻装', '快干 T 恤＋薄长裤＋轻便运动鞋。'],
  ],
  mild: [
    ['三明治叠穿', '短袖打底 → 薄针织中层 → 防风外套，方便逐层脱。'],
    ['轻松上课', '长袖衬衫＋直筒裤＋薄夹克，等候时可加外层。'],
    ['校园散步', '干爽 T 恤＋开衫＋长裙或长裤。'],
    ['室内外都好穿', '薄卫衣＋轻便风衣＋舒适鞋。'],
    ['带件外套', '棉质长袖＋牛仔裤，包里放一件薄开衫。'],
  ],
  cool: [
    ['保暖三明治', '亲肤长袖 → 毛衣中层 → 防风外套。'],
    ['出门暖一点', '高领打底＋针织背心＋稍厚夹克。'],
    ['校园走动', '卫衣＋防风衣＋长裤，准备一条轻围巾。'],
    ['可脱外层', '长袖＋针织开衫＋厚一点的外套。'],
    ['风大的日子', '抓绒中层＋挡风外套＋包脚运动鞋。'],
  ],
  cold: [
    ['冬日三明治', '保暖打底 → 抓绒或毛衣 → 防风羽绒服。'],
    ['室外走一段', '厚羽绒服＋加绒长裤＋保暖鞋，耳朵也记得护住。'],
    ['进屋好脱', '薄保暖内搭＋拉链抓绒＋长外套，进室内脱外层。'],
    ['挡住冷风', '高领毛衣＋防风棉服＋围巾和手套。'],
    ['暖脚出门', '保暖内搭＋厚外套＋羊毛袜和包脚鞋。'],
  ],
};

export function dailyKind(text) {
  const question = text.replace(/^(?:(?:嗨|你好|[刘劉]?看山|团云|團雲)[，, ]*)+/, '');
  if (/^(?:(?:今天|[现現]在|中午|晚上|晚[饭飯]|午[饭飯]|早餐|晚餐|午餐|等下|一[会會][儿兒]?)(?:要|想|[该該]|[适適]合|可以)?吃[点點]?什[么麼麽]好?|吃什[么麼麽]好?|推[荐薦](?:一下|下)?(?:[几幾][样樣]|一[点點]|[个個])?(?:[饭飯]|吃的|美食)|不知道(?:[该該]|要)?吃什[么麼麽])[呀啊呢吗嗎？?。！!\s]*$/.test(question)) return 'meal';
  if (/^(?:(?:今天|[现現]在)(?:要|想|[该該]|[适適]合|可以)?怎[么麼麽]穿|(?:今天|[现現]在)(?:要|想|[该該]|[适適]合|可以)?穿[点點]?什[么麼麽](?:衣服)?好?|穿什[么麼麽]好?|(?:[给給]我)?推[荐薦](?:一下|下)?(?:今天的)?穿搭)[呀啊呢吗嗎？?。！!\s]*$/.test(question)) return 'outfit';
  return null;
}

export function suggestions(kind, weather, previous = []) {
  let band = 'mild';
  if (weather?.feelsLike >= 27) band = 'hot';
  else if (weather?.feelsLike <= 5) band = 'cold';
  else if (weather?.feelsLike <= 16) band = 'cool';
  const [layers, ...alternatives] = outfits[band];
  const outfit = kind === 'outfit';
  const pool = outfit ? alternatives : meals;
  const count = outfit ? 2 : 3;
  const fresh = pool.filter(([name]) => !previous.includes(name));
  const options = [...(fresh.length >= count ? fresh : pool)];
  const random = Array.from({ length: count }, () => options.splice(Math.floor(Math.random() * options.length), 1)[0]);
  const items = (outfit ? [layers, ...random] : random).map(([title, detail]) => ({
    title, detail: outfit && weather?.rain ? `${detail} 记得带折叠伞。` : detail,
  }));
  return { kind, weather: weather ?? null, items };
}
