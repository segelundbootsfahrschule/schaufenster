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
# Prüft die Internetverbindung; Ausfälle landen im Journal und dauerhaft in /var/log/wlan-wache.log
Z=/run/wlan-wache.zaehler; S=/run/wlan-wache.seit; LOG=/var/log/wlan-wache.log
N=$(cat $Z 2>/dev/null || echo 0)
notiz(){ logger -t wlan-wache "$1"; echo "$(date '+%d.%m.%Y %H:%M')  $1" >> $LOG; tail -n 500 $LOG > $LOG.tmp && mv $LOG.tmp $LOG; }
if ping -c 2 -W 5 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 5 9.9.9.9 >/dev/null 2>&1; then
  if [ "$N" != 0 ]; then
    SEIT=$(cat $S 2>/dev/null || date +%s); MIN=$(( ($(date +%s)-SEIT)/60 ))
    notiz "Verbindung wieder da - Ausfall ca. $MIN Min. ($(iwgetid -r 2>/dev/null || echo LAN))"
  fi
  echo 0 > $Z; rm -f $S; exit 0
fi
N=$((N+1)); echo $N > $Z
[ $N = 1 ] && { date +%s > $S; notiz "Keine Verbindung - Ausfall beginnt"; }
if [ $N -ge 6 ]; then notiz "30 Minuten offline - Neustart"; sync; /sbin/reboot
elif [ $N -ge 3 ]; then notiz "Netzwerkverwaltung neu gestartet (Versuch $N)"; systemctl restart NetworkManager
else nmcli radio wifi off; sleep 3; nmcli radio wifi on
fi
S
chmod +x /usr/local/bin/wlan-wache

# Start des Pi ebenfalls festhalten
cat > /etc/systemd/system/wlan-wache-start.service <<'U'
[Unit]
Description=WLAN-Wache: Systemstart protokollieren
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'echo "$(date "+%%d.%%m.%%Y %%H:%%M")  Pi gestartet" >> /var/log/wlan-wache.log'
[Install]
WantedBy=multi-user.target
U
printf '#!/bin/sh\necho "WLAN-Protokoll (letzte 30 Einträge):"\ntail -n 30 /var/log/wlan-wache.log 2>/dev/null || echo "noch keine Einträge"\n' > /usr/local/bin/wlan-protokoll
chmod +x /usr/local/bin/wlan-protokoll
touch /var/log/wlan-wache.log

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
systemctl enable wlan-wache-start.service
systemctl reload NetworkManager || true
echo "FERTIG: WLAN-Wache aktiv. Protokoll ansehen mit: wlan-protokoll"
