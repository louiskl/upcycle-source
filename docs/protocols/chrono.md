# Chrono (Bike) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `CHRONO ` (mit Leerzeichen).

## GATT

| Rolle | UUID |
|---|---|
| Service | `A026EE07-0A7D-4AB3-97FA-F1500F9FEB8B` |
| Notify | `A026E01D-0A7D-4AB3-97FA-F1500F9FEB8B` |

Nur CCCD `01 00`. **Kein Schreiben, keine Init, kein Polling.**

## Telemetrie (genau 19 Byte)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 6–7 | Geschwindigkeit | **LE16** ÷100 km/h |
| 8 | Trittfrequenz | uint8 **÷2** (halbe U/min) |
| 17–18 | **Leistung** | **LE16**, W |

Kein Puls, keine Stufe im Paket. QZ zeigt als „Stufe“ die aus Watt und RPM zurückgerechnete Peloton-Stufe (Formel in `schwinn.md`).

## Widerstand

**Nicht setzbar.**

## Bewertung

Nur lesen, echte Watt. Aufwand S (kleinster Treiber überhaupt).

## Quellen
- `src/devices/chronobike/chronobike.cpp`
- `src/devices/bluetooth.cpp` ~3033
