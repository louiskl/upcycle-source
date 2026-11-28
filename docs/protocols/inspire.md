# Inspire (IC…) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `IC` und ist **genau 8 Zeichen** lang (z. B. `IC12345A`). Achtung: Kollision mit anderen `IC…`-Namen möglich → zusätzlich Dienst prüfen.

## GATT

| Rolle | UUID |
|---|---|
| Service | `7EE7E1FA-6FD8-4CBD-B648-A2CDCFA4E7F4` |
| Notify | `7EE72AD1-6FD8-4CBD-B648-A2CDCFA4E7F4` |

Nur CCCD `01 00` auf der Notify-Characteristic. **Kein Schreiben, keine Init, kein Polling** – das Bike sendet selbst.

## Telemetrie (genau 8 Byte)

| Offset | Inhalt |
|---|---|
| 3 | Trittfrequenz (U/min) |
| 6 | Widerstandsstufe (1–40) |

Keine Leistung, kein Puls. Geschwindigkeit = `0,37497622 × RPM` km/h.

## Watt-Schätzung (RPM 0 → 0 W)

**Standard:**
- RPM < 90: `W = 3,59 · e^(0,0217·RPM) · e^(0,095·Stufe)`
- RPM ≥ 90: `W = 3,59 · e^(0,0217·RPM) · e^(0,088·Stufe)`

**Option „Formel 1“:** `W = 3,59 · e^(0,0217·RPM) · e^(0,088·Stufe) / 2,2`; Peloton = `0,0014·s³ − 0,0796·s² + 2,575·s + 0,0444`.

**Option „Formel 2“** (gemessen, linear je Stufe): `W = m(Stufe) · RPM + q(Stufe)`, min. 0; Peloton = `0,002·s³ − 0,1478·s² + 4,2412·s + 1,8102`.

| Stufe | m | q |
|---|---|---|
| 1 | 0.6 | -7.67 |
| 2 | 0.7 | -13.33 |
| 3 | 0.75 | -13.5 |
| 4 | 0.7 | -6 |
| 5 | 0.9 | -20 |
| 6 | 0.85 | -12.83 |
| 7 | 0.85 | -7.5 |
| 8 | 1 | -16.67 |
| 9 | 1.1 | -21.33 |
| 10 | 1.25 | -29.17 |
| 11 | 1.5 | -44.33 |
| 12 | 1.4 | -31.67 |
| 13 | 1.4 | -23.67 |
| 14 | 1.5 | -27 |
| 15 | 1.5 | -20 |
| 16 | 1.8 | -40.33 |
| 17 | 1.75 | -25.83 |
| 18 | 2 | -38.67 |
| 19 | 2.15 | -43.17 |
| 20 | 2.55 | -72.5 |
| 21 | 2.65 | -71.5 |
| 22 | 2.65 | -65.5 |
| 23 | 2.85 | -68.5 |
| 24 | 2.9 | -62.67 |
| 25 | 3.25 | -80.5 |
| 26 | 3.65 | -103.17 |
| 27 | 3.4 | -66 |
| 28 | 4.05 | -109.83 |
| 29 | 4.05 | -95.17 |
| 30 | 4.2 | -95 |
| 31 | 4.25 | -79.5 |
| 32 | 4.8 | -111.67 |
| 33 | 5.35 | -136.83 |
| 34 | 5.5 | -132.33 |
| 35 | 6.1 | -160 |
| 36 | 5.35 | -66.17 |
| 37 | 5.95 | -93.5 |
| 38 | 6.65 | -131.5 |
| 39 | 7.25 | -149.5 |
| 40 | 7.05 | -92.17 |

Ohne Option: Peloton = Stufe × 2,5.

## Widerstand

**Nicht setzbar.**

## Bewertung

Nur lesen, Watt geschätzt. Aufwand S.

## Quellen
- `src/devices/inspirebike/inspirebike.cpp`
- `src/devices/bluetooth.cpp` ~3010
