#!/bin/bash
# Einrichtung Schaufenster-Raspi (Raspberry Pi OS 13 Trixie, Pi 4, Desktop)
# Aufruf auf dem Pi (als normaler Benutzer, NICHT mit sudo):
#   curl -fsSL https://raw.githubusercontent.com/segelundbootsfahrschule/schaufenster/main/raspi/setup.sh | bash
# Kann gefahrlos mehrfach ausgeführt werden.
set -euo pipefail

# Bildschirm-Zeitplan: beide leer lassen = Bildschirm durchgehend an (24 h)
AN_STUNDE=""     # z. B. 7  (Bildschirm an)
AUS_STUNDE=""    # z. B. 22 (Bildschirm aus)
NEUSTART="30 3 * * 0"   # Neustart einmal pro Woche: sonntags 03:30
REPO=https://github.com/segelundbootsfahrschule/schaufenster.git
ZIEL="$HOME/schaufenster"
BIN="$HOME/.local/bin"
U=$(id -u)

echo "== 1/8 Pakete installieren"
sudo apt-get update -qq
sudo apt-get install -y -qq git wlr-randr python3 cron curl >/dev/null
CHROMIUM=$(command -v chromium || command -v chromium-browser || true)
if [ -z "$CHROMIUM" ]; then sudo apt-get install -y -qq chromium >/dev/null; CHROMIUM=$(command -v chromium); fi

echo "== 2/8 Präsi holen"
if [ -d "$ZIEL/.git" ]; then git -C "$ZIEL" pull -q --ff-only; else git clone -q --depth 1 "$REPO" "$ZIEL"; fi

echo "== 3/8 Desktop prüfen (Autologin + labwc)"
# Trixie: Autologin und labwc sind Standard. Eigene labwc-Autostart-Datei ersetzt
# Taskleiste/Desktop/Bildschirmschoner -> nur noch die Präsi.
grep -rqs '^autologin-user=' /etc/lightdm/ || echo "WARNUNG: Autologin nicht aktiv - bitte per raspi-config einschalten"

mkdir -p "$BIN" "$HOME/.config/systemd/user" "$HOME/.config/labwc"

echo "== 4/8 Lokaler Webserver (http://localhost:8080)"
cat > "$HOME/.config/systemd/user/schaufenster-web.service" <<UNIT
[Unit]
Description=Schaufenster lokaler Webserver
[Service]
ExecStart=/usr/bin/python3 -m http.server 8080 --bind 127.0.0.1 --directory $ZIEL
Restart=always
[Install]
WantedBy=default.target
UNIT

echo "== 5/8 Auto-Update jede Stunde"
cat > "$HOME/.config/systemd/user/schaufenster-update.service" <<UNIT
[Unit]
Description=Schaufenster aktualisieren
[Service]
Type=oneshot
ExecStart=/usr/bin/git -C $ZIEL pull -q --ff-only
UNIT
cat > "$HOME/.config/systemd/user/schaufenster-update.timer" <<UNIT
[Unit]
Description=Schaufenster stündlich aktualisieren
[Timer]
OnBootSec=2min
OnUnitActiveSec=1h
[Install]
WantedBy=timers.target
UNIT
sudo loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable --now schaufenster-web.service schaufenster-update.timer

echo "== 6/8 Bildschirm-Zeitplan"
cat > "$BIN/bildschirm.sh" <<SCRIPT
#!/bin/bash
# bildschirm.sh an|aus|auto
export XDG_RUNTIME_DIR=/run/user/$U WAYLAND_DISPLAY=\${WAYLAND_DISPLAY:-wayland-0}
MODUS=\${1:-auto}
if [ "\$MODUS" = auto ] && [ -z "$AN_STUNDE" ]; then MODUS=an; fi
if [ "\$MODUS" = auto ]; then H=\$(date +%-H); if [ \$H -ge $AN_STUNDE ] && [ \$H -lt $AUS_STUNDE ]; then MODUS=an; else MODUS=aus; fi; fi
for O in \$(wlr-randr | awk '/^[A-Z]/{print \$1}'); do
  if [ "\$MODUS" = an ]; then wlr-randr --output "\$O" --on; else wlr-randr --output "\$O" --off; fi
done
SCRIPT
chmod +x "$BIN/bildschirm.sh"
( crontab -l 2>/dev/null | grep -v bildschirm.sh || true
  if [ -n "$AN_STUNDE" ] && [ -n "$AUS_STUNDE" ]; then
    echo "0 $AN_STUNDE * * * $BIN/bildschirm.sh an"
    echo "0 $AUS_STUNDE * * * $BIN/bildschirm.sh aus"
  fi ) | crontab -

echo "== 7/8 Kiosk-Autostart (Chromium Vollbild)"
cat > "$BIN/kiosk.sh" <<SCRIPT
#!/bin/bash
# wartet auf den lokalen Webserver und startet Chromium im Kiosk-Modus
for i in \$(seq 1 30); do curl -s -o /dev/null http://localhost:8080/ && break; sleep 1; done
( sleep 20; $BIN/bildschirm.sh auto ) &
exec $CHROMIUM --kiosk --incognito --noerrdialogs --disable-infobars \\
  --disable-session-crashed-bubble --password-store=basic \\
  --autoplay-policy=no-user-gesture-required --check-for-update-interval=31536000 \\
  --lang=de --disable-features=Translate,TranslateUI --ozone-platform=wayland "http://localhost:8080/?kiosk"
SCRIPT
chmod +x "$BIN/kiosk.sh"
AUTOSTART="$HOME/.config/labwc/autostart"
touch "$AUTOSTART"
grep -q kiosk.sh "$AUTOSTART" || echo "$BIN/kiosk.sh &" >> "$AUTOSTART"

echo "== Zusatz: Präsi anhalten/starten, Live-Bild"
bash "$ZIEL/raspi/zusatz.sh"

echo "== WLAN-Stromsparmodus aus (stabilere Verbindung)"
for C in $(nmcli -t -f NAME,TYPE connection show | awk -F: '$2=="802-11-wireless"{print $1}'); do
  sudo nmcli connection modify "$C" 802-11-wireless.powersave 2 || true
done

echo "== Automatische Sicherheits-Updates"
sudo apt-get install -y -qq unattended-upgrades >/dev/null
echo 'unattended-upgrades unattended-upgrades/enable_auto_updates boolean true' | sudo debconf-set-selections
sudo dpkg-reconfigure -f noninteractive unattended-upgrades

echo "== WLAN-Wache"
sudo bash "$ZIEL/raspi/wlan-wache.sh"

echo "== 8/8 SD-Karte schonen, wöchentlicher Neustart"
sudo mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nStorage=volatile\nRuntimeMaxUse=30M\n' | sudo tee /etc/systemd/journald.conf.d/schaufenster.conf >/dev/null
echo "$NEUSTART root /sbin/reboot" | sudo tee /etc/cron.d/schaufenster-neustart >/dev/null

echo
echo "FERTIG. Der Pi startet in 10 Sekunden neu und zeigt danach die Präsi."
echo "Bildschirm: ${AN_STUNDE:-durchgehend an}${AUS_STUNDE:+ bis $AUS_STUNDE Uhr}, Neustart sonntags 03:30, Updates stündlich."
sleep 10
sudo reboot
