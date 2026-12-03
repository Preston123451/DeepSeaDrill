#!/bin/sh
# Publish the web version to GitHub Pages:  https://preston123451.github.io/DeepSeaDrill/
# Exports the Web preset, then force-pushes build/web as the only commit on the gh-pages branch
# (so old builds don't pile up in the repo).  Run from anywhere:  sh tools/deploy_pages.sh
set -e
cd "$(dirname "$0")/.."
ROOT=$(pwd)
mkdir -p build/web
godot --headless --path . --export-release "Web" build/web/index.html
python3 tools/patch_sw.py build/web/index.service.worker.js   # new versions take over right away
python3 tools/make_single_html.py build/web build/DeepSeaDrill.html

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp -r build/web/. "$TMP/"
cp build/DeepSeaDrill.html "$TMP/DeepSeaDrill.html"   # one-file download for Chromebooks
touch "$TMP/.nojekyll"
cd "$TMP"
git init -q -b gh-pages
git config user.name "$(git -C "$ROOT" config user.name)"
git config user.email "$(git -C "$ROOT" config user.email)"
git add -A
git commit -q -m "Web build $(git -C "$ROOT" describe --tags --always)"
git push -q -f "$(git -C "$ROOT" remote get-url origin)" gh-pages
# Turn Pages on (first time only; harmless if it's already on)
gh api -X POST repos/Preston123451/DeepSeaDrill/pages -f "source[branch]=gh-pages" -f "source[path]=/" >/dev/null 2>&1 || true
echo "Published! In a minute or two it's at https://preston123451.github.io/DeepSeaDrill/"
