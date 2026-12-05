-- ============================================================================
-- Config.lua  配置表（数值 / 文案 / 掉率 / 升级 / 等级 / 扩建），逻辑不写魔法数字
-- ============================================================================

local Config = {}

Config.SAVE_VERSION = 4

-- ---------------------------------------------------------------- 开局 / 节奏
Config.START_COINS = 260
Config.START_REP = 20            -- 口碑 0~100
Config.DAY_LENGTH = 180          -- 每个营业日真实秒数（3 分钟一局）
Config.OPEN_HOUR = 9
Config.CLOSE_HOUR = 21
Config.CLOSE_GRACE = 25          -- 打烊后最多再等多少秒让店内顾客离开
Config.NIGHT_FADE_SEC = 4.0      -- 打烊夜晚→天亮自动过渡时长（秒）
Config.REPORT_BANNER_SEC = 3.0   -- 日报横幅停驻时长（秒）
Config.DT_MAX = 0.05             -- 单帧 dt 上限，防切后台回来瞬移

Config.AUTOSAVE_LOCAL = 30       -- 本地自动保存周期（秒）
Config.AUTOSAVE_CLOUD = 120      -- 云端自动保存周期（秒）
Config.CLOUD_TIMEOUT = 10        -- 云请求看门狗（秒）

Config.OFFLINE_RATE = 0.4        -- 离线收益折算系数
Config.OFFLINE_CAP_BASE = 7200   -- 基础离线上限 2 小时（秒）
Config.OFFLINE_CAP_LV7 = 28800   -- 7 级解锁夜班店员：上限 8 小时（秒）
Config.OFFLINE_MIN_SEC = 60      -- 离线不足 60 秒不弹欢迎回来

-- ---------------------------------------------------------------- 品质（6 档：灰→绿→蓝→紫→金→红彩）
Config.QUALITIES = {
    { id = 1, name = "盗版", full = "盗版书",     mult = 0.5,  rep = -1, color = { 154, 160, 166 }, glow = { 200, 205, 210 } },
    { id = 2, name = "二手", full = "二手书",     mult = 0.8,  rep = 0,  color = { 92, 184, 92 },   glow = { 155, 226, 155 } },
    { id = 3, name = "平装", full = "平装本",     mult = 1.0,  rep = 0,  color = { 61, 155, 240 },  glow = { 140, 200, 255 } },
    { id = 4, name = "精装", full = "精装本",     mult = 2.5,  rep = 0,  color = { 162, 92, 240 },  glow = { 210, 168, 255 } },
    { id = 5, name = "签名", full = "限量签名版", mult = 8.0,  rep = 2,  color = { 255, 179, 32 },  glow = { 255, 224, 138 } },
    { id = 6, name = "孤本", full = "传世孤本",   mult = 30.0, rep = 5,  color = { 255, 77, 94 },   glow = { 255, 176, 184 } },
}
Config.Q_PIRATE, Config.Q_USED, Config.Q_PAPER, Config.Q_HARD, Config.Q_SIGNED, Config.Q_RARE = 1, 2, 3, 4, 5, 6

-- ---------------------------------------------------------------- 类别
Config.GENRES = {
    { id = 1, name = "小说", color = { 214, 82, 70 } },
    { id = 2, name = "漫画", color = { 246, 156, 52 } },
    { id = 3, name = "科普", color = { 82, 176, 96 } },
    { id = 4, name = "历史", color = { 150, 98, 62 } },
    { id = 5, name = "诗歌", color = { 70, 170, 186 } },
}

