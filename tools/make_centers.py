#!/usr/bin/env python3
"""Build Stamp Rider's booth table from the public bike-path data.

Source: 행정안전부_자전거길 DB (data.go.kr dataset 3038533, "이용허락범위 제한 없음"),
file "국토종주 자전거길 좌표정보.zip", stored here as data/raw/*.csv (converted to UTF-8).

  data/raw/facilities_utf8.csv  구분,이름,경도,위도   (rows with 구분 == 인증센터 are booths)
  data/raw/routes_utf8.csv      순서,노선번호,위도,경도 (polyline points of each route)

Writes:
  data/centers.json      the cleaned table (for people and other tools)
  source/Centers.mc      the same table as Monkey C arrays

Cleaning rules:
  * Rows that are not booths in the stamp book (팔당대교, 목행교: route junction markers) are dropped.
  * Rows repeated at the same position are merged into one booth; the repeat means the booth
    belongs to two routes (e.g. 충주탄금대: 남한강 and 새재).
  * Each booth is put on the nearest route line; ROUTE_OVERRIDE fixes the few that sit where two
    routes meet.
  * Booths are ordered along their route by walking from the route's first booth (ROUTE_START)
    to the nearest booth not yet visited. (The polyline points are not in riding order.)

Run: python3 tools/make_centers.py
"""
import csv
import json
import math
import os
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "data", "raw")

# Route number in the source data -> (key, Korean name, English name)
ROUTES = {
    1: ("ara", "아라", "Ara"),
    2: ("hangang", "한강", "Hangang"),
    3: ("namhan", "남한강", "Namhangang"),
    4: ("saejae", "새재", "Saejae"),
    5: ("nakdong", "낙동강", "Nakdonggang"),
    6: ("geum", "금강", "Geumgang"),
    7: ("yeongsan", "영산강", "Yeongsangang"),
    8: ("bukhan", "북한강", "Bukhangang"),
    9: ("seomjin", "섬진강", "Seomjingang"),
    10: ("ocheon", "오천", "Ocheon"),
    11: ("eastgw", "동해안(강원)", "East Coast Gangwon"),
    12: ("eastgb", "동해안(경북)", "East Coast Gyeongbuk"),
    13: ("jeju", "제주", "Jeju"),
}

# Short route names for the summary page (Korean at most 4 characters)
ROUTE_SHORT = {
    "eastgw": ("동해강원", "E.Gangwon"), "eastgb": ("동해경북", "E.Gyeongbuk"),
    "namhan": ("남한강", "Namhan"), "nakdong": ("낙동강", "Nakdong"), "geum": ("금강", "Geum"),
    "yeongsan": ("영산강", "Yeongsan"), "bukhan": ("북한강", "Bukhan"), "seomjin": ("섬진강", "Seomjin"),
}

DROP = {"팔당대교", "목행교"}

# First booth of each route in the stamp book's riding direction.
ROUTE_START = {
    "ara": "아라서해갑문", "hangang": "아라한강갑문", "namhan": "능내역", "saejae": "충주탄금대",
    "nakdong": "안동댐", "geum": "대청댐", "yeongsan": "담양댐", "bukhan": "밝은광장",
    "seomjin": "섬진강댐", "ocheon": "행촌교차로", "eastgw": "통일전망대", "eastgb": "울진은어다리",
    "jeju": "용두암",
}

# Booths that sit where two route lines meet: give the route(s) of the stamp book.
ROUTE_OVERRIDE = {
    "합강공원": [10],  # 오천자전거길 ends here (행촌교차로~합강공원)
}

