-- ============================================================================
-- Config.lua  配置表（数值 / 文案 / 掉率 / 升级 / 等级 / 扩建），逻辑不写魔法数字
-- ============================================================================

local Config = {}

Config.SAVE_VERSION = 6

-- ---------------------------------------------------------------- 开局 / 节奏
Config.START_COINS = 260
Config.START_REP = 20            -- 口碑 0~100
Config.DAY_LENGTH = 180          -- 每个营业日真实秒数（3 分钟一局）
Config.OPEN_HOUR = 9
Config.CLOSE_HOUR = 21
Config.CLOSE_GRACE = 25          -- 打烊后最多再等多少秒让店内顾客离开
Config.NIGHT_FADE_SEC = 12.0     -- 打烊夜晚→天亮自动过渡时长（秒）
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

-- ---------------------------------------------------------------- 书目（V9：公版世界名著总表 × 5 档历史地位）
local Books = require("data/Books")
Config.BOOK_TIERS = Books.TIERS
Config.TITLES = Books.TITLES
Config.GENRE_SET_GOAL = 10       -- 收集单类 10 本不同名著即可激活该类别套装加成

Config.RENT_RATE = 0.25          -- 借阅费 = 售价 × 25%
Config.RENT_MIN = 2
Config.RENT_DAYS = 2             -- 借出 N 天后自动归还入库（默认兜底）
Config.RENT_DAYS_RANGE = { 1, 3 } -- 每位借书顾客随机借阅天数范围（1~3 天）
Config.SEAT_FEE = 5              -- 座位阅读费
Config.READ_BUY_CHANCE = 0.3     -- 看完后顺手买下的概率
Config.COLLECTOR_BONUS = 0.2     -- 书虫/收藏家买高品书额外加价
Config.CABINET_MULT = 1.3        -- 展柜陈列（精装及以上）售价 ×1.3
Config.TIP_RATE = 0.10           -- 签名以上书成交小费 = 售价 × 10%
Config.TIP_TIMEOUT = 20          -- 20 秒未点自动收一半

-- ---------------------------------------------------------------- 书店星级评定（1~5 星，三项指标齐备后主动升星）
Config.LEVELS = {
    { lv = 1, xp = 0, needCollect = 0,  needDecor = 0,   needRep = 0,  title = "一星街角铺", unlock = "旧书福袋 · 温馨起步" },
    { lv = 2, xp = 1, needCollect = 10, needDecor = 20,  needRep = 24, title = "二星书香屋", unlock = "解锁新书盲盒 · 书架模式" },
    { lv = 3, xp = 2, needCollect = 22, needDecor = 48,  needRep = 38, title = "三星人文馆", unlock = "解锁典藏盲盒 · 收藏家贵宾" },
    { lv = 4, xp = 3, needCollect = 38, needDecor = 82,  needRep = 56, title = "四星藏书府", unlock = "解锁珍本秘匣 · 夜班8h离线" },
    { lv = 5, xp = 4, needCollect = 60, needDecor = 125, needRep = 74, title = "五星文化地标", unlock = "解锁传世宝箱 · 客流永久+20%" },
}

-- ---------------------------------------------------------------- 盲盒（5 档，单开 / 十连开（9折），rates 为品质 1~6 权重，tierWeights 为历史地位 1~5 权重）
Config.BOXES = {
    { id = 1, name = "旧书福袋", cost = 20,  cost10 = 180,  unlockLv = 1, count = 1,
      rates = { 40, 38, 18, 4, 0, 0 },     tierWeights = { 46, 30, 15, 7, 2 },  color = { 176, 120, 72 } },
    { id = 2, name = "新书盲盒", cost = 40,  cost10 = 360,  unlockLv = 2, count = 1,
      rates = { 5, 15, 52, 22, 5.5, 0.5 }, tierWeights = { 24, 32, 24, 14, 6 }, color = { 72, 138, 220 } },
    { id = 3, name = "典藏盲盒", cost = 90,  cost10 = 810,  unlockLv = 3, count = 1,
      rates = { 0, 0, 25, 50, 22, 3 },     tierWeights = { 10, 20, 30, 26, 14 }, color = { 150, 84, 214 },
      pity = 10, pityQ = 5, pityDesc = "10 抽必出签名" },
    { id = 4, name = "珍本秘匣", cost = 180, cost10 = 1620, unlockLv = 4, count = 1,
      rates = { 0, 0, 0, 55, 38, 7 },      tierWeights = { 4, 12, 24, 34, 26 }, color = { 232, 168, 44 },
      pity = 20, pityQ = 6, pityDesc = "20 抽必出孤本" },
    { id = 5, name = "传世宝箱", cost = 280, cost10 = 2520, unlockLv = 5, count = 1,
      rates = { 0, 0, 0, 30, 55, 15 },     tierWeights = { 0, 6, 18, 36, 40 },  color = { 220, 68, 80 },
      pity = 10, pityQ = 6, pityDesc = "10 抽必出孤本" },
}

