# Schwinn 170/270 und Schwinn IC4 (+ Bowflex C6 u. Ä.) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

Beide Bikes haben einen **manuellen Widerstandsknopf**: QZ kann den Widerstand **nicht setzen**, sondern berechnet die Stufe aus Leistung und Trittfrequenz zurück. Beide liefern **echte Leistung**.

---

## Schwinn 170 / 270 (proprietär)

### Erkennung
Name beginnt mit `SCHWINN 170/270`.

### GATT (verifiziert, Stand 30.11.2026)
Quelle: [ha-schwinn-bike](https://github.com/witoldwitkowski/ha-schwinn-bike) `docs/PROTOCOL.md` (MIT), an der Konsole geprüft
(Firmware `R04.12.004P`); dort wiederum nach TrackMyIndoorWorkout (`schwinn_x70.dart`). QZ liest Teile davon falsch.

- Service `3BF58980-3A2F-11E6-9011-0002A5D5C51B`, kein FTMS, nur eine Verbindung gleichzeitig.
- Start: `05 03 D9 00 1F` (Länge, Seq, Prüfsumme → Summe 0, 00, Befehl 1F) auf **`1717B3C0-…`** schreiben.
  `5EC4E520-…` ist ein laufender Zähler (QZ schrieb dorthin), nur Notlösung.
- Upcycle abonniert alle Notify-Characteristics.

### Telemetrie
| Characteristic | Paket | Inhalt |
|---|---|---|
| `5C7D82A0-…` | 17 B `11 20 00 …`, eines pro **1/8 Kurbelumdrehung**, nur beim Treten | Kurbel = b3/256 + LE16(b4,b5); Uhr LE16(b8,b9) in 1/1024 s (Überlauf alle 64 s); **Stufe = b16 (1–25)**; LE48(b10…b15) Kalorien-ähnlich, driftet → ignorieren |
| `5C7D82A0-…` | 5 B `05 09 <user> <state> 00` | Konsolen-Nutzer; state 1 = Training gestartet, 3 = beendet |
| `A46A4A80-…` | 14 B, ~10 Hz, Tags | b2=`61` Tempo LE16(b3,b4) in 0,01 **mph**; b5=`60` Leistung LE16(b6,b7) in 0,01 W; b8=`3D` Energie LE16(b9,b10) ≈ kcal; b11=`3E` Strecke LE16(b12,b13) in 0,01 Meilen (mit Startversatz, Differenzen nutzen) |
| `6BE8F580-…` | 20 B | Handgriff-Puls b16 wenn b15=`5A` (oft 0 oder Ausreißer ~185); b18 wiederholt die Stufe |

Verhalten: Ohne gestartetes Training an der Konsole sendet das Bike nichts. Treten stoppt → 17-B-Pakete hören auf,
Tempo/Leistung im 14-B-Paket bleiben stehen → Upcycle setzt Trittfrequenz/Tempo nach 2,5 s ohne Kurbelpaket auf 0.
Die Bike-Leistung ist selbst geschätzt (aus Stufe und Kadenz) → Upcycle zeigt weiter „≈“.

**Tester-Befund (Build 9, 29.11.2026):** Konsole Stufe 11, App zeigte 12 (Stufe aus einem 20-B-Paket), Strecke 0,00
(kein 14-B-Paket, und BikeManager integrierte das Tempo nicht), Pakete: `11 20 00 20 8a 01 00 a0 54 76 b0 3e 81 05 00 00 0b`.
Behoben in Build 12: Stufe aus b16, Kadenz über die Bike-Uhr, Startbefehl auf 1717B3C0, Motion-Paket, Strecke aus Tempo.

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
