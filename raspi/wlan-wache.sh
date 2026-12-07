#!/bin/bash
# WLAN dauerhaft stabil halten (einmalig mit sudo ausführen, beliebig oft wiederholbar):
#  1. WLAN-Stromsparmodus für alle Netze aus
#  2. NetworkManager gibt nie auf, sich neu zu verbinden (Standard: nach 4 Fehlversuchen Schluss!)
#  3. "WLAN-Wache": prüft alle 5 Minuten die Verbindung, verbindet neu und startet
#     den Pi nach 30 Minuten ohne Netz neu.
set -e
[ "$(id -u)" = 0 ] || { echo "Bitte mit sudo starten: sudo bash $0"; exit 1; }

printf '[connection]\nwifi.powersave = 2\n' > /etc/NetworkManager/conf.d/wifi-powersave-off.conf
for C in $(nmcli -t -f NAME,TYPE connection show | awk -F: '$2=="802-11-wireless"{print $1}'); do
  nmcli connection modify "$C" 802-11-wireless.powersave 2 connection.autoconnect yes connection.autoconnect-retries 0
  echo "  WLAN '$C': Stromsparen aus, unbegrenzte Neuverbindung"
done
iw dev wlan0 set power_save off 2>/dev/null || true

cat > /usr/local/bin/wlan-wache <<'S'
#!/bin/bash
Z=/run/wlan-wache.zaehler; N=$(cat $Z 2>/dev/null || echo 0)
if ping -c 2 -W 5 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 5 9.9.9.9 >/dev/null 2>&1; then
  [ "$N" != 0 ] && logger -t wlan-wache "Verbindung wieder da (nach $N Fehlversuchen)"
  echo 0 > $Z; exit 0
fi
N=$((N+1)); echo $N > $Z
logger -t wlan-wache "Keine Verbindung (Versuch $N)"
if [ $N -ge 6 ]; then logger -t wlan-wache "30 Minuten offline - Neustart"; sync; /sbin/reboot
elif [ $N -ge 3 ]; then systemctl restart NetworkManager
else nmcli radio wifi off; sleep 3; nmcli radio wifi on
fi
S
chmod +x /usr/local/bin/wlan-wache

cat > /etc/systemd/system/wlan-wache.service <<'U'
[Unit]
Description=WLAN-Wache Schaufenster
[Service]
Type=oneshot
ExecStart=/usr/local/bin/wlan-wache
U
cat > /etc/systemd/system/wlan-wache.timer <<'U'
[Unit]
Description=WLAN-Wache alle 5 Minuten
[Timer]
OnBootSec=5min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
U
systemctl daemon-reload
systemctl enable --now wlan-wache.timer
systemctl reload NetworkManager || true
echo "FERTIG: WLAN-Wache aktiv. Protokoll ansehen mit: journalctl -t wlan-wache"