-- ---------------------------------------------------------------- 书目（虚构书名 ≤4 字，含一句话温暖简介）
Config.TITLES = {
    { id = 1,  name = "雨巷来信", genre = 1, base = 26, blurb = "油纸伞下的旧信封，藏着整座城最柔软的雨声。" },
    { id = 2,  name = "猫的晚餐", genre = 1, base = 22, blurb = "橘猫坐在壁炉旁摇尾巴，等一杯热牛奶。" },
    { id = 3,  name = "长夜灯塔", genre = 1, base = 30, blurb = "海雾再浓，山崖顶那盏暖灯始终为你留门。" },
    { id = 4,  name = "红砖旧梦", genre = 1, base = 28, blurb = "藤蔓爬满红砖院墙，午后的阳光像蜂蜜一样慢。" },
    { id = 5,  name = "勇者便当", genre = 2, base = 18, blurb = "打败魔王前，先把妈妈做的鸡蛋卷吃光。" },
    { id = 6,  name = "喵星特工", genre = 2, base = 20, blurb = "墨镜一戴，今天也去巷口拯救被抢走的鱼干。" },
    { id = 7,  name = "机甲少女", genre = 2, base = 24, blurb = "齿轮转动起来时，连书包都会变成飞翔的翅膀。" },
    { id = 8,  name = "热血球场", genre = 2, base = 18, blurb = "夕阳把影子拉得很长，最后一投划出金色弧线。" },
    { id = 9,  name = "星海漫游", genre = 3, base = 32, blurb = "翻开这一页，像坐着热气球飘过银河边缘。" },
    { id = 10, name = "微观森林", genre = 3, base = 28, blurb = "露珠落在青苔上，蚂蚁正忙着盖一座小木屋。" },
    { id = 11, name = "恐龙日记", genre = 3, base = 24, blurb = "亿万年前的大脚印里，还留着蕨叶的清香。" },
    { id = 12, name = "云的秘密", genre = 3, base = 26, blurb = "积雨云和棉花糖一样蓬松，只是口袋里装着闪电。" },
    { id = 13, name = "古城砖瓦", genre = 4, base = 34, blurb = "每一道青苔纹路，都是时光悄悄盖下的邮戳。" },
    { id = 14, name = "丝路驼铃", genre = 4, base = 36, blurb = "漫天黄沙之外，绿洲泉水边有刚烤好的饼香。" },
    { id = 15, name = "老街旧事", genre = 4, base = 26, blurb = "修表铺和糖炒栗子摊，挤在一条石板路尽头。" },
    { id = 16, name = "江湖往事", genre = 4, base = 30, blurb = "一壶清茶讲完半生风雪，侠客把剑收进竹篮。" },
    { id = 17, name = "晚风集",   genre = 5, base = 20, blurb = "傍晚吹过窗帘的风，把未说完的诗句念完。" },
    { id = 18, name = "月光邮差", genre = 5, base = 24, blurb = "深夜骑单车的少年，往每个梦里塞一颗薄荷糖。" },
    { id = 19, name = "海边信笺", genre = 5, base = 22, blurb = "潮汐退去时，白沙滩上留着写给夏天的短句。" },
    { id = 20, name = "落叶诗",   genre = 5, base = 18, blurb = "风把银杏叶夹进页码，秋天就在掌心合上了。" },
}

Config.RENT_RATE = 0.25          -- 借阅费 = 售价 × 25%
Config.RENT_MIN = 2
Config.RENT_DAYS = 1             -- 借出 N 天后自动归还入库
Config.SEAT_FEE = 5              -- 座位阅读费
Config.READ_BUY_CHANCE = 0.3     -- 看完后顺手买下的概率
Config.COLLECTOR_BONUS = 0.2     -- 书虫/收藏家买高品书额外加价
Config.CABINET_MULT = 1.3        -- 展柜陈列（精装及以上）售价 ×1.3
Config.TIP_RATE = 0.10           -- 签名以上书成交小费 = 售价 × 10%
Config.TIP_TIMEOUT = 20          -- 20 秒未点自动收一半

-- ---------------------------------------------------------------- 书店等级（1~10 级，经验=累计营收）
Config.LEVELS = {
    { lv = 1,  xp = 0,      title = "初开新店", unlock = "旧书福袋 · 初始场地开张" },
    { lv = 2,  xp = 500,    title = "巷口小店", unlock = "解锁「新书盲盒」" },
    { lv = 3,  xp = 1500,   title = "书香初成", unlock = "解锁书架陈列模式" },
    { lv = 4,  xp = 4000,   title = "人气书屋", unlock = "解锁「典藏盲盒」" },
    { lv = 5,  xp = 9000,   title = "藏书名邸", unlock = "吸引「收藏家」顾客上门" },
    { lv = 6,  xp = 18000,  title = "人文沙龙", unlock = "解锁「珍本秘匣」" },
    { lv = 7,  xp = 35000,  title = "灯火书房", unlock = "解锁「夜班店员」（离线上限 8 小时）" },
    { lv = 8,  xp = 65000,  title = "城市地标", unlock = "解锁「传世宝箱」" },
    { lv = 9,  xp = 120000, title = "金字招牌", unlock = "全店客流永久 +20%" },
    { lv = 10, xp = 220000, title = "传世书殿", unlock = "满级金色徽章 · 荣耀加身" },
}

