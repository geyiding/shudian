-- ============================================================================
-- Config.lua  配置表（数值 / 文案 / 掉率 / 升级），逻辑代码里不写魔法数字
-- 所有数值均为 Demo 初版，可直接在此调平衡
-- ============================================================================

local Config = {}

Config.SAVE_VERSION = 2

-- ---------------------------------------------------------------- 开局 / 节奏
Config.START_COINS = 120
Config.START_REP = 20            -- 口碑 0~100
Config.DAY_LENGTH = 150          -- 每个营业日真实秒数（2.5 分钟一局）
Config.OPEN_HOUR = 9
Config.CLOSE_HOUR = 21
Config.CLOSE_GRACE = 25          -- 打烊后最多再等多少秒让店内顾客离开
Config.DT_MAX = 0.05             -- 单帧 dt 上限，防切后台回来瞬移

Config.AUTOSAVE_LOCAL = 30       -- 本地自动保存周期（秒）
Config.AUTOSAVE_CLOUD = 120      -- 云端自动保存周期（秒）
Config.CLOUD_TIMEOUT = 10        -- 云请求看门狗（秒）

-- ---------------------------------------------------------------- 品质
-- mult: 售价倍率；rep: 售出时口碑变化
Config.QUALITIES = {
    { id = 1, name = "盗版", full = "盗版书",     mult = 0.5,  rep = -1, color = { 150, 150, 150 } },
    { id = 2, name = "二手", full = "二手书",     mult = 0.75, rep = 0,  color = { 184, 140, 92 } },
    { id = 3, name = "平装", full = "平装本",     mult = 1.0,  rep = 0,  color = { 92, 164, 236 } },
    { id = 4, name = "精装", full = "精装本",     mult = 2.0,  rep = 0,  color = { 182, 110, 244 } },
    { id = 5, name = "签名", full = "限量签名版", mult = 6.0,  rep = 2,  color = { 255, 196, 48 } },
}
Config.Q_PIRATE, Config.Q_USED, Config.Q_PAPER, Config.Q_HARD, Config.Q_SIGNED = 1, 2, 3, 4, 5

-- ---------------------------------------------------------------- 类别
Config.GENRES = {
    { id = 1, name = "小说", color = { 214, 82, 70 } },
    { id = 2, name = "漫画", color = { 246, 156, 52 } },
    { id = 3, name = "科普", color = { 82, 176, 96 } },
    { id = 4, name = "历史", color = { 150, 98, 62 } },
    { id = 5, name = "诗歌", color = { 70, 170, 186 } },
}

-- ---------------------------------------------------------------- 书目（虚构书名，≤4 字）
Config.TITLES = {
    { id = 1,  name = "雨巷来信", genre = 1, base = 26 },
    { id = 2,  name = "猫的晚餐", genre = 1, base = 22 },
    { id = 3,  name = "长夜灯塔", genre = 1, base = 30 },
    { id = 4,  name = "红砖旧梦", genre = 1, base = 28 },
    { id = 5,  name = "勇者便当", genre = 2, base = 18 },
    { id = 6,  name = "喵星特工", genre = 2, base = 20 },
    { id = 7,  name = "机甲少女", genre = 2, base = 24 },
    { id = 8,  name = "热血球场", genre = 2, base = 18 },
    { id = 9,  name = "星海漫游", genre = 3, base = 32 },
    { id = 10, name = "微观森林", genre = 3, base = 28 },
    { id = 11, name = "恐龙日记", genre = 3, base = 24 },
    { id = 12, name = "云的秘密", genre = 3, base = 26 },
    { id = 13, name = "古城砖瓦", genre = 4, base = 34 },
    { id = 14, name = "丝路驼铃", genre = 4, base = 36 },
    { id = 15, name = "老街旧事", genre = 4, base = 26 },
    { id = 16, name = "江湖往事", genre = 4, base = 30 },
    { id = 17, name = "晚风集",   genre = 5, base = 20 },
    { id = 18, name = "月光邮差", genre = 5, base = 24 },
    { id = 19, name = "海边信笺", genre = 5, base = 22 },
    { id = 20, name = "落叶诗",   genre = 5, base = 18 },
}

Config.RENT_RATE = 0.25          -- 借阅费 = 售价 × 25%
Config.RENT_MIN = 2
Config.RENT_DAYS = 1             -- 借出 N 天后自动归还入库
Config.SEAT_FEE = 4              -- 座位阅读费
Config.READ_BUY_CHANCE = 0.3     -- 看完后顺手买下的概率
Config.COLLECTOR_BONUS = 0.2     -- 书虫买精装/签名额外加价

