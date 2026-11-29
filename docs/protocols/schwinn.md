# Schwinn 170/270 und Schwinn IC4 (+ Bowflex C6 u. Ä.) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

Beide Bikes haben einen **manuellen Widerstandsknopf**: QZ kann den Widerstand **nicht setzen**, sondern berechnet die Stufe aus Leistung und Trittfrequenz zurück. Beide liefern **echte Leistung**.

---

## Schwinn 170 / 270 (proprietär)

### Erkennung
Name beginnt mit `SCHWINN 170/270`.

### GATT
QZ legt **alle** Dienste an, aktiviert auf jeder Characteristic mit Notify `01 00` bzw. mit Indicate `02 00` und schreibt auf die beschreibbare Characteristic
`5EC4E520-9804-11E3-B4B9-0002A5D5C51B` **oder** `1717B3C0-9803-11E3-90E1-0002A5D5C51B` (bzw. jede mit Write-without-Response) einmalig:

```
07 01 D3 00 1F 05 01
```

Kein Polling.

### Telemetrie – nach Paketlänge unterschieden

| Länge | Inhalt |
|---|---|
| 20 | Byte 18 = Widerstandsstufe (direkt vom Bike) |
| 17 | Byte 4–5 (LE16) = **Kurbelumdrehungs-Zähler**. Trittfrequenz = ΔZähler / Δt(ms) × 60000; Werte ≥ 255 verwerfen |
| 14 | Byte 3–4 (LE16) ÷100 = Geschwindigkeit km/h; **Byte 6–7 (LE16) ÷100 = Leistung W** |

**Tester-Befund (Build 7, 29.11.2026):** Ein Schwinn 170 schickte nur 17-Byte-Pakete (`11 20 00 40 2D 00 00 2B C0 C3 0A 64 73 00 00 00 04`), kein 14-Byte-Leistungspaket. Upcycle liest deshalb Byte 3–5 als LE24 ÷256 (Byte 3 = Bruchteil, Byte 4–5 = QZ-Zähler), mittelt die Trittfrequenz über 3 s, gibt bei jedem 17-Byte-Paket einen Messwert aus und schätzt Watt, bis ein 14-Byte-Paket kommt. Ungeklärt: Byte 8–10 (vermutlich Zeit), 11–12 und 16 (evtl. Stufe).

Die Stufe aus dem 20-Byte-Paket wird zusätzlich durch eine Rückrechnung aus Leistung/Trittfrequenz (siehe unten) für die Peloton-Anzeige ergänzt.

---

## Schwinn IC4 / IC8 / Bowflex C6 (FTMS)

### Erkennung
`IC BIKE…`, `C7-…` (Länge ≠ 17), `C9/C10…`.

### GATT / Protokoll
Standard-FTMS, nur Lesen: Service `0x1826`, Notify auf `0x2AD2`. Kein Request Control, keine Writes. Parsing nach Standard (siehe `ftms.md`).

Die vom Bike gemeldete Widerstandsstufe (falls vorhanden) überschreibt QZ mit der Rückrechnung, sobald diese um mindestens einen einstellbaren Glättungswert abweicht.

---

## Gemeinsam: Rückrechnung Stufe aus Leistung („Schwinn-Formel“)

QZ nutzt eine Peloton-Stufe als Zwischengröße:

```
f(C)   = 0.01243107769·C² + 1.145964912·C − 23.50977444        (C = RPM)
Peloton = ( √( b² − 4a·(c − W·132 / f(C)) ) − b ) / (2a)
          mit a = 0.1469553975, b = −5.841344538, c = 97.62165482
```

Ergibt `NaN` → 0. Diese Formel wird auch bei Merach-MRK, Sportstech SX600 und Snode verwendet.

Umrechnung Peloton → Bike-Stufe (Option):
- v1: über 54 → gleich; unter 26 → `P/5`; sonst `0.04·P² − 1.32·P + 11.8`
- v2: über 20 → `(P − 20) × 1.25`, sonst 1

**ERG:** nicht möglich (kein Aktor). Für Zwift nur Daten durchreichen.

## Quellen
- `src/devices/schwinn170bike/schwinn170bike.cpp`
- `src/devices/schwinnic4bike/schwinnic4bike.cpp`
- `src/devices/bluetooth.cpp` ~2427, ~2444
