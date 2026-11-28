# Pafers (Bike) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `PAFERS_`. Pafers-Laufbänder heißen gleich; QZ nimmt das Bike, solange die Nutzeroption „Pafers Laufband“ aus ist. Für uns: beim ersten Verbinden fragen.

## GATT

| Rolle | UUID |
|---|---|
| Service | `72D70001-501F-46F7-95F9-23846EE1ABA3` |
| Write | `72D70002-501F-46F7-95F9-23846EE1ABA3` |
| Notify | `72D70003-501F-46F7-95F9-23846EE1ABA3` |

CCCD `01 00`.

## Init

`55 BB 01 FF`, `55 0C 01 FF`, `55 25 01 FF`, `55 0A 01 01` – jeweils bis 300 ms auf ein Notify warten.

## Polling

Takt 400 ms; **alle 2 s**: `55 0D 0A FF FF FF FF FF FF FF FF FF FF` (13 Byte).

## Telemetrie (genau 10 Byte, sonst ignorieren)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 3 | Geschwindigkeit | uint8, km/h (ganzzahlig) |
| 5 | Widerstandsstufe | uint8 |
| 7 | Trittfrequenz | uint8, U/min |
| 8–9 | **Leistung** | BE16, W |

Kein Puls im Paket. Watt = 0 bei RPM 0.

## Widerstand setzen

```
55 11 01 <Stufe>
```
Stufe 1–24 (QZ klemmt). Nur senden, wenn ≠ aktueller Stufe.

**ERG:** gelernte Tabelle (`power-and-erg.md`), kein festes Modell. Peloton-Umrechnung wie bei Sole (in QZ als „noch anzupassen“ markiert).

## Bewertung

Echte Watt, Widerstand setzbar, einfaches Protokoll. Aufwand S–M.

## Quellen
- `src/devices/pafersbike/pafersbike.cpp`
- `src/devices/bluetooth.cpp` ~2931
