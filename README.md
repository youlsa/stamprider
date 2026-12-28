# Stamp Rider

A Garmin Connect IQ data field for Edge bike computers that turns Korea's cross-country bike
paths (국토종주 자전거길) into a stamp hunt. It points to the nearest booth (인증센터) you have
not stamped yet, shows the distance and an arrow relative to your direction of travel, and
stamps the booth when you ride within 100 m of it.

Unofficial fan app for fun and personal tracking. It does not replace the official passport
stamps or certification.

## Status

Early development (0.1.0): booth table, tracking and stamping work; the look is being chosen
from the drafts in `art/designs.png` (made by `art/designs.py`).

## Booth data

85 booths on 13 routes, from 행정안전부_자전거길 DB (data.go.kr dataset 3038533,
"이용허락범위 제한 없음"). The raw CSVs are in `data/raw/`; `tools/make_centers.py` cleans them
and writes `data/centers.json` and `source/Centers.mc`:

```
python3 tools/make_centers.py
```

Cleaning: junction markers that are not booths (팔당대교, 목행교) are dropped, booths listed
twice are merged and belong to both routes, and booths are ordered along each route from its
start.

## Build

Connect IQ SDK 9.x. Targets: every Edge with Connect IQ 3.1+ and 128 KB for data fields
(19 models; `./build.sh products` rewrites the list).

```
./build.sh                    # Edge 840 -> bin/stamprider.prg
./build.sh edge540            # another device
./build.sh all                # every product
./build.sh run edge840        # build and start in the simulator
CIQ_KEY=<store key> ./build.sh export   # store package -> bin/stamprider.iq
```

For simulator tests, set `SHOT_LAT`, `SHOT_LON` (1/100000 degree) and `SHOT_HEADING` in
`source/StampRiderView.mc` to pretend to be somewhere. They must be 0 in a release.

## Settings

- Route to follow: nearest booth of any route, or one route.
- Stamp radius: 30–500 m (default 100).

## License

MIT. Booth data: 행정안전부 (public data, no use restrictions).