# Short display names (Korean, English), keyed by the source name with the suffix removed.
NAMES = {
    "영산하구둑": "Yeongsan Estuary Bank",
    "느러지전망관람대": "Neureoji Observatory",
    "죽산보": "Juksan Weir",
    "승촌보": "Seungchon Weir",
    "낙동강하구둑": "Nakdong Estuary Bank",
    "담양대나무숲": "Damyang Bamboo Forest",
    "메타세쿼이아길": "Metasequoia Road",
    "양산물문화관": "Yangsan Water Center",
    "담양댐": "Damyang Dam",
    "창녕함안보": "Changnyeong-Haman Weir",
    "합천창녕보": "Hapcheon-Changnyeong Weir",
    "달성보": "Dalseong Weir",
    "강정고령보": "Gangjeong-Goryeong Weir",
    "금강하구둑": "Geum Estuary Bank",
    "칠곡보": "Chilgok Weir",
    "익산성당포구": "Iksan Seongdang Port",
    "구미보": "Gumi Weir",
    "상주상풍교": "Sangpung Bridge",
    "안동댐": "Andong Dam",
    "문경불정역": "Buljeong Station",
    "이화령휴게소": "Ihwaryeong Pass",
    "수안보온천": "Suanbo Hot Springs",
    "충주탄금대": "Tangeumdae",
    "충주댐": "Chungju Dam",
    "강천보": "Gangcheon Weir",
    "여주보": "Yeoju Weir",
    "이포보": "Ipo Weir",
    "양평군립미술관": "Yangpyeong Art Museum",
    "능내역": "Neungnae Station",
    "뚝섬전망콤플렉스": "Ttukseom",
    "여의도서울마리나": "Yeouido",
    "광나루자전거공원": "Gwangnaru",
    "아라서해갑문": "Ara West Sea Lock",
    "아라한강갑문": "Ara Hangang Lock",
    "통일전망대": "Unification Observatory",
    "북천철교": "Bukcheon Rail Bridge",
    "봉포해변": "Bongpo Beach",
    "영금정": "Yeonggeumjeong",
    "동호해변": "Dongho Beach",
    "지경공원": "Jigyeong Park",
    "경포해변": "Gyeongpo Beach",
    "정동진": "Jeongdongjin",
    "망상해변": "Mangsang Beach",
    "추암촛대바위": "Chuam Candlestick Rock",
    "한재공원": "Hanjae Park",
    "임원": "Imwon",
    "백제보": "Baekje Weir",
    "낙단보": "Nakdan Weir",
    "상주보": "Sangju Weir",
    "공주보": "Gongju Weir",
    "대청댐": "Daecheong Dam",
    "비내섬": "Binaeseom",
    "밝은광장": "Balgeun Square",
    "샛터삼거리": "Saetteo Junction",
    "경강교": "Gyeonggang Bridge",
    "신매대교": "Sinmae Bridge",
    "섬진강댐": "Seomjin Dam",
    "장군목": "Janggunmok",
    "향가유원지": "Hyangga Resort",
    "횡탄정": "Hoengtanjeong",
    "사성암": "Saseongam",
    "남도대교": "Namdo Bridge",
    "배알도수변공원": "Baealdo Park",
    "매화마을": "Maehwa Village",
    "합강공원": "Hapgang Park",
    "세종보": "Sejong Weir",
    "용두암": "Yongduam",
    "다락쉼터": "Darak Rest Area",
    "해거름마을공원": "Haegeoreum Park",
    "송악산": "Songaksan",
    "법환바당": "Beophwan Badang",
    "쇠소깍": "Soesokkak",
    "표선해변": "Pyoseon Beach",
    "성산일출봉": "Seongsan Ilchulbong",
    "김녕성세기해변": "Gimnyeong Beach",
    "함덕서우봉해변": "Hamdeok Beach",
    "울진은어다리": "Uljin Eoneo Bridge",
    "망양휴계소": "Mangyang Rest Area",
    "월송정": "Wolsongjeong",
    "고래불해변": "Goraebul Beach",
    "해맞이공원": "Haemaji Park",
    "행촌교차로": "Haengchon Junction",
    "백로공원": "Baengno Park",
    "괴강교": "Goegang Bridge",
    "무심천교": "Musimcheon Bridge",
}


