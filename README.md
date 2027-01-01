# Stamp Rider

A Garmin Connect IQ data field for Edge bike computers that turns Korea's cross-country bike
paths (국토종주 자전거길) into a stamp hunt. It points to the nearest booth (인증센터) you have
not stamped yet, shows the distance and an arrow relative to your direction of travel, and
stamps the booth when you ride within 100 m of it.

Unofficial fan app for fun and personal tracking. It does not replace the official passport
stamps or certification.

## Look

Chosen from the drafts in `art/designs.png` (`art/designs.py`): passport page (B), ink-stamp
alert (1), red booth icon (①).

The field has two pages and switches between them by itself (data fields get no touch or
button input):

- **Summary:** "지금까지 받은 도장" / "Stamps so far" with the count, routes finished, and
  every route with a badge (red check when finished, red arc for the share collected). A
  finished route shows the day of its last stamp (M.DD) instead of its count; routes marked
  "finished before" keep the count, as they have no date.
  Shown until the ride timer runs with a GPS fix, then for a 10 s countdown shown top right
  (`SUMMARY_START_MS`); "GPS 찾는 중" / "Finding GPS" there while there is no fix. It comes
  back for 12 s after each stamp (`SUMMARY_STAMP_MS`), and when a new ride starts.
- **Navigation:** navy header with a big gold arrow, the next booth and its distance; below
  it a row of the current route's stamps around the target. Stamped booths are worn red ink
  stamps with the date; the booth you are heading to has a gold dot. Once up, it stays for the
  rest of the ride: when GPS drops out it keeps the booth name and shows "GPS 찾는 중".

Full screen shows the header and the list or row; half screen the header and a strip (route
badges or stamps); smaller fields the header only.
- **Stamp alert (CIQ 3.2+):** a big ink stamp on cream paper, "도장 쾅!" / "Stamped!", the
  full booth name and the route progress. The last booth of a route shows a gold medal on a
  ribbon instead, with the route name, the date, "○○ 완주!" and routes / stamps so far.
- **Approach alerts:** during a ride, one short buzz and tone when the next booth comes within
  1 km and two within 200 m (`WARN_FAR_M`, `WARN_NEAR_M`), once per booth. A new target that is
  already that close gives none, so a ride starting next to a booth stays quiet.

Booth names are Korean when the device language is Korean (only then does the device have
Hangul fonts), English otherwise. Short stamp labels are in `tools/make_centers.py`.

Icons: `python3 art/make_icons.py` draws the launcher icon at each device's size
(`resources-icon-*`, monkey.jungle block) and the store icons in `store/`.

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

For simulator tests, the `SHOT_*` constants at the top of `source/StampRiderView.mc` fake a
position and heading, pre-stamp booths, force Korean names, draw the alert, or lay out as a
smaller field, hold one page (`SHOT_MODE`), run the ride timer (`SHOT_TIMER`), or lose the fix
after a while (`SHOT_GPS_OFF`); `SHOT_DAY0` dates the pre-stamped booths a week apart from
that day; `SHOT_DLAT` moves the fake position north each second (approach alerts). They must be left at their defaults in a
release.

## Settings

- Route to follow: nearest booth of any route, or one route.
- Stamp radius: 30–500 m (default 100).
- Buzz 1 km and 200 m before a booth: on or off (default on).
- Finished before: one switch per route; its booths count as stamped (shown without a date).
- Erase all stamps: acts once each time it is switched on.
- Backup code (read-only): the app writes the stamps collected by riding as a code
  (`BackupCode` in `source/StampTracker.mc`: "SR1" lists stamped booths, "SR2" every booth,
  whichever is shorter; 311 characters at most, with a checksum). "Finished before" marks are
  left out, as they follow their switches.
- Restore stamps: paste a backup code; its stamps are added (the device's own dates win) and
  the setting then shows the result ("Restored +n" or "Invalid code"). A code or result seen
  before is not applied again, as the phone may send an old value back.

## Activity data

Two session fields go into the FIT file and the Garmin Connect summary: the stamps of this
ride and the collection total.

## Try it on an Edge 840 (sideload)

Download `stamprider-edge840.prg` from the GitHub release, connect the Edge by USB and copy the
file to `GARMIN/APPS/`. After unplugging, add the Stamp Rider data field to a data screen.
Settings and the Garmin Connect summary need the store version.

## Store

`store/` has the icons, six 800×1000 screenshots and the listing text (`store/LISTING.md`,
English and Korean).

## License

MIT. Booth data: 행정안전부 (public data, no use restrictions).
