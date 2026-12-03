#!/usr/bin/env python3
"""Make the web version's service worker take over as soon as a new version is downloaded.

Godot's worker waits until every copy of the game is fully closed, which on iPhones
(Home Screen apps) can take several reopens.  This adds skipWaiting() + clients.claim(),
so the next launch always gets the new version, and the page (head_include in
export_presets.cfg) reloads into it on the title screen.
Usage: python3 tools/patch_sw.py build/web/index.service.worker.js
"""
import sys

p = sys.argv[1]
s = open(p).read()
if "deepseadrill-autoupdate" in s:
    sys.exit(0)
pairs = [
    ("cache.addAll(CACHED_FILES)));",
     "cache.addAll(CACHED_FILES)).then(() => self.skipWaiting()));"),
    ("return ('navigationPreload' in self.registration) ? self.registration.navigationPreload.enable() : Promise.resolve();\n\t}));",
     "return ('navigationPreload' in self.registration) ? self.registration.navigationPreload.enable() : Promise.resolve();\n\t}).then(() => self.clients.claim()));"),
]
for a, b in pairs:
    if s.count(a) != 1:
        sys.exit("patch_sw: can't find: " + a[:60])
    s = s.replace(a, b)
s = "// deepseadrill-autoupdate\n" + s
open(p, "w").write(s)
print("patched", p)