-- ---------------------------------------------------------------- 盲盒（5 档，rates 为品质 1~6 权重）
Config.BOXES = {
    { id = 1, name = "旧书福袋", cost = 40,  unlockLv = 1, count = 3,
      rates = { 40, 38, 18, 4, 0, 0 },     color = { 176, 120, 72 } },
    { id = 2, name = "新书盲盒", cost = 90,  unlockLv = 2, count = 3,
      rates = { 5, 15, 52, 22, 5.5, 0.5 }, color = { 72, 138, 220 } },
    { id = 3, name = "典藏盲盒", cost = 220, unlockLv = 4, count = 3,
      rates = { 0, 0, 25, 50, 22, 3 },     color = { 150, 84, 214 },
      pity = 10, pityQ = 5, pityDesc = "10 盒必出签名" },
    { id = 4, name = "珍本秘匣", cost = 440, unlockLv = 6, count = 3,
      rates = { 0, 0, 0, 55, 38, 7 },      color = { 232, 168, 44 },
      pity = 20, pityQ = 6, pityDesc = "20 盒必出孤本" },
    { id = 5, name = "传世宝箱", cost = 680, unlockLv = 8, count = 3,
      rates = { 0, 0, 0, 30, 55, 15 },     color = { 220, 68, 80 },
      pity = 10, pityQ = 6, pityDesc = "10 盒必出孤本" },
}

-- ---------------------------------------------------------------- 饮品（鲜榨果汁机）
Config.DRINKS = {
    { id = 1, name = "柠檬汁", price = 8,  brew = 1.6, color = { 250, 222, 70 },  fruit = { 246, 214, 52 }, fruitHi = { 255, 246, 150 }, unlock = 0 },
    { id = 2, name = "橙汁",   price = 12, brew = 2.0, color = { 255, 150, 40 },  fruit = { 250, 140, 30 }, fruitHi = { 255, 200, 110 }, unlock = 0 },
    { id = 3, name = "西瓜汁", price = 16, brew = 2.4, color = { 240, 70, 80 },   fruit = { 70, 170, 70 },  fruitHi = { 240, 80, 90 },   unlock = 1 },
    { id = 4, name = "葡萄汁", price = 22, brew = 2.8, color = { 150, 70, 190 },  fruit = { 130, 60, 170 }, fruitHi = { 200, 140, 230 }, unlock = 2 },
}

-- ---------------------------------------------------------------- 升级（员工培训 + 店内设施，×1.5 价格梯度；书架与座位改为自由建造）
Config.UPGRADES = {
    { id = "menu",    name = "果汁",   costs = { 225, 450 },                       desc = "新果汁：西瓜 → 葡萄" },
    { id = "cashier", name = "收银员", costs = { 180, 260, 460, 820 },             desc = "雇佣/培训收银员 · 可切回自己收银" },
    { id = "barista", name = "调饮师", costs = { 220, 340, 580 },                  desc = "雇佣/培训调饮师 · 可切回自己调饮" },
    { id = "stamina", name = "体力",   costs = { 120, 260, 500 },                  desc = "店长移速、补货与亲手服务加速" },
    { id = "sign",    name = "招牌",   costs = { 225, 450, 750, 1400 },            desc = "每级客流 +15%" },
}

