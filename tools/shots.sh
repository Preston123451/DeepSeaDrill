#!/bin/sh
# Screenshot tour of the web build in headless Chrome (no window opens).  sh tools/shots.sh [out_dir] [ids...]
set -e
cd "$(dirname "$0")/.."
OUT=${1:-build/shots}; shift || true
IDS=${*:-"0 1 2 3 4 5 6 7 8 9 10 11 12 13"}
mkdir -p "$OUT" build/web
godot --headless --path . --export-release "Web" build/web/index.html >/dev/null 2>&1
python3 -m http.server --directory build/web 8061 >/dev/null 2>&1 &
SRV=$!
trap 'kill $SRV' EXIT
sleep 1
for i in $IDS; do
  google-chrome-stable --headless=new --disable-gpu-sandbox --use-angle=swiftshader --enable-unsafe-swiftshader \
    --window-size=1280,720 --hide-scrollbars --virtual-time-budget=150000 --user-data-dir="$(mktemp -d)" \
    --screenshot="$OUT/tour_$i.png" "http://localhost:8061/index.html?tour=$i" >/dev/null 2>&1 || true
  echo "shot $i"
done
