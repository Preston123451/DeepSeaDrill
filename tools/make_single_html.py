#!/usr/bin/env python3
"""Pack the Godot web export (build/web) into ONE self-contained HTML file.

The result runs by double-clicking it (file://) with no web server, which is what
school Chromebooks need: download DeepSeaDrill.html, open it from the Files app, play.
The .wasm and .pck are gzip'd + base64'd into the page and served to the Godot loader
by a tiny fetch() override; the audio worklets become data: URLs.

Usage: python3 tools/make_single_html.py [build/web] [build/DeepSeaDrill.html]
"""
import base64, gzip, re, sys, pathlib

src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
out = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "build/DeepSeaDrill.html")

html = (src / "index.html").read_text()
engine_js = (src / "index.js").read_text()


def blob(name: str) -> str:
    data = gzip.compress((src / name).read_bytes(), 9, mtime=0)
    return base64.b64encode(data).decode()


worklet = (src / "index.audio.worklet.js").read_text()
pos_worklet = (src / "index.audio.position.worklet.js").read_text()
icon = base64.b64encode((src / "index.icon.png").read_bytes()).decode()

shim = """
<script type="application/octet-stream" id="blob-wasm">%WASM%</script>
<script type="application/octet-stream" id="blob-pck">%PCK%</script>
<script>
(function () {
  // Serve the packed engine + game data to Godot's loader, so no server is needed.
  const packed = { "index.wasm": ["blob-wasm", "application/wasm"], "index.pck": ["blob-pck", "application/octet-stream"] };
  const realFetch = window.fetch.bind(window);
  window.fetch = async function (input, init) {
    const url = typeof input === "string" ? input : (input && input.url) || "";
    const name = url.split("?")[0].split("/").pop();
    if (packed[name]) {
      const el = document.getElementById(packed[name][0]);
      const gz = await realFetch("data:application/octet-stream;base64," + el.textContent.trim());
      const body = gz.body.pipeThrough(new DecompressionStream("gzip"));
      const bytes = await new Response(body).arrayBuffer();
      return new Response(bytes, { status: 200, headers: { "Content-Type": packed[name][1], "Content-Length": String(bytes.byteLength) } });
    }
    return realFetch(input, init);
  };
  // Service workers don't exist on file:// pages; make the engine's lookups quietly find none.
  if (location.protocol === "file:" && window.ServiceWorkerContainer) {
    ServiceWorkerContainer.prototype.getRegistration = () => Promise.resolve(undefined);
    ServiceWorkerContainer.prototype.getRegistrations = () => Promise.resolve([]);
  }
  // Audio worklets are loaded by URL; hand them data: URLs instead.
  const worklets = {
    // data: URLs, not blob: -- blob: worklets fail to load from a file:// page.
    ".audio.worklet.js": "data:text/javascript," + encodeURIComponent(%WORKLET%),
    ".audio.position.worklet.js": "data:text/javascript," + encodeURIComponent(%POSWORKLET%),
  };
  if (window.AudioWorklet) {
    const realAdd = AudioWorklet.prototype.addModule;
    AudioWorklet.prototype.addModule = function (url, opts) {
      const u = String(url);
      const key = u.endsWith(".audio.position.worklet.js") ? ".audio.position.worklet.js"
        : u.endsWith(".audio.worklet.js") ? ".audio.worklet.js" : null;
      return realAdd.call(this, key ? worklets[key] : url, opts);
    };
  }
})();
</script>
"""
import json
shim = (shim.replace("%WASM%", blob("index.wasm")).replace("%PCK%", blob("index.pck"))
        .replace("%WORKLET%", json.dumps(worklet).replace("</", "<\\/"))
        .replace("%POSWORKLET%", json.dumps(pos_worklet).replace("</", "<\\/")))

# Inline the engine script (after our shim, so the fetch override is already in place).
engine_tag = "<script>" + engine_js.replace("</script", "<\\/script") + "</script>"
html = html.replace('<script src="index.js"></script>', shim + engine_tag, 1)
# Inline icons; drop links to files that won't exist next to the single HTML.
html = re.sub(r'<link[^>]*href="index\.apple-touch-icon\.png"[^>]*>', '', html)
html = re.sub(r'<link[^>]*href="index\.icon\.png"[^>]*>',
              f'<link id="-gd-engine-icon" rel="icon" href="data:image/png;base64,{icon}">', html)
# The Home Screen / offline service worker needs a real website; a lone file can't use it.
html = re.sub(r',\s*"serviceWorker"\s*:\s*"[^"]*"', '', html)
html = re.sub(r'<link[^>]*rel="manifest"[^>]*>', '', html)
assert "index.js\"" not in html, "engine script wasn't inlined"
out.write_text(html)
print(f"wrote {out} ({out.stat().st_size / 1e6:.1f} MB)")