-- ---------------------------------------------------------------- 自由建造家具目录
-- category: "core"(开店必需) / "func"(功能拓展) / "decor"(氛围装饰)
-- layer: "floor"(占格防堵) / "rug"(铺地不占格)
Config.FURNITURE = {
    -- 开店必需
    { id = "counter",    name = "收银台",   category = "core",  sprite = "counter",         w = 3, h = 1, rotatable = true,  layer = "floor", baseCost = 40,  costStep = 0,   maxCount = 1,  unlockLv = 1, decorScore = 4, requiredMin = 1, desc = "顾客结账借阅必备 · 站1名收银员" },
    { id = "shelf",      name = "橡木书架", category = "core",  sprite = "shelf", spriteV = "shelf_v", w = 2, h = 1, rotatable = true, layer = "floor", baseCost = 30, costStep = 25, maxCount = 14, unlockLv = 1, decorScore = 3, requiredMin = 1, desc = "陈列 4 本图书，支持横/竖旋转摆放" },
    { id = "read_table", name = "阅读桌椅", category = "core",  sprite = "table",           w = 2, h = 1, rotatable = true,  layer = "floor", baseCost = 35,  costStep = 25,  maxCount = 4,  unlockLv = 1, decorScore = 4, requiredMin = 1, desc = "配双人阅读座与暖光台灯 · +2 座位" },
    -- 功能拓展
    { id = "bar",        name = "咖啡吧台", category = "func",  sprite = "bar",             w = 3, h = 1, rotatable = true,  layer = "floor", baseCost = 120, costStep = 0,   maxCount = 1,  unlockLv = 1, decorScore = 8, desc = "配驻店调饮师，为阅读顾客现磨饮品" },
    { id = "book_table", name = "展书平台", category = "func",  sprite = "book_table",      w = 2, h = 1, rotatable = true,  layer = "floor", baseCost = 85,  costStep = 35,  maxCount = 3,  unlockLv = 1, decorScore = 5, desc = "开放式平摊精选台，同样可上架 4 本书" },
    { id = "cabinet",    name = "典藏展柜", category = "func",  sprite = "display_cabinet", w = 2, h = 1, rotatable = true,  layer = "floor", baseCost = 240, costStep = 80,  maxCount = 4,  unlockLv = 1, decorScore = 10, desc = "陈列精装以上稀缺书 · 售价 ×1.3" },
    { id = "sofa",       name = "复古沙发", category = "func",  sprite = "sofa",            w = 2, h = 1, rotatable = true,  layer = "floor", baseCost = 75,  costStep = 25,  maxCount = 5,  unlockLv = 1, decorScore = 6, desc = "松软双人读书沙发 · 大幅提升氛围" },
    -- 氛围装饰（地毯与绿植灯具）
    { id = "rug_red",    name = "波斯红毯", category = "decor", sprite = "rug_red",         w = 4, h = 3, rotatable = true,  layer = "rug",   baseCost = 45,  costStep = 15,  maxCount = 4,  unlockLv = 1, decorScore = 8, desc = "铺在地板与家具下方，自由划分心仪角落" },
    { id = "rug_green",  name = "墨绿阅览毯", category = "decor", sprite = "rug_green",     w = 4, h = 3, rotatable = true,  layer = "rug",   baseCost = 45,  costStep = 15,  maxCount = 4,  unlockLv = 1, decorScore = 8, desc = "清新草木绿纹理地毯 · 营造阅读氛围" },
    { id = "rug_blue",   name = "靛蓝小毯", category = "decor", sprite = "rug_blue",        w = 3, h = 2, rotatable = true,  layer = "rug",   baseCost = 30,  costStep = 10,  maxCount = 4,  unlockLv = 1, decorScore = 5, desc = "适合点缀咖啡角或书架过道尽头" },
    { id = "floor_lamp", name = "黄铜落地灯", category = "decor", sprite = "floor_lamp",    w = 1, h = 1, rotatable = false, layer = "floor", baseCost = 35,  costStep = 10,  maxCount = 8,  unlockLv = 1, decorScore = 5, desc = "散发柔和暖黄光晕，夜晚更温馨" },
    { id = "plant_tall", name = "阔叶盆栽", category = "decor", sprite = "plant_tall",      w = 1, h = 1, rotatable = false, layer = "floor", baseCost = 25,  costStep = 8,   maxCount = 8,  unlockLv = 1, decorScore = 4, desc = "青瓷花盆大叶绿植 · 贴墙放超好看" },
    { id = "plant_small", name = "小叶蕨盆栽", category = "decor", sprite = "plant_small",  w = 1, h = 1, rotatable = false, layer = "floor", baseCost = 18,  costStep = 5,   maxCount = 8,  unlockLv = 1, decorScore = 3, desc = "陶土矮盆栽 · 填补边角空隙" },
    { id = "globe_stand", name = "黄铜地球仪", category = "decor", sprite = "globe_stand",  w = 1, h = 1, rotatable = false, layer = "floor", baseCost = 60,  costStep = 20,  maxCount = 4,  unlockLv = 1, decorScore = 7, desc = "雕花橡木底座黄铜天体仪 · 书屋格调" },
}

