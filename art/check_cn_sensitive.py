"""Verify that scripts/ contains zero references to China or Chinese place names."""
import os
import re
import sys

TERMS = [
    "中国", "中华", "华夏", "神州", "九州", "赤县", "我国",
]

PLACES = [
    "北京", "燕京", "北平", "大都", "上海", "天津", "重庆", "南京", "金陵", "建康", "建业", "应天",
    "西安", "长安", "咸阳", "洛阳", "东都", "开封", "汴京", "汴梁", "杭州", "临安", "钱塘", "苏州", "姑苏", "吴中",
    "成都", "益州", "锦官城", "武汉", "江夏", "武昌", "汉口", "广州", "番禺", "深圳", "厦门", "福州", "泉州",
    "扬州", "广陵", "淮安", "徐州", "彭城", "济南", "历城", "青岛", "曲阜", "泰安", "临淄", "邯郸", "保定", "太原", "大同",
    "郑州", "许昌", "南阳", "商丘", "安阳", "殷墟", "长沙", "潭州", "岳阳", "衡阳", "湘潭", "荆州", "襄阳", "江陵", "宜昌", "黄州", "黄冈",
    "南昌", "洪州", "九江", "浔阳", "庐陵", "吉安", "景德镇", "合肥", "庐州", "芜湖", "宣城", "徽州", "歙县", "绍兴", "会稽", "越州", "宁波", "明州", "温州", "台州", "金华", "嘉兴", "湖州", "常州", "无锡", "镇江", "润州", "京口",
    "眉山", "眉州", "绵阳", "乐山", "嘉州", "宜宾", "阆中", "夔州", "奉节", "白帝城", "汉中", "天水", "兰州", "武威", "凉州", "敦煌", "酒泉", "张掖", "嘉峪关", "玉门关", "阳关", "吐鲁番", "喀什", "伊犁", "乌鲁木齐", "拉萨",
    "桂林", "柳州", "南宁", "惠州", "潮州", "儋州", "海南", "琼州", "昆明", "大理", "贵阳", "沈阳", "盛京", "哈尔滨", "长春", "呼和浩特", "银川", "西宁",
    "台湾", "台北", "香港", "澳门", "钓鱼岛", "南海", "东海", "黄海", "渤海",
    "河北", "山西", "辽宁", "吉林", "黑龙江", "江苏", "浙江", "安徽", "福建", "江西", "山东", "河南", "湖北", "湖南", "广东", "四川", "贵州", "云南", "陕西", "甘肃", "青海", "内蒙古", "广西", "西藏", "宁夏", "新疆",
    "江南", "江东", "江左", "江右", "江北", "江淮", "岭南", "关中", "关东", "关外", "塞北", "塞外", "漠北", "河西", "河朔", "河东", "河套", "巴蜀", "蜀中", "川蜀", "荆楚", "齐鲁", "燕赵", "三晋", "三秦", "吴越", "闽越", "百越", "西域", "辽东", "中原", "华北", "华东", "华南",
    "黄河", "长江", "淮河", "珠江", "湘江", "赣江", "汉水", "汉江", "渭水", "渭河", "洛水", "汾河", "岷江", "嘉陵江", "钱塘江", "富春江", "大运河", "京杭",
    "太湖", "洞庭湖", "鄱阳湖", "西湖", "巢湖", "洪泽湖", "青海湖", "滇池", "洱海",
    "泰山", "华山", "衡山", "恒山", "嵩山", "庐山", "黄山", "峨眉山", "青城山", "武当山", "终南山", "昆仑山", "天山", "祁连山", "阴山", "燕山", "太行山", "大别山", "武夷山", "雁荡山", "天台山",
    "赤壁", "三峡", "巫峡", "瞿塘峡", "剑阁", "函谷关", "潼关", "山海关", "居庸关", "雁门关", "虎牢关",
]

# Legitimate non-Chinese-place compounds to ignore during place-name scan
PROTECT_COMPOUNDS = [
    "大理石", "大都市", "大都会", "罗西南特", "南海泡沫", "南海岸", "南海上区",
    "南海水域", "地中海南岸", "西汉中", "东汉中", "大汉中兴", "魏晋中",
]

PAT_TERM = re.compile("|".join(sorted(set(TERMS), key=len, reverse=True)))
PAT_PLACE = re.compile("|".join(sorted(set(PLACES), key=len, reverse=True)))


def scan_text(txt):
    t_hits = PAT_TERM.findall(txt)
    masked = txt
    for p in PROTECT_COMPOUNDS:
        masked = masked.replace(p, "X" * len(p))
    p_hits = PAT_PLACE.findall(masked)
    return t_hits, p_hits


def main():
    root = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts")
    total_terms = 0
    total_places = 0
    bad_files = []
    for dp, _, fs in os.walk(root):
        for f in sorted(fs):
            if not f.endswith(".lua"):
                continue
            p = os.path.join(dp, f)
            txt = open(p, encoding="utf-8").read()
            t_hits, p_hits = scan_text(txt)
            if t_hits or p_hits:
                total_terms += len(t_hits)
                total_places += len(p_hits)
                rel = os.path.relpath(p, root)
                bad_files.append((rel, t_hits, p_hits))
    for rel, t_hits, p_hits in bad_files[:40]:
        print(f"FAIL {rel}: terms={t_hits[:8]} places={p_hits[:8]}")
    print(f"Summary: files_with_hits={len(bad_files)} term_hits={total_terms} place_hits={total_places}")
    return 1 if bad_files else 0


if __name__ == "__main__":
    sys.exit(main())
