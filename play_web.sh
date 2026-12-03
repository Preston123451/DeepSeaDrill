#!/bin/sh
# Play the HTML version of Deep Sea Drill Co. in a browser -- on this PC, or on a phone on the same Wi-Fi.
# (Browsers won't run it straight from the files, so this starts a tiny local web server.)
cd "$(dirname "$0")/build/web" || { echo "Export it first: godot --headless --export-release Web build/web/index.html"; exit 1; }
PORT=8062
LAN_IP=$(ip -4 -o route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')
echo "Deep Sea Drill Co. is running!"
echo "  On this PC:          http://localhost:$PORT"
[ -n "$LAN_IP" ] && echo "  On your phone/iPad:  http://$LAN_IP:$PORT   (same Wi-Fi)"
echo "  If the phone can't connect, open the firewall once:  sudo ufw allow from ${LAN_IP%.*}.0/24 to any port $PORT proto tcp"
echo "Press Ctrl+C to stop."
xdg-open "http://localhost:$PORT" >/dev/null 2>&1 &
exec python3 -m http.server "$PORT"