-- 旧档迁移参考布局（按参考图对称结构生成，供 v1~v3 老存档平滑升级）
Config.MIGRATION_LAYOUT = {
    { type = "rug_red",     c = 1, r = 20, rot = 0, zone = "front" },
    { type = "rug_green",   c = 6, r = 15, rot = 0, zone = "front" },
    { type = "counter",     c = 1, r = 21, rot = 0, zone = "front" },
    { type = "bar",         c = 7, r = 21, rot = 0, zone = "front" },
    { type = "shelf",       c = 1, r = 14, rot = 0, zone = "front" },
    { type = "shelf",       c = 4, r = 14, rot = 0, zone = "front" },
    { type = "shelf",       c = 1, r = 17, rot = 0, zone = "front" },
    { type = "shelf",       c = 4, r = 17, rot = 0, zone = "front" },
    { type = "read_table",  c = 7, r = 16, rot = 0, zone = "front" },
    { type = "read_table",  c = 7, r = 18, rot = 0, zone = "front" },
    { type = "plant_tall",  c = 0, r = 23, rot = 0, zone = "front" },
    { type = "floor_lamp",  c = 0, r = 21, rot = 0, zone = "front" },
    { type = "rug_blue",    c = 13, r = 15, rot = 0, zone = "reading" },
    { type = "shelf",       c = 12, r = 12, rot = 0, zone = "reading" },
    { type = "shelf",       c = 15, r = 12, rot = 0, zone = "reading" },
    { type = "read_table",  c = 14, r = 16, rot = 0, zone = "reading" },
    { type = "read_table",  c = 14, r = 19, rot = 0, zone = "reading" },
    { type = "sofa",        c = 12, r = 14, rot = 0, zone = "reading" },
    { type = "floor_lamp",  c = 11, r = 13, rot = 0, zone = "reading" },
    { type = "rug_red",     c = 2, r = 4, rot = 0, zone = "gallery" },
    { type = "cabinet",     c = 1, r = 4, rot = 0, zone = "gallery" },
    { type = "cabinet",     c = 5, r = 4, rot = 0, zone = "gallery" },
    { type = "cabinet",     c = 1, r = 8, rot = 0, zone = "gallery" },
    { type = "cabinet",     c = 5, r = 8, rot = 0, zone = "gallery" },
    { type = "globe_stand", c = 4, r = 5, rot = 0, zone = "gallery" },
    { type = "shelf",       c = 0, r = 2, rot = 0, zone = "gallery" },
    { type = "shelf",       c = 3, r = 2, rot = 0, zone = "gallery" },
    { type = "shelf",       c = 6, r = 2, rot = 0, zone = "gallery" },
    { type = "shelf",       c = 10, r = 2, rot = 0, zone = "corridor" },
    { type = "shelf",       c = 13, r = 2, rot = 0, zone = "corridor" },
    { type = "shelf",       c = 10, r = 5, rot = 0, zone = "corridor" },
    { type = "shelf",       c = 14, r = 5, rot = 0, zone = "corridor" },
    { type = "book_table",  c = 10, r = 8, rot = 0, zone = "corridor" },
    { type = "book_table",  c = 14, r = 8, rot = 0, zone = "corridor" },
}

Config.STAFF = {
    cashier = { 2.0, 1.6, 1.3, 1.0, 0.8 },         -- lv 0..4 单人收银耗时（秒）
    barista = { 1.0, 0.8, 0.65, 0.5 },             -- lv 0..3 榨汁耗时倍率
    staminaSpeed = { 1.0, 1.2, 1.4, 1.6 },         -- lv 0..3 店长移速倍率
    staminaCarry = { 2, 3, 4, 6 },                 -- lv 0..3 每次补货最多带几本
}
Config.SIGN_FACTOR = 0.15
Config.LV9_SPAWN_BONUS = 0.20

-- ---------------------------------------------------------------- 书架陈列模式 & 扩建区域
Config.SHELF_MODES = { "high", "balanced", "manual" }
Config.SHELF_MODE_NAMES = { high = "高价优先", balanced = "品质均衡", manual = "手动整理" }

Config.ZONES = {
    { id = "front",    name = "初始场地", unlockLv = 1, cost = 0,    furnCap = 10, desc = "初始毛坯大厅 · 最多摆放 10 件家具，自由布局开张" },
    { id = "reading",  name = "东侧场地", unlockLv = 1, cost = 600,  furnCap = 6,  desc = "向东扩建场地 · 家具上限 +6 · 自由 DIY 任意功能" },
    { id = "gallery",  name = "北区场地", unlockLv = 1, cost = 2400, furnCap = 8,  desc = "向北扩建场地 · 家具上限 +8 · 自由 DIY 任意功能" },
    { id = "corridor", name = "东北场地", unlockLv = 1, cost = 6000, furnCap = 10, desc = "大型扩建场地 · 家具上限 +10 · 自由 DIY 任意功能" },
}

