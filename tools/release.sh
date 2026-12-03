#!/bin/sh
# Build Windows/Linux/Mac, package them, and publish a GitHub release.
#   sh tools/release.sh v1.0.0            (build + package + publish)
#   sh tools/release.sh v1.0.0 --dry      (build + package only)
set -e
cd "$(dirname "$0")/.."
TAG=${1:?usage: release.sh vX.Y.Z [--dry]}
VER=${TAG#v}
grep -q "const VERSION := \"$VER\"" scripts/g.gd || { echo "scripts/g.gd VERSION is not $VER"; exit 1; }
rm -rf build/windows build/linux build/mac build/pkg
mkdir -p build/windows build/linux build/mac build/pkg
godot --headless --path . --export-release "Windows Desktop" build/windows/DeepSeaDrill.exe
godot --headless --path . --export-release "Linux" build/linux/DeepSeaDrill.x86_64
godot --headless --path . --export-release "macOS" build/mac/DeepSeaDrill.zip
python3 - "$TAG" <<'PY'
import sys, zipfile, tarfile, shutil, os
tag = sys.argv[1]
pkg = "build/pkg"
# Windows
with zipfile.ZipFile(f"{pkg}/DeepSeaDrill-{tag}-Windows.zip", "w", zipfile.ZIP_DEFLATED) as z:
    z.write("build/windows/DeepSeaDrill.exe", "DeepSeaDrill-Windows/DeepSeaDrill.exe")
    z.write("HOW_TO_PLAY.txt", "DeepSeaDrill-Windows/HOW_TO_PLAY.txt")
# Linux
d = f"{pkg}/DeepSeaDrill-Linux"
os.makedirs(d, exist_ok=True)
for f in ["build/linux/DeepSeaDrill.x86_64", "install.sh", "icon.png", "HOW_TO_PLAY.txt"]:
    shutil.copy2(f, d)
os.chmod(f"{d}/DeepSeaDrill.x86_64", 0o755)
os.chmod(f"{d}/install.sh", 0o755)
with tarfile.open(f"{pkg}/DeepSeaDrill-{tag}-Linux.tar.gz", "w:gz") as t:
    t.add(d, "DeepSeaDrill-Linux")
# Mac: Godot's zip already keeps the app's permissions
shutil.copy2("build/mac/DeepSeaDrill.zip", f"{pkg}/DeepSeaDrill-{tag}-Mac.zip")
print("packaged", tag)
PY
ls -la build/pkg
[ "${2:-}" = "--dry" ] && exit 0
gh release create "$TAG" build/pkg/DeepSeaDrill-"$TAG"-*.* --latest --title "Deep Sea Drill Co. $TAG" --notes-file build/notes.md
