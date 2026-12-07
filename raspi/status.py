#!/usr/bin/env python3
# Schreibt status.json für Werners Dashboard (läuft im Live-Bild-Dienst alle 20 s).
# Abruf über Tailscale: http://schaufenster:8081/status.json
import json, os, subprocess, sys, time, urllib.request

ziel = sys.argv[1] if len(sys.argv) > 1 else f"/run/user/{os.getuid()}/livebild"
st = {"zeit": int(time.time())}

# Läuft Chromium im Kiosk-Modus (= Präsi aktiv)?
praesi = False
for pid in os.listdir("/proc"):
    if not pid.isdigit():
        continue
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            roh = f.read()
    except OSError:
        continue
    # Chromium schreibt seine Kommandozeile teils als einen String mit Leerzeichen um
    prog = roh.split(b"\0")[0].split(b" ")[0]
    if b"chromium" in os.path.basename(prog) and b"--kiosk" in roh.replace(b"\0", b" ").split():
        praesi = True
        break
st["praesi"] = praesi

# Lokaler Präsi-Webserver und Version
try:
    with urllib.request.urlopen("http://127.0.0.1:8080/version.json", timeout=3) as r:
        st["version"] = json.load(r).get("v")
    st["webserver"] = True
except Exception:
    st["webserver"] = False

# Laufzeit seit Start
with open("/proc/uptime") as f:
    st["laufzeit_s"] = int(float(f.read().split()[0]))

# Alter des letzten Bildschirmfotos
try:
    st["bild_alter_s"] = int(time.time() - os.path.getmtime(os.path.join(ziel, "bild.png")))
except OSError:
    st["bild_alter_s"] = None

# WLAN (Netz + Signal)
try:
    aus = subprocess.run(["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL", "dev", "wifi", "list", "--rescan", "no"],
                         capture_output=True, text=True, timeout=8).stdout
    for z in aus.splitlines():
        if z.startswith("yes:"):
            _, rest = z.split(":", 1)
            ssid, _, signal = rest.rpartition(":")
            st["wlan"] = ssid.replace("\\:", ":")
            st["signal"] = int(signal) if signal.isdigit() else None
            break
except Exception:
    pass

# Letzte Einträge der WLAN-Wache
try:
    with open("/var/log/wlan-wache.log", encoding="utf-8", errors="replace") as f:
        st["wlan_protokoll"] = [z.rstrip() for z in f.readlines()[-10:] if z.strip()]
except OSError:
    st["wlan_protokoll"] = []

tmp = os.path.join(ziel, "status.tmp")
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(st, f, ensure_ascii=False)
os.replace(tmp, os.path.join(ziel, "status.json"))