-- ---------------------------------------------------------------- 店内行为
Config.PLAYER_SPEED = 3.6        -- 格/秒
Config.BARISTA_SPEED = 3.2
Config.CUSTOMER_SPEED = 2.3
Config.BROWSE_TIME = { 1.2, 2.0 }
Config.READ_TIME = { 12, 18 }
Config.QUEUE_PATIENCE = 32
Config.DRINK_PATIENCE = 34
Config.CONFUSED_TIME = 1.5

Config.SPAWN_BASE = 8.4          -- 口碑 0 时的来客间隔（秒）
Config.SPAWN_REP_CUT = 0.55      -- 口碑 100 时间隔缩短 55%
Config.MAX_CUSTOMERS = 24
Config.FURN_CUST_BASE = 2        -- 基础客流容量，随摆放家具增长
Config.FURN_SPAWN_STEP = 0.05    -- 每多摆一件家具，来客频率 +5%

Config.REP_SERVED = 1
Config.REP_ANGRY = -2
Config.REP_NO_BOOK = -1

-- ---------------------------------------------------------------- 顾客类型
Config.CUSTOMER_TYPES = {
    { id = "student",   name = "学生",   weight = 45, budget = 60,
      intents = { buy = 25, borrow = 45, read = 30 }, genres = { [2] = 3, [1] = 2 }, minQ = 1 },
    { id = "worker",    name = "上班族", weight = 40, budget = 150,
      intents = { buy = 45, borrow = 15, read = 40 }, genres = { [3] = 2, [4] = 2, [1] = 1 }, minQ = 1 },
    { id = "bookworm",  name = "书虫",   weight = 10, budget = 600,
      intents = { buy = 75, borrow = 5, read = 20 }, genres = { [4] = 2, [5] = 2 }, minQ = 3, repWeight = 0.25 },
    { id = "collector", name = "收藏家", weight = 3,  budget = 4000, unlockLv = 5, cabWeight = 2,
      intents = { buy = 92, borrow = 0, read = 8 }, genres = { [1] = 1, [3] = 2, [4] = 3, [5] = 2 }, minQ = 4, repWeight = 0.1 },
}

Config.HAIR_COLORS = { { 58, 40, 32 }, { 30, 26, 24 }, { 150, 92, 46 }, { 222, 184, 96 }, { 120, 60, 40 }, { 90, 90, 100 } }
Config.SHIRT_COLORS = { { 220, 84, 84 }, { 84, 150, 220 }, { 240, 190, 70 }, { 120, 190, 110 }, { 170, 110, 200 }, { 236, 140, 170 }, { 90, 200, 200 } }
Config.PANTS_COLORS = { { 60, 70, 110 }, { 70, 60, 50 }, { 40, 40, 48 }, { 110, 96, 80 } }
Config.SKIN_COLORS = { { 252, 214, 176 }, { 236, 190, 150 }, { 200, 150, 110 } }

-- ---------------------------------------------------------------- 图鉴套装 / 委托 / 装修 / 公告 / 兑换码
Config.GENRE_BONUSES = {
    [1] = { id = "sell",     val = 0.10, desc = "卖书售价 +10%" },
    [2] = { id = "rent",     val = 0.15, desc = "借书费 +15%" },
    [3] = { id = "drink",    val = 0.15, desc = "果汁售价 +15%" },
    [4] = { id = "spawn",    val = 0.10, desc = "客流 +10%" },
    [5] = { id = "patience", val = 0.15, desc = "顾客耐心 +15%" },
}

Config.COLLECT_MILESTONES = {
    { count = 30,  sell = 0.05, order = 0.05, desc = "收集30种 售/委+5%" },
    { count = 60,  sell = 0.10, order = 0.10, desc = "收集60种 售/委+10%" },
    { count = 90,  sell = 0.15, order = 0.15, desc = "收集90种 售/委+15%" },
    { count = 120, sell = 0.25, order = 0.25, desc = "全图鉴 售/委+25%" },
}