-- ---------------------------------------------------------------- 盲盒
-- rates: 依次为 盗版/二手/平装/精装/签名 的权重（合计 100）
Config.BOXES = {
    { id = 1, name = "旧书福袋", cost = 40,  count = 3, rates = { 40, 38, 18, 4, 0 },  color = { 176, 120, 72 } },
    { id = 2, name = "新书盲盒", cost = 85,  count = 3, rates = { 5, 15, 55, 20, 5 },  color = { 72, 138, 220 } },
    { id = 3, name = "典藏盲盒", cost = 180, count = 3, rates = { 0, 0, 25, 55, 20 },  color = { 150, 84, 214 },
      pity = 8 },                -- 连续 8 盒未出签名，第 8 盒必出 1 本签名
}

-- ---------------------------------------------------------------- 饮品（鲜榨果汁机）
-- color: 果汁颜色；fruit: 水果主色 / 高光，用于果汁机投料动画
Config.DRINKS = {
    { id = 1, name = "柠檬汁", price = 6,  brew = 1.6, color = { 250, 222, 70 },  fruit = { 246, 214, 52 }, fruitHi = { 255, 246, 150 }, unlock = 0 },
    { id = 2, name = "橙汁",   price = 9,  brew = 2.0, color = { 255, 150, 40 },  fruit = { 250, 140, 30 }, fruitHi = { 255, 200, 110 }, unlock = 0 },
    { id = 3, name = "西瓜汁", price = 12, brew = 2.4, color = { 240, 70, 80 },   fruit = { 70, 170, 70 },  fruitHi = { 240, 80, 90 },   unlock = 1 },
    { id = 4, name = "葡萄汁", price = 15, brew = 2.8, color = { 150, 70, 190 },  fruit = { 130, 60, 170 }, fruitHi = { 200, 140, 230 }, unlock = 2 },
}

-- ---------------------------------------------------------------- 升级
Config.UPGRADES = {
    { id = "shelf", name = "书架", costs = { 120, 200, 320, 480 }, desc = "解锁1个书架 +4格" },
    { id = "seat",  name = "座位", costs = { 100, 180 },           desc = "解锁1个阅读座位" },
    { id = "menu",  name = "果汁", costs = { 150, 300 },           desc = "新果汁：西瓜 → 葡萄" },
    { id = "speed", name = "手速", costs = { 80, 160, 280 },       desc = "收银/冲泡快20%" },
    { id = "sign",  name = "招牌", costs = { 150, 300, 500 },      desc = "客流 +15%" },
    { id = "clerk", name = "店员", costs = { 400 },                desc = "雇店员自动收银" },
}
Config.SPEED_FACTOR = 0.8        -- 每级手速：耗时 × 0.8
Config.SIGN_FACTOR = 0.15        -- 每级招牌：客流 +15%

-- ---------------------------------------------------------------- 店内行为
Config.PLAYER_SPEED = 3.4        -- 格/秒
Config.CUSTOMER_SPEED = 2.2
Config.CHECKOUT_TIME = 1.1       -- 玩家收银单人耗时
Config.CLERK_CHECKOUT_TIME = 2.0 -- 店员收银单人耗时
Config.BROWSE_TIME = { 1.2, 2.0 }
Config.READ_TIME = { 12, 18 }
Config.QUEUE_PATIENCE = 30
Config.DRINK_PATIENCE = 32
Config.CONFUSED_TIME = 1.6       -- 找不到书时站着发呆多久

Config.SPAWN_BASE = 9.0          -- 口碑 0 时的来客间隔（秒）
Config.SPAWN_REP_CUT = 0.55      -- 口碑 100 时间隔缩短 55%
Config.MAX_CUSTOMERS = 10

-- 口碑变化
Config.REP_SERVED = 1
Config.REP_ANGRY = -2
Config.REP_NO_BOOK = -1

-- ---------------------------------------------------------------- 顾客类型
Config.CUSTOMER_TYPES = {
    { id = "student",   name = "学生", weight = 45, budget = 45,
      intents = { buy = 25, borrow = 45, read = 30 }, genres = { [2] = 3, [1] = 2 }, minQ = 1 },
    { id = "worker",    name = "上班族", weight = 40, budget = 100,
      intents = { buy = 45, borrow = 15, read = 40 }, genres = { [3] = 2, [4] = 2, [1] = 1 }, minQ = 1 },
    { id = "collector", name = "书虫", weight = 10, budget = 400,
      intents = { buy = 75, borrow = 5, read = 20 }, genres = { [4] = 2, [5] = 2 }, minQ = 3, repWeight = 0.3 },
}

