#!/usr/bin/env python3
"""Liest einen Theorieplan-PDF der Fahrschule Neun (Excel-Export) und schreibt JSON.
Aufruf: theorieplan.py plan.pdf > theorie.json"""
import json, re, subprocess, sys
LEKTIONEN = {}
SPALTEN = [  # Reihenfolge wie im Plan
    ("Mommsenstr. 71a", "Nürnberg", "10:00", "11:30"),
    ("Mommsenstr. 71a", "Nürnberg", "19:00", "20:30"),
    ("Maxfeldstr. 61", "Nürnberg", "17:30", "19:00"),
    ("Maxfeldstr. 61", "Nürnberg", "19:00", "20:30"),
    ("Hauptstr. 82", "Heroldsberg", "18:30", "20:00"),
]
txt = subprocess.run(["pdftotext", "-layout", sys.argv[1], "-"], capture_output=True, text=True).stdout
lines = txt.splitlines()
# Spaltenmitten aus der Zeitzeile ermitteln
zeit = next(l for l in lines if re.search(r"\d\d:\d\d - \d\d:\d\d", l))
mitten = [m.start() + len(m.group()) / 2 for m in re.finditer(r"\d\d:\d\d - \d\d:\d\d", zeit)]
for l in lines:
    m = re.match(r"\s*(\d{1,2}) (.+?)\s*$", l)
    if m and not re.match(r"\s*\d{1,2}\.\d", l):
        LEKTIONEN[m.group(1)] = re.split(r"\s{3,}", m.group(2))[0].strip()
termine = []
for l in lines:
    m = re.match(r"\s*(\d\d)\.(\d\d)\.(\d{4}) (\S+)(.*)$", l)
    if not m: continue
    datum = f"{m.group(3)}-{m.group(2)}-{m.group(1)}"
    rest_start = m.start(5)
    if "Kein Unterricht" in l:
        continue
    for t in re.finditer(r"\S+", m.group(5)):
        pos = rest_start + t.start() + len(t.group()) / 2
        i = min(range(len(mitten)), key=lambda k: abs(mitten[k] - pos))
        ort, stadt, von, bis = SPALTEN[i]
        nr = t.group()
        termine.append({"datum": datum, "von": von, "bis": bis, "standort": ort, "ort": stadt,
                        "lektion": nr, "titel": LEKTIONEN.get(nr, "Pkw-spezifischer Unterricht" if nr.startswith("B") else "")})
print(json.dumps({"quelle": sys.argv[1].split("/")[-1], "termine": termine}, ensure_ascii=False, indent=1))