Config.ORDER_MAX = 3
Config.ORDER_CLIENTS = {
    { name = "林阿姨", genres = { 1, 4 }, mult = 1.65, rep = 2, days = 2 },
    { name = "小周",   genres = { 2, 3 }, mult = 1.55, rep = 2, days = 2 },
    { name = "陈教授", genres = { 3, 4 }, mult = 1.80, rep = 3, days = 3 },
    { name = "阿杰",   genres = { 2, 5 }, mult = 1.60, rep = 2, days = 2 },
    { name = "苏诗人", genres = { 5, 1 }, mult = 1.75, rep = 3, days = 3 },
    { name = "老王",   genres = { 1, 2, 3, 4, 5 }, mult = 1.85, rep = 4, days = 3 },
}

-- 装修主题（v2 全线提亮：墙明度≥70%，地板≥60%，星空夜读偏蓝不发暗）
Config.DECOR_THEMES = {
    { id = "classic",   name = "暖灯旧屋", cost = 0,   desc = "奶油灰泥与蜂蜜橡木暖阳",   buffDesc = "经典氛围 无额外加成", buff = {},
      wall = { 243, 230, 204 }, wallHi = { 250, 242, 224 }, wainscot = { 185, 138, 94 },
      floorA = { 217, 169, 106 }, floorB = { 206, 158, 100 }, rug = { 184, 82, 74 },
      wash = nil, washA = 0, bulb = { 255, 222, 138 }, swatch = { 217, 169, 106 } },
    { id = "botanical", name = "绿意花房", cost = 390, desc = "薄荷粉墙与阳光原木地板",   buffDesc = "顾客耐心 +15%",       buff = { patience = 0.15 },
      wall = { 214, 238, 218 }, wallHi = { 232, 246, 234 }, wainscot = { 136, 184, 132 },
      floorA = { 224, 202, 158 }, floorB = { 212, 188, 144 }, rug = { 104, 174, 120 },
      wash = { 110, 210, 150 }, washA = 14, bulb = { 180, 246, 198 }, swatch = { 104, 186, 118 } },
    { id = "midnight",  name = "星空夜读", cost = 630, desc = "晴空靛蓝与月光银白橡木",   buffDesc = "座位与借书 +20%",     buff = { seat = 0.20, rent = 0.20 },
      wall = { 186, 204, 238 }, wallHi = { 210, 224, 248 }, wainscot = { 126, 146, 192 },
      floorA = { 188, 184, 210 }, floorB = { 174, 170, 198 }, rug = { 104, 122, 198 },
      wash = { 96, 136, 230 }, washA = 16, bulb = { 186, 224, 255 }, swatch = { 104, 156, 236 } },
    { id = "retro",     name = "复古唱片", cost = 980, desc = "杏桃暖壁与焦糖蜂蜡地板",   buffDesc = "卖书与果汁 +12%",     buff = { sell = 0.12, drink = 0.12 },
      wall = { 244, 214, 192 }, wallHi = { 252, 230, 210 }, wainscot = { 192, 126, 92 },
      floorA = { 226, 178, 128 }, floorB = { 214, 166, 116 }, rug = { 204, 116, 66 },
      wash = { 240, 168, 90 }, washA = 14, bulb = { 255, 208, 120 }, swatch = { 232, 148, 72 } },
}

Config.NOTICE_VERSION = 4
Config.NOTICES = {
    { ver = 4, title = "v3.0 自由建造与高精像素焕新", lines = {
        "1. 32-bit 高精像素场景全面重制，新增日光斜柱、灯晕与接触阴影",
        "2. 毛坯起步自由建造：随时点击「装修」选购并摆放心仪家具与地毯",
        "3. 金币直接扩建场地与家具容量，单指拖动、双指缩放自由布局",
        "4. 家具数量越多客流容量越高，形成扩建→增设→增收的正循环",
        "5. 书架、展台、展柜、阅读座随时调整，书本安全自动退库不丢失",
    } },
}

Config.REDEEM_CODES = {
    SHUYE2026 = { coins = 120, desc = "启动金币 +120" },
    BOOKDAY   = { coins = 80,  books = { "9:4" }, desc = "金币+80 赠精装星海漫游" },
    JUICE666  = { coins = 100, rep = 5, desc = "金币+100 口碑+5" },
    VIPREAD   = { coins = 150, books = { "18:4" }, desc = "金币+150 赠精装月光邮差" },
}

-- ---------------------------------------------------------------- 工具
function Config.Find(list, id)
    for _, v in ipairs(list) do
        if v.id == id then return v end
    end
    return nil
end

return Config