# Stamp labels: short enough for a small circle. Korean names of 4 characters or less are
# used as they are; English labels default to the first word of the English name.
LABEL_KO = {
    "아라서해갑문": "서해갑문", "아라한강갑문": "한강갑문", "여의도서울마리나": "여의도",
    "뚝섬전망콤플렉스": "뚝섬", "광나루자전거공원": "광나루", "양평군립미술관": "양평",
    "상주상풍교": "상풍교", "강정고령보": "강정고령", "합천창녕보": "합천창녕", "창녕함안보": "창녕함안",
    "양산물문화관": "양산", "낙동강하구둑": "낙동하구", "금강하구둑": "금강하구", "영산하구둑": "영산하구",
    "담양대나무숲": "대나무숲", "메타세쿼이아길": "메타길", "느러지전망관람대": "느러지",
    "익산성당포구": "성당포구", "문경불정역": "불정역", "이화령휴게소": "이화령", "수안보온천": "수안보",
    "충주탄금대": "탄금대", "배알도수변공원": "배알도", "해거름마을공원": "해거름", "김녕성세기해변": "김녕",
    "함덕서우봉해변": "함덕", "성산일출봉": "성산", "울진은어다리": "은어다리", "망양휴계소": "망양",
    "고래불해변": "고래불", "해맞이공원": "해맞이", "행촌교차로": "행촌", "무심천교": "무심천",
    "추암촛대바위": "추암", "통일전망대": "통일전망", "봉포해변": "봉포", "동호해변": "동호",
    "경포해변": "경포", "망상해변": "망상", "표선해변": "표선", "향가유원지": "향가", "샛터삼거리": "샛터",
    "섬진강댐": "섬진댐", "지경공원": "지경", "한재공원": "한재", "백로공원": "백로", "합강공원": "합강",
    "다락쉼터": "다락", "법환바당": "법환",
}
LABEL_EN = {
    "아라서해갑문": "West Sea", "아라한강갑문": "Ara Lock", "창녕함안보": "Haman", "합천창녕보": "Hapcheon",
    "익산성당포구": "Seongdang", "울진은어다리": "Eoneo", "통일전망대": "Unification",
    "섬진강댐": "Seomjin", "추암촛대바위": "Chuam", "담양대나무숲": "Bamboo", "강정고령보": "Gangjeong",
}


def label_ko(ko):
    return LABEL_KO.get(ko, ko)


def label_en(ko, en):
    return LABEL_EN.get(ko, en.split(" ")[0])


def short_name(name):
    n = name.replace(" ", "")
    for suffix in ("인증센터", "인증센타"):
        n = n.replace(suffix, "")
    if n.startswith("통일전망대"):
        n = "통일전망대"
    return n


def km(a, b):
    x = (b[1] - a[1]) * math.cos(math.radians(a[0])) * 111.32
    y = (b[0] - a[0]) * 110.57
    return math.hypot(x, y)


