#!/usr/bin/env python3
"""Holt die Theoriepläne (PDF) der Fahrschule Neun von fahrschule-neun.de, liest sie aus
und schreibt fahrschule9/theorie.json. Läuft wöchentlich als GitHub Action.
Bei Fehlern bleibt die alte Datei stehen."""
import datetime as dt, json, pathlib, re, subprocess, sys, tempfile, urllib.request
SEITE = "https://fahrschule-neun.de/"
ZIEL = pathlib.Path(__file__).resolve().parent.parent / "fahrschule9" / "theorie.json"
PARSER = pathlib.Path(__file__).resolve().parent / "theorieplan.py"
UA = {"User-Agent": "Mozilla/5.0 (Schaufenster Segel-und-Bootsfahrschule)"}

def hole(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=30) as r:
        return r.read()
try:
    html = hole(SEITE).decode("utf-8", "replace")
    urls = sorted(set(re.findall(r'https://fahrschule-neun\.de/wp-content/uploads/[^"\']+?/\d{4}-\d{2}_[^"\'/]+?\.pdf', html)))
    if not urls:
        raise RuntimeError("keine Theorieplan-PDFs auf der Website gefunden")
    termine = []
    with tempfile.TemporaryDirectory() as d:
        for u in urls:
            p = pathlib.Path(d) / u.rsplit("/", 1)[1]
            p.write_bytes(hole(u))
            out = subprocess.run([sys.executable, str(PARSER), str(p)], capture_output=True, text=True, check=True).stdout
            termine += json.loads(out)["termine"]
    grenze = (dt.date.today() - dt.timedelta(days=7)).isoformat()
    eindeutig = {(t["datum"], t["von"], t["standort"]): t for t in termine if t["datum"] >= grenze}
    termine = sorted(eindeutig.values(), key=lambda t: (t["datum"], t["von"]))
    if not termine:
        raise RuntimeError("keine aktuellen Termine in den PDFs")
    ZIEL.write_text(json.dumps({"quellen": [u.rsplit("/", 1)[1] for u in urls], "termine": termine,
                                "stand": dt.datetime.now(dt.timezone.utc).isoformat(timespec="minutes")},
                               ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"theorie.json: {len(termine)} Termine aus {len(urls)} PDF(s)")
except Exception as e:
    print(f"::warning::Theorieplan Fahrschule Neun nicht aktualisiert: {e}")
