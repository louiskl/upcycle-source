# XCX – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `XCX-`. **Wichtig:** Das Gerät meldet auch FTMS, CSC und Cycling Power, aber laut QZ kommen dort keine brauchbaren Daten – die Namensprüfung muss **vor** dem generischen FTMS-Treiber greifen.

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF5` (von QZ nicht benutzt) |
| Notify | `0xFFF6` |

Nur CCCD `01 00` auf `0xFFF6`. Kein Init, kein Polling.

## Telemetrie (20 oder 23 Byte, Byte 0–1 = `FA 05`)

Ausgewertet werden nur die ersten 20 Byte; die 3 Zusatzbytes der 23-Byte-Variante sind unbekannt.

| Offset | Inhalt | Kodierung |
|---|---|---|
| 2, 3 | Zustand 1, 2 | Bedeutung unbekannt |
| 4–5 | Timer | LE16 |
| 6–7 | Geschwindigkeit | LE16 ÷10 km/h |
| 8–10 | Distanz | LE24 ÷10 (Einheit vermutl. km/100 m) |
| 11–12 | Energie | LE16, kcal |
| 13–14 | Trittfrequenz | LE16 |
| 15–16 | unbekannt | |
| 17 | **Leistung** | uint8, W – **nur bis 255 W belegt**; ob Byte 16 das High-Byte ist, ist unbekannt |
| 18–19 | Widerstandsstufe | LE16 |

## Widerstand

**Nicht setzbar** (QZ sendet nichts).

## Bewertung

Nur lesen, echte Watt (bis 255 W gesichert). Aufwand S. **Offen:** High-Byte der Leistung → beim Gerätetest über 255 W prüfen.

## Quellen
- `src/devices/xcxbike/xcxbike.cpp`
- `src/devices/bluetooth.cpp` ~1871