-- ---------------------------------------------------------------- 每日直购书市商城（后期补齐缺书收藏专用高价货架）
Config.MALL_SIZE = 6
Config.MALL_REFRESH_COST = 60
Config.MALL_MIN_PRICE = 50
Config.MALL_MARKUP_BY_Q = { 2.5, 2.8, 3.0, 3.5, 4.0, 4.5 }

-- ---------------------------------------------------------------- 饮品（鲜榨果汁机）
Config.DRINKS = {
    { id = 1, name = "柠檬汁", price = 8,  brew = 1.6, color = { 250, 222, 70 },  fruit = { 246, 214, 52 }, fruitHi = { 255, 246, 150 }, unlock = 0 },
    { id = 2, name = "橙汁",   price = 12, brew = 2.0, color = { 255, 150, 40 },  fruit = { 250, 140, 30 }, fruitHi = { 255, 200, 110 }, unlock = 0 },
    { id = 3, name = "西瓜汁", price = 16, brew = 2.4, color = { 240, 70, 80 },   fruit = { 70, 170, 70 },  fruitHi = { 240, 80, 90 },   unlock = 1 },
    { id = 4, name = "葡萄汁", price = 22, brew = 2.8, color = { 150, 70, 190 },  fruit = { 130, 60, 170 }, fruitHi = { 200, 140, 230 }, unlock = 2 },
}

Config.SHELF_CAPS = { 4, 6, 8, 12 } -- 书架容量等级（Lv0..Lv3）
Config.CABINET_CAPS = { 2, 4, 6, 8 } -- 典藏展柜孤本席位等级（Lv0..Lv3）
Config.CABINET_UPGRADE_COSTS = { 350, 900, 2200 }
Config.CABINET_TIP_MULTS = { 1.0, 1.25, 1.55, 2.0 }

-- ---------------------------------------------------------------- 升级（员工培训 + 店内设施，×1.5 价格梯度；书架与座位改为自由建造）
Config.UPGRADES = {
    { id = "menu",     name = "果汁",     costs = { 225, 450 },                       desc = "新果汁：西瓜 → 葡萄" },
    { id = "cashier",  name = "收银员",   costs = { 180, 260, 460, 820 },             desc = "雇佣/培训收银员 · 可切回自己收银" },
    { id = "barista",  name = "调饮师",   costs = { 220, 340, 580 },                  desc = "雇佣/培训调饮师 · 可切回自己调饮" },
    { id = "stamina",  name = "体力",     costs = { 120, 260, 500 },                  desc = "店长移速、补货与亲手服务加速" },
    { id = "sign",     name = "招牌",     costs = { 225, 450, 750, 1400 },            desc = "每级客流 +15%" },
    { id = "shelfCap", name = "书架扩容", costs = { 160, 380, 760 },                  desc = "所有书架/展台容量：4→6→8→12 本" },
}

