# MePanel – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `MEPANEL`.

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF1` |
| Notify | `0xFFF2` |

(Umgekehrt zu den meisten `FFF0`-Geräten: hier ist **FFF1 = Write**, FFF2 = Notify.)

## Init

Einmal `1E 11 00 11` (Format: `<Typ> <a> <b> <a+b>`). Kein Polling.

## Telemetrie (≥ 3 Byte; Byte 0 = Typ, Byte 1–2 = Wert BE16)

| Typ (dez / hex) | Inhalt | Umrechnung |
|---|---|---|
| 30 / `1E` | Geschwindigkeit | ÷100 km/h |
| 45 / `2D` | Trittfrequenz | U/min |
| 60 / `3C` | Zeit | Byte 1 = Minuten, Byte 2 = Sekunden |
| 75 / `4B` | Distanz | ÷10 (in QZ ungenutzt) |
| 90 / `5A` | Kalorien | ÷10 (in QZ ungenutzt) |
| 105 / `69` | **Leistung** | ÷10 W |
| 120 / `78` | Puls | Byte 1 |
| 135, 150, 165 | Fettmessung, Puls-Antwort, **Fehler** | – |
| 180, 195 | Konsole fragt Programm / Status an | – |
| 210 | Konsole fragt Einheiten an (Byte 1 = 0 → Zoll; Byte 2 = 1 → männlich) | – |
| 225 / 226 / 227 | Konsole fragt Größe / Gewicht / Alter an (Wert LE16 aus Byte 1–2) | – |

Die Anfragen 180–227 deuten darauf hin, dass die Konsole Nutzerdaten erwartet; QZ beantwortet sie nicht.

## Widerstand

**Nicht setzbar** (kein Befehl bekannt).

## Bewertung

Nur lesen, echte Watt. Aufwand S.

## Quellen
- `src/devices/mepanelbike/mepanelbike.cpp`
- `src/devices/bluetooth.cpp` ~2416
