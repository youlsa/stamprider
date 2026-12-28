#!/usr/bin/env bash
# Stamp Rider Connect IQ build script
#
# Usage:
#   ./build.sh                 # build for the default device (edge840) -> bin/stamprider.prg
#   ./build.sh <device>        # build for the given device, e.g. ./build.sh edge540
#   ./build.sh products        # set manifest products = every downloaded Edge bike computer with
#                              #   Connect IQ 3.1+ and at least 128 KB for data fields
#   ./build.sh all             # build every product in manifest.xml -> bin/<device>/stamprider.prg
#   CIQ_KEY=<store key> ./build.sh export
#                              # build the store package -> bin/stamprider.iq
#   ./build.sh run [device]    # build, then run in the simulator
#
# Environment overrides:
#   CIQ_SDK  path to Connect IQ SDK (default: from ~/.Garmin/ConnectIQ/current-sdk.cfg)
#   CIQ_KEY  developer key (default: ~/.Garmin/ConnectIQ/developer_key.der). export needs it set
#            explicitly: every store version must be signed with the same key.
set -euo pipefail

cd "$(dirname "$0")"

CIQ_HOME="$HOME/.Garmin/ConnectIQ"
CIQ_SDK="${CIQ_SDK:-$(cat "$CIQ_HOME/current-sdk.cfg" 2>/dev/null | tr -d '\n')}"
KEY_GIVEN="${CIQ_KEY:-}"
CIQ_KEY="${CIQ_KEY:-$CIQ_HOME/developer_key.der}"
MONKEYC="$CIQ_SDK/bin/monkeyc"
APP=stamprider

[ -x "$MONKEYC" ] || { echo "monkeyc not found (CIQ_SDK=$CIQ_SDK)"; exit 1; }
[ -f "$CIQ_KEY" ] || { echo "developer key not found: $CIQ_KEY"; exit 1; }

products() { grep -o '<iq:product id="[^"]*"' manifest.xml | sed 's/.*id="//;s/"//'; }

build_one() {
    local dev="$1" out="$2"
    mkdir -p "$(dirname "$out")"
    "$MONKEYC" -f monkey.jungle -d "$dev" -o "$out" -y "$CIQ_KEY" -w
}

cmd="${1:-edge840}"
case "$cmd" in
    products)
        # Rewrite <iq:products> in manifest.xml with every downloaded Edge whose compiler.json
        # lists data fields with 128 KB or more and that runs Connect IQ 3.1+.
        python3 -I - "$CIQ_HOME/Devices" manifest.xml <<'PY'
import json, os, re, sys
devdir, manifest = sys.argv[1], sys.argv[2]
ids, skipped = [], []
for d in sorted(os.listdir(devdir)):
    f = os.path.join(devdir, d, "compiler.json")
    if not d.startswith("edge") or not os.path.isfile(f):
        continue
    c = json.load(open(f))
    df = [a for a in c.get("appTypes", []) if a.get("type") == "datafield"]
    vers = [[int(x) for x in p.get("connectIQVersion", "0").split(".")] for p in c.get("partNumbers", [])]
    ok = df and df[0].get("memoryLimit", 0) >= 131072 and vers and max(vers) >= [3, 1]
    (ids if ok else skipped).append(c.get("deviceId", d))
s = open(manifest).read()
block = "<iq:products>\n" + "".join(f'            <iq:product id="{i}"/>\n' for i in ids) + "        </iq:products>"
s = re.sub(r"<iq:products>.*?</iq:products>", block, s, flags=re.S)
open(manifest, "w").write(s)
print(f"{len(ids)} Edge devices written to {manifest}; left out: {' '.join(skipped)}")
PY
        ;;
    all)
        fail=()
        for dev in $(products); do
            echo "=== $dev ==="
            build_one "$dev" "bin/$dev/$APP.prg" || fail+=("$dev")
        done
        if [ ${#fail[@]} -gt 0 ]; then echo "FAILED: ${fail[*]}"; exit 1; fi
        echo "All products built."
        ;;
    export)
        [ -n "$KEY_GIVEN" ] || { echo "export: set CIQ_KEY to the store signing key"; exit 1; }
        mkdir -p bin
        "$MONKEYC" -f monkey.jungle -e -r -o "bin/$APP.iq" -y "$CIQ_KEY" -w
        ;;
    run)
        dev="${2:-edge840}"
        build_one "$dev" "bin/$APP.prg"
        pgrep -f "$CIQ_SDK/bin/simulator" >/dev/null || { "$CIQ_SDK/bin/connectiq" & sleep 5; }
        "$CIQ_SDK/bin/monkeydo" "bin/$APP.prg" "$dev"
        ;;
    *)
        build_one "$cmd" "bin/$APP.prg"
        ;;
esac