-- ---------------------------------------------------------------- 自由建造家具目录
-- category: "core"(开店必需) / "func"(功能拓展) / "decor"(氛围装饰)
-- layer: "floor"(占格防堵) / "rug"(铺地不占格)
Config.FURNITURE = {
    -- 开店必需
    { id = "counter",    name = "收银台",   category = "core",  sprite = "counter",         w = 3, h = 1, rotatable = false, layer = "floor", baseCost = 40,  costStep = 0,   maxCount = 1,  unlockLv = 1, decorScore = 4, requiredMin = 1, desc = "顾客结账借阅必备 · 站1名收银员" },
    { id = "shelf",      name = "橡木书架", category = "core",  sprite = "shelf", spriteV = "shelf_v", w = 2, h = 1, rotatable = true, layer = "floor", baseCost = 30, costStep = 25, maxCount = 14, unlockLv = 1, decorScore = 3, requiredMin = 1, desc = "基础陈列 4 本图书，可升级扩容至 12 本，支持横/竖旋转摆放" },
    { id = "read_table", name = "阅读桌椅", category = "core",  sprite = "table",           w = 2, h = 1, rotatable = true,  layer = "floor", baseCost = 35,  costStep = 25,  maxCount = 4,  unlockLv = 1, decorScore = 4, requiredMin = 1, desc = "配双人阅读座与暖光台灯 · +2 座位" },
    -- 功能拓展
    { id = "bar",        name = "咖啡吧台", category = "func",  sprite = "bar",             w = 3, h = 1, rotatable = false, layer = "floor", baseCost = 120, costStep = 0,   maxCount = 1,  unlockLv = 1, decorScore = 8, desc = "配驻店调饮师，为阅读顾客现磨饮品" },
    { id = "book_table", name = "展书平台", category = "func",  sprite = "book_table",      w = 2, h = 1, rotatable = false, layer = "floor", baseCost = 85,  costStep = 35,  maxCount = 3,  unlockLv = 1, decorScore = 5, desc = "开放式平摊精选台，随书架扩容可摆至 12 本" },
    { id = "cabinet",     name = "典藏展柜", category = "func",  sprite = "display_cabinet", w = 2, h = 1, rotatable = false, layer = "floor", baseCost = 240, costStep = 80,  maxCount = 4,  unlockLv = 1, decorScore = 10, desc = "专展孤本 · 不卖不借 · 升客流与打赏" },
    { id = "trophy_case", name = "荣誉奖杯柜", category = "func",  sprite = "trophy_case",     w = 2, h = 1, rotatable = false, layer = "floor", baseCost = 180, costStep = 140, maxCount = 2,  unlockLv = 1, decorScore = 12, desc = "陈列赛事金银奖杯，提升全店客流" },
    { id = "merch_rack",  name = "文创精品架", category = "func",  sprite = "merch_rack",      w = 2, h = 1, rotatable = false, layer = "floor", baseCost = 160, costStep = 120, maxCount = 2,  unlockLv = 1, decorScore = 8,  desc = "陈列售卖游园会赢取的名著文创周边" },
    { id = "sofa",       name = "复古沙发", category = "func",  sprite = "sofa",            w = 2, h = 1, rotatable = false, layer = "floor", baseCost = 75,  costStep = 25,  maxCount = 5,  unlockLv = 1, decorScore = 6, desc = "松软双人读书沙发 · 大幅提升氛围" },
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
    { type = "rug_red",     c = 4, r = 19, rot = 0, zone = "front" },
    { type = "rug_green",   c = 9, r = 15, rot = 0, zone = "front" },
    { type = "counter",     c = 5, r = 21, rot = 0, zone = "front" },
    { type = "bar",         c = 10, r = 21, rot = 0, zone = "front" },
    { type = "shelf",       c = 5, r = 14, rot = 0, zone = "front" },
    { type = "shelf",       c = 10, r = 14, rot = 0, zone = "front" },
    { type = "shelf",       c = 5, r = 17, rot = 0, zone = "front" },
    { type = "read_table",  c = 10, r = 16, rot = 0, zone = "front" },
    { type = "read_table",  c = 10, r = 18, rot = 0, zone = "front" },
    { type = "plant_tall",  c = 4, r = 23, rot = 0, zone = "front" },
    { type = "floor_lamp",  c = 4, r = 21, rot = 0, zone = "front" },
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
    { id = "front",    name = "街角小书铺", unlockLv = 1, cost = 0,    furnCap = 10, desc = "10×12 温馨小书铺 · 最多摆放 10 件家具" },
    { id = "reading",  name = "临街书屋",   unlockLv = 1, cost = 600,  furnCap = 6,  desc = "扩建为 14×14 临街书屋 · 家具上限 +6" },
    { id = "gallery",  name = "复古沙龙馆", unlockLv = 1, cost = 2400, furnCap = 8,  desc = "扩建为 16×18 沙龙书馆 · 家具上限 +8" },
    { id = "corridor", name = "传世藏书殿", unlockLv = 1, cost = 6000, furnCap = 10, desc = "扩建为 18×22 宏大殿堂 · 家具上限 +10" },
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

-- ---------------------------------------------------------------- 客流定价档位与日常推广活动
Config.PRICE_TIERS = {
    { id = 1, name = "8折引流",  mult = 0.80, traffic = 1.35, tag = "8折 · 客流+35%" },
    { id = 2, name = "标准定价", mult = 1.00, traffic = 1.00, tag = "原价 · 均衡" },
    { id = 3, name = "精品溢价", mult = 1.20, traffic = 0.78, tag = "1.2倍 · 客流-22%" },
}

Config.CAMPAIGNS = {
    { id = "flyer",   name = "街口传单", short = "传单特惠", badge = "+30%", cost = 40,  traffic = 0.30, rep = 0, tag = "客流+30%" },
    { id = "reading", name = "畅读特惠", short = "畅读特惠", badge = "+40%", cost = 70,  traffic = 0.40, rep = 1, tag = "客流+40% 碑+1" },
    { id = "signing", name = "新书签售", short = "新书签售", badge = "+55%", cost = 120, traffic = 0.55, rep = 3, tag = "客流+55% 碑+3" },
}

-- ---------------------------------------------------------------- 随机事件概率与阈值
Config.EVENT_OVERDUE_RATE  = 0.16
Config.EVENT_LOST_RATE     = 0.08
Config.EVENT_DAMAGE_RATE   = 0.12
Config.EVENT_INTRADAY_RATE = 0.45

-- ---------------------------------------------------------------- 顾客类型
Config.CUSTOMER_TYPES = {
    { id = "student",   name = "学生",   weight = 45, budget = 60,
      intents = { buy = 25, borrow = 45, read = 30 }, genres = { [2] = 3, [1] = 2 }, minQ = 1 },
    { id = "worker",    name = "上班族", weight = 40, budget = 150,
      intents = { buy = 45, borrow = 15, read = 40 }, genres = { [3] = 2, [4] = 2, [1] = 1 }, minQ = 1 },
    { id = "bookworm",  name = "书虫",   weight = 10, budget = 600,
      intents = { buy = 75, borrow = 5, read = 20 }, genres = { [4] = 2, [5] = 2 }, minQ = 3, repWeight = 0.25 },
    { id = "collector", name = "收藏家", weight = 3,  budget = 4000, unlockLv = 3, cabWeight = 2,
      intents = { buy = 92, borrow = 0, read = 8 }, genres = { [1] = 1, [3] = 2, [4] = 3, [5] = 2 }, minQ = 4, repWeight = 0.1 },
}

Config.CUSTOMER_NAMES = {
    "林同学", "小周", "陈女士", "阿杰", "苏小姐", "老王",
    "许同学", "白先生", "唐阿姨", "沈姑娘", "顾博士", "陆小姐",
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
    { count = 80,  sell = 0.10, order = 0.10, desc = "收集80种 售/委+10%" },
    { count = 160, sell = 0.15, order = 0.15, desc = "收集160种 售/委+15%" },
    { count = 300, sell = 0.25, order = 0.25, desc = "收集300种 售/委+25%" },
}

-- ---------------------------------------------------------------- 读者公认名著套系羁绊（12 组，严选公认系列）
Config.BOOK_BONDS = {
    { id = "four_classics", name = "四大名著",         ids = { 1, 6, 7, 8 },       buff = { sell = 0.12 },     desc = "全店书售价 +12%" },
    { id = "shakespeare_4", name = "莎士比亚四大悲剧", ids = { 105, 119, 120, 121 }, buff = { tip = 0.25 },    desc = "展柜打赏 +25%" },
    { id = "verne_sea",     name = "凡尔纳海洋三部曲", ids = { 117, 36, 37 },      buff = { spawn = 0.10 },    desc = "进店客流 +10%" },
    { id = "tolstoy_3",     name = "托尔斯泰三大巨著", ids = { 9, 14, 118 },       buff = { sell = 0.10 },     desc = "全店书售价 +10%" },
    { id = "homer_2",       name = "荷马史诗双璧",     ids = { 102, 103 },         buff = { tip = 0.15 },      desc = "展柜打赏 +15%" },
    { id = "history_2",     name = "史学双璧",         ids = { 4, 75 },            buff = { order = 0.15 },    desc = "委托报酬 +15%" },
    { id = "fengsao_2",     name = "风骚源流",         ids = { 97, 98 },           buff = { rent = 0.15 },     desc = "借阅租金 +15%" },
    { id = "lidu_2",        name = "诗仙诗圣·李杜",    ids = { 113, 114 },         buff = { tip = 0.15 },      desc = "展柜打赏 +15%" },
    { id = "suxin_2",       name = "豪放词宗·苏辛",    ids = { 115, 122 },         buff = { sell = 0.08 },     desc = "全店书售价 +8%" },
    { id = "laozhuang_2",   name = "老庄之道",         ids = { 78, 86 },           buff = { patience = 0.15 }, desc = "顾客耐心 +15%" },
    { id = "kongmeng_2",    name = "孔孟之道",         ids = { 77, 85 },           buff = { rent = 0.12 },     desc = "借阅租金 +12%" },
    { id = "alice_2",       name = "爱丽丝奇境双部曲", ids = { 40, 56 },           buff = { drink = 0.15 },    desc = "饮品售价 +15%" },
}

-- ---------------------------------------------------------------- 双轨藏书里程碑（部数轨 + 孤本轨）
Config.TITLE_MILESTONES = {
    { count = 15,  title = "启蒙书屋", sell = 0.05, desc = "全店售价 +5%" },
    { count = 35,  title = "博雅书斋", rent = 0.10, desc = "借阅租金 +10%" },
    { count = 60,  title = "万卷藏馆", spawn = 0.10, desc = "进店客流 +10%" },
    { count = 90,  title = "翰林书阁", tip = 0.25, desc = "展柜打赏 +25%" },
    { count = 122, title = "传世全馆", sell = 0.20, tip = 0.50, desc = "全收益+20% 打赏+50%" },
}

Config.RARE_MILESTONES = {
    { count = 1,  title = "初得孤本", tip = 0.15, desc = "展柜打赏 +15%" },
    { count = 5,  title = "珍本名家", tip = 0.30, desc = "展柜打赏 +30%" },
    { count = 12, title = "传世藏家", tip = 0.50, spawn = 0.10, desc = "打赏+50% 客流+10%" },
    { count = 24, title = "镇馆宗师", tip = 0.80, sell = 0.15, desc = "打赏+80% 售价+15%" },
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

Config.NOTICE_VERSION = 9
Config.NOTICES = {
    { ver = 9, title = "V23 外出盛事场馆与读书沙龙", lines = {
        "1. 盛事外景：三大外出活动专属场馆画卷",
        "2. 读书沙龙：每6天可自愿举办或略过",
        "3. 热聊共读：200句读者同桌气泡讨论",
        "4. 沙龙结业：按藏书与客流赠口碑与金币",
    } },
    { ver = 8, title = "V22 5日外出盛事与文创奖杯", lines = {
        "1. 盛事日程：每5天轮换外出盛事",
        "2. 书海争锋：答题赢奖杯与奖杯柜",
        "3. 文创游园会：翻牌赢名著文创周边",
        "4. 古籍书会：蒙尘鉴宝+书友置换",
        "5. 昵称榜单：支持TapTap昵称与改名",
    } },
    { ver = 7, title = "V21 典藏展柜与阅读优化", lines = {
        "1. 典藏展柜：专展孤本，不卖不借",
        "2. 展柜加成：提升客流与读者打赏",
        "3. 名著套系：12 组公认套系+里程碑",
        "4. 沉浸阅读：居中排版，支持全屏看书",
        "5. 推广立牌：开启活动门口自动摆出",
    } },
    { ver = 6, title = "V17 暖阳手账与星级评定", lines = {
        "1. 全新暖阳欧式手账顶栏与底栏实装",
        "2. 改为 1~5 星书店评定体系",
        "3. 集齐馆藏、氛围、口碑即可申请升星",
        "4. 升星逐级解锁新盲盒与贵宾客群",
    } },
    { ver = 5, title = "v4.0 名著全藏与四阶书殿焕新", lines = {
        "1. 116 部名著专属立体封面与万字精讲全部实装",
        "2. 店铺扩建升级为四阶完整围合大书房，布局稳固保留",
        "3. 打烊后改为纯手动「开门营业」，从容装修再开张",
        "4. 全新分页补货与馆藏印章总览，大幅减少界面边框",
        "5. 书架、展柜、阅读座随心摆放，退库自动还回库存",
    } },
}

Config.REDEEM_CODES = {
    SHUYE2026 = { coins = 120, desc = "启动金币 +120" },
    BOOKDAY   = { coins = 80,  books = { "9:4" }, desc = "金币+80 赠精装战争与和平" },
    JUICE666  = { coins = 100, rep = 5, desc = "金币+100 口碑+5" },
    VIPREAD   = { coins = 150, books = { "18:4" }, desc = "金币+150 赠精装双城记" },
}

-- ---------------------------------------------------------------- 工具
function Config.Find(list, id)
    for _, v in ipairs(list) do
        if v.id == id then return v end
    end
    return nil
end

return Config
