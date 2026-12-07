#!/bin/bash
# Zusatzfunktionen Schaufenster-Pi (ohne sudo, beliebig oft ausführbar):
#  - praesi-stop / praesi-start : Präsi anhalten (normaler Desktop) bzw. wieder starten
#  - Live-Bild: Bildschirmfoto alle 20 s, ansehen unter http://schaufenster:8081 (nur Tailscale/LAN)
#  - Status für Werners Dashboard: http://schaufenster:8081/status.json
set -euo pipefail
ZIEL="$HOME/schaufenster"; BIN="$HOME/.local/bin"; U=$(id -u)
mkdir -p "$BIN" "$HOME/.config/systemd/user"
ENVS="export XDG_RUNTIME_DIR=/run/user/$U WAYLAND_DISPLAY=\${WAYLAND_DISPLAY:-wayland-0}"

cat > "$BIN/praesi-stop" <<S
#!/bin/bash
# Präsi anhalten und normalen Desktop (Taskleiste, Symbole) zeigen
$ENVS
pkill -f kiosk.sh || true; pkill chromium || true; sleep 1
setsid lwrespawn pcmanfm-pi >/dev/null 2>&1 &
setsid lwrespawn wf-panel-pi >/dev/null 2>&1 &
echo "Präsi angehalten - Desktop sichtbar. Fortsetzen mit: praesi-start"
S
cat > "$BIN/praesi-start" <<S
#!/bin/bash
# Desktop ausblenden und Präsi wieder im Vollbild starten
$ENVS
pkill -f "lwrespawn pcmanfm-pi" || true; pkill -f "lwrespawn wf-panel-pi" || true
pkill pcmanfm-pi || true; pkill wf-panel-pi || true; pkill chromium || true; sleep 1
setsid $BIN/kiosk.sh >/dev/null 2>&1 &
echo "Präsi läuft wieder."
S
chmod +x "$BIN/praesi-stop" "$BIN/praesi-start"

# Live-Bild
cat > "$BIN/livebild.sh" <<S
#!/bin/bash
$ENVS
D=/run/user/$U/livebild; mkdir -p \$D; cp -f $ZIEL/raspi/livebild/index.html \$D/
while true; do
  grim -s 0.5 -t png -l 6 \$D/neu.png 2>/dev/null && mv -f \$D/neu.png \$D/bild.png
  python3 $ZIEL/raspi/status.py \$D 2>/dev/null
  sleep 20
done
S
chmod +x "$BIN/livebild.sh"
cat > "$HOME/.config/systemd/user/livebild-foto.service" <<UNIT
[Unit]
Description=Schaufenster Live-Bild (Bildschirmfoto alle 20 s)
[Service]
ExecStart=$BIN/livebild.sh
Restart=always
RestartSec=10
[Install]
WantedBy=default.target
UNIT
cat > "$HOME/.config/systemd/user/livebild-web.service" <<UNIT
[Unit]
Description=Schaufenster Live-Bild Webseite (Port 8081)
[Service]
ExecStartPre=/bin/mkdir -p /run/user/$U/livebild
ExecStart=/usr/bin/python3 -m http.server 8081 --directory /run/user/$U/livebild
Restart=always
[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable --now livebild-foto.service livebild-web.service
systemctl --user restart livebild-foto.service
echo "Zusatz eingerichtet: praesi-stop / praesi-start, Live-Bild auf Port 8081"