def main():
    lines = defaultdict(list)
    with open(os.path.join(RAW, "routes_utf8.csv"), encoding="utf-8") as f:
        for row in csv.reader(f):
            try:
                lines[int(row[1])].append((float(row[2]), float(row[3])))
            except ValueError:
                pass  # header, and two broken rows in the source

    booths = {}  # position -> booth
    with open(os.path.join(RAW, "facilities_utf8.csv"), encoding="utf-8") as f:
        for kind, name, lon, lat in csv.reader(f):
            if kind != "인증센터":
                continue
            ko = short_name(name)
            if ko in DROP:
                continue
            pos = (round(float(lat), 6), round(float(lon), 6))
            b = booths.setdefault(pos, {"ko": ko, "en": NAMES[ko], "lat": pos[0], "lon": pos[1], "count": 0})
            b["count"] += 1

    out = []
    for b in booths.values():
        p = (b["lat"], b["lon"])
        dist = sorted(
            (min((km(p, q), i) for i, q in enumerate(lines[r])), r) for r in ROUTES
        )
        if b["ko"] in ROUTE_OVERRIDE:
            routes = ROUTE_OVERRIDE[b["ko"]]
        else:
            # a booth listed twice belongs to the two nearest routes, if both pass by it
            # (통일전망대 is listed twice as 민통선 inside/outside, on one route)
            routes = [r for (d, r) in dist[: b["count"]] if d[0] < 1.5] or [dist[0][1]]
        best = {r: d for (d, r) in dist}
        for r in routes:
            if best[r][0] > 3.0:
                raise SystemExit(f"{b['ko']}: {best[r][0]:.1f} km from route {r}")
        out.append({
            "ko": b["ko"],
            "en": b["en"],
            "lat": b["lat"],
            "lon": b["lon"],
            "routes": [ROUTES[r][0] for r in routes],
            "order": {ROUTES[r][0]: best[r][1] for r in routes},
            "off_route_km": round(min(best[r][0] for r in routes), 2),
        })

    # order: by route, then position along the route
    rkeys = [v[0] for v in ROUTES.values()]
    out.sort(key=lambda b: (rkeys.index(b["routes"][0]), b["order"][b["routes"][0]]))
    for i, b in enumerate(out):
        b["id"] = i

    def walk(k):
        left = [b for b in out if k in b["routes"]]
        cur = next(b for b in left if b["ko"] == ROUTE_START[k])
        seq = []
        while True:
            seq.append(cur["id"])
            left.remove(cur)
            if not left:
                return seq
            cur = min(left, key=lambda b: km((cur["lat"], cur["lon"]), (b["lat"], b["lon"])))

    per_route = {k: walk(k) for k in rkeys}

    with open(os.path.join(ROOT, "data", "centers.json"), "w", encoding="utf-8") as f:
        json.dump({
            "source": "행정안전부_자전거길 DB, data.go.kr 3038533 (이용허락범위 제한 없음)",
            "routes": [{"key": k, "ko": ko, "en": en, "booths": per_route[k]} for (k, ko, en) in ROUTES.values()],
            "booths": [{k: b[k] for k in ("id", "ko", "en", "lat", "lon", "routes", "off_route_km")} for b in out],
        }, f, ensure_ascii=False, indent=1)

    def mc_str(s):
        return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

    src = [
        "// Generated by tools/make_centers.py from 행정안전부_자전거길 DB (data.go.kr 3038533). Do not edit.",
        "import Toybox.Lang;",
        "",
        "module Centers {",
        f"    const COUNT = {len(out)};",
        "    // latitude and longitude in 1/100000 degree (about 1 m)",
        "    const LAT = [" + ", ".join(str(round(b["lat"] * 1e5)) for b in out) + "] as Array<Number>;",
        "    const LON = [" + ", ".join(str(round(b["lon"] * 1e5)) for b in out) + "] as Array<Number>;",
        "    const NAME_KO = [" + ", ".join(mc_str(b["ko"]) for b in out) + "] as Array<String>;",
        "    const NAME_EN = [" + ", ".join(mc_str(b["en"]) for b in out) + "] as Array<String>;",
        "    // short names for the stamp circles",
        "    const LABEL_KO = [" + ", ".join(mc_str(label_ko(b["ko"])) for b in out) + "] as Array<String>;",
        "    const LABEL_EN = [" + ", ".join(mc_str(label_en(b["ko"], b["en"])) for b in out) + "] as Array<String>;",
        "    const ROUTE_KO = [" + ", ".join(mc_str(v[1]) for v in ROUTES.values()) + "] as Array<String>;",
        "    const ROUTE_EN = [" + ", ".join(mc_str(v[2]) for v in ROUTES.values()) + "] as Array<String>;",
        "    const ROUTE_SHORT_KO = [" + ", ".join(mc_str(ROUTE_SHORT.get(v[0], v[1:])[0]) for v in ROUTES.values()) + "] as Array<String>;",
        "    const ROUTE_SHORT_EN = [" + ", ".join(mc_str(ROUTE_SHORT.get(v[0], v[1:])[1]) for v in ROUTES.values()) + "] as Array<String>;",
        "    // booth ids of each route, in riding order",
        "    const ROUTE_BOOTHS = [",
    ]
    for k in rkeys:
        src.append("        [" + ", ".join(map(str, per_route[k])) + "] as Array<Number>,")
    src += ["    ] as Array<Array<Number> >;", "}", ""]
    with open(os.path.join(ROOT, "source", "Centers.mc"), "w", encoding="utf-8") as f:
        f.write("\n".join(src))

    for b in out:
        if len(label_ko(b["ko"])) > 4:
            raise SystemExit(f"Korean label too long: {b['ko']}")
    for k in rkeys:
        for lab in (lambda b: label_ko(b["ko"]), lambda b: label_en(b["ko"], b["en"])):
            labs = [lab(out[i]) for i in per_route[k]]
            if len(set(labs)) != len(labs):
                raise SystemExit(f"duplicate labels on {k}: {labs}")
    print(f"{len(out)} booths on {len(ROUTES)} routes")
    for (k, ko, en) in ROUTES.values():
        print(f"  {ko:8} {len(per_route[k]):2}  " + " > ".join(out[i]["ko"] for i in per_route[k]))
    far = [b for b in out if b["off_route_km"] > 0.3]
    for b in far:
        print(f"  note: {b['ko']} is {b['off_route_km']} km from its route line")


if __name__ == "__main__":
    main()