-- 顾客外观随机色板
Config.HAIR_COLORS = { { 58, 40, 32 }, { 30, 26, 24 }, { 150, 92, 46 }, { 222, 184, 96 }, { 120, 60, 40 }, { 90, 90, 100 } }
Config.SHIRT_COLORS = { { 220, 84, 84 }, { 84, 150, 220 }, { 240, 190, 70 }, { 120, 190, 110 }, { 170, 110, 200 }, { 236, 140, 170 }, { 90, 200, 200 } }
Config.PANTS_COLORS = { { 60, 70, 110 }, { 70, 60, 50 }, { 40, 40, 48 }, { 110, 96, 80 } }
Config.SKIN_COLORS = { { 252, 214, 176 }, { 236, 190, 150 }, { 200, 150, 110 } }

-- ---------------------------------------------------------------- 图鉴套装 / 委托 / 装修 / 公告 / 兑换码
-- 解锁某类别全部 4 本书（任意品质）激活永久套装加成
Config.GENRE_BONUSES = {
    [1] = { id = "sell",     val = 0.10, desc = "卖书售价 +10%" },
    [2] = { id = "rent",     val = 0.15, desc = "借书费 +15%" },
    [3] = { id = "drink",    val = 0.15, desc = "果汁售价 +15%" },
    [4] = { id = "spawn",    val = 0.10, desc = "客流 +10%" },
    [5] = { id = "patience", val = 0.15, desc = "顾客耐心 +15%" },
}

Config.COLLECT_MILESTONES = {
    { count = 25,  sell = 0.05, order = 0.05, desc = "收集25种 售/委+5%" },
    { count = 50,  sell = 0.10, order = 0.10, desc = "收集50种 售/委+10%" },
    { count = 75,  sell = 0.15, order = 0.15, desc = "收集75种 售/委+15%" },
    { count = 100, sell = 0.25, order = 0.25, desc = "全图鉴 售/委+25%" },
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

Config.DECOR_THEMES = {
    { id = "classic",   name = "暖灯旧屋", cost = 0,   desc = "经典胡桃木与琥珀灯光",   buffDesc = "经典氛围 无额外加成", buff = {},
      wall = { 58, 92, 80 }, wallHi = { 68, 106, 92 }, floorA = { 190, 138, 90 }, floorB = { 176, 126, 82 }, rug = { 156, 64, 60 },
      wash = nil, washA = 0, bulb = { 255, 214, 120 }, swatch = { 162, 108, 66 } },
    { id = "botanical", name = "绿意花房", cost = 260, desc = "清新草木与柔和漫射光",   buffDesc = "顾客耐心 +15%",       buff = { patience = 0.15 },
      wall = { 64, 124, 96 }, wallHi = { 82, 146, 114 }, floorA = { 198, 162, 116 }, floorB = { 184, 148, 104 }, rug = { 76, 136, 92 },
      wash = { 70, 175, 125 }, washA = 18, bulb = { 150, 240, 180 }, swatch = { 82, 176, 96 } },
    { id = "midnight",  name = "星空夜读", cost = 420, desc = "安静靛蓝幕布与星光角落", buffDesc = "座位与借书 +20%",     buff = { seat = 0.20, rent = 0.20 },
      wall = { 38, 48, 86 }, wallHi = { 54, 68, 116 }, floorA = { 134, 104, 84 }, floorB = { 122, 94, 76 }, rug = { 70, 80, 148 },
      wash = { 48, 72, 168 }, washA = 24, bulb = { 160, 210, 255 }, swatch = { 72, 138, 220 } },
    { id = "retro",     name = "复古唱片", cost = 680, desc = "焦糖暖调与怀旧唱片墙",   buffDesc = "卖书与果汁 +12%",     buff = { sell = 0.12, drink = 0.12 },
      wall = { 104, 56, 46 }, wallHi = { 126, 70, 56 }, floorA = { 168, 108, 68 }, floorB = { 154, 96, 60 }, rug = { 176, 96, 44 },
      wash = { 220, 140, 60 }, washA = 20, bulb = { 255, 196, 90 }, swatch = { 214, 130, 52 } },
}

Config.NOTICE_VERSION = 2
Config.NOTICES = {
    { ver = 2, title = "v0.2 暖灯书店扩建", lines = {
        "1. 20本绘本封面 + 五品质精致卡框上线",
        "2. 书库新增 图鉴收集加成 与 熟客委托",
        "3. 升级新增 4套装修主题 与 属性增益",
        "4. 实装 爵士BGM 与 全套店内操作音效",
        "5. 设置新增 公告 / 兑换码 / 日营收排行",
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
