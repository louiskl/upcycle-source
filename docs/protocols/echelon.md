# Echelon (Connect Sport / EX-Serie) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

BLE-Name beginnt mit `ECH` und ist **kein** Rudergerät (`ECH-ROW`, `ROWSPORT`, `ROW-7S-`, `ROW-S`), Stride (`ECH-STRIDE`, `ECH-UK-`, `ECH-FR-`, `STRIDE…`, `ECH-SD-SPT`) oder Stepper (`ECH-EC-SPT`).

## GATT

| Rolle | UUID |
|---|---|
| Service | `0BF669F1-45F2-11E7-9598-0800200C9A66` |
| Write | `0BF669F2-45F2-11E7-9598-0800200C9A66` |
| Notify 1 | `0BF669F3-45F2-11E7-9598-0800200C9A66` |
| Notify 2 | `0BF669F4-45F2-11E7-9598-0800200C9A66` |

Beide Notify-Characteristics per CCCD `01 00` einschalten.

## Rahmen

`F0 <cmd> <len> <daten…> <cs>` – **cs = Summe aller vorherigen Bytes mod 256**. QZ wartet nach jedem Write bis 300 ms.

## Init (nach CCCD)

| # | Bytes | Wiederholungen |
|---|---|---|
| 1 | `F0 A1 00 91` | 4× |
| 2 | `F0 A3 00 93` | 1× |
| 3 | `F0 A1 00 91` | 1× |
| 4 | `F0 B0 01 01 A2` | 1× |

Nach einem Reconnect setzt QZ den Widerstand von vor dem Abbruch wieder.

## Polling

Takt intern 200 ms; **alle 2 s** ein Poll:
`F0 A0 01 <zähler> <cs>` – Zähler läuft 1…255 und springt nach 255 auf 1 (nie 0).
Beispiel Zähler 1: `F0 A0 01 01 92`.

## Telemetrie

| Paket | Erkennung | Inhalt |
|---|---|---|
| Widerstand | 5 Byte, beginnt `F0 D2` | Byte 3 = aktuelle Stufe |
| Messwerte | 13 Byte (Header `F0 D1`) | Byte 3–4 = Zeit in s (BE, nur Konsole), Byte 7–8 = Distanz (BE, ÷100), **Byte 10 = Trittfrequenz** |
| „Gesperrt“ | 8 Byte, beginnt `F0 E0` | Bike ist gesperrt, siehe Eigenheiten |
| Entsperr-Antwort | exakt `F0 A5 01 0E A4` | Bike wurde entsperrt |

**Keine echte Leistung** – Watt werden geschätzt (Tabelle unten). Geschwindigkeit: `km/h = 0.37497622 × RPM`.

## Widerstand setzen

`F0 B1 01 <Stufe> <cs>`, Bereich **1–32**. Beispiel Stufe 10: `F0 B1 01 0A AC`.
QZ sendet nur bei Änderung.

**„Gänge vom Bike“** (Option in QZ): Dreht der Fahrer am Knopf (gemeldete Stufe weicht von der angeforderten ab, Differenz < 6), rechnet QZ das als virtuelle Gangänderung um, statt dagegen zu regeln.

## Wichtige Eigenheit: gesperrte Bikes (neuere Firmware)

Neuere Echelon-Firmware schickt ein 8-Byte-Paket `F0 E0 …` und liefert **keine Daten, bis die offizielle Echelon-App den Entsperr-Handshake** gemacht hat. QZ löst das mit einer **„virtuellen Echelon“-Brücke**: QZ wirbt selbst mit dem Echelon-Dienst (`0BF669F0-…` in der Werbung, GATT wie oben), die echte Echelon-App verbindet sich mit QZ, und QZ **reicht die Befehle der App 1:1 ans Bike durch** und die Antworten des Bikes zurück. Sobald das Bike entsperrt ist und Trittfrequenz kommt, bietet QZ an, auf die normale (FTMS-)Brücke umzuschalten.

Für uns heißt das: Bei `F0 E0` dem Nutzer erklären, dass er das Bike einmal mit der Echelon-App entsperren muss, oder dieselbe Proxy-Lösung bauen (Aufwand mittel). Den Entsperr-Inhalt selbst kennt QZ nicht – er wird nur durchgereicht.

## Leistungsschätzung (Watt)

Tabelle: Zeile = Stufe 0…32, Spalte = Trittfrequenz 0, 10, 20 … 100 U/min. Zwischen den Spalten linear interpolieren; ab 100 U/min `W = RPM/100 × Wert(100)`.

| Stufe | 0 | 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 | 90 | 100 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 1.0 | 2.2 | 4.8 | 9.5 | 13.6 | 16.7 | 22.6 | 26.3 | 29.2 | 47.0 |
| 1 | 0 | 1.0 | 2.2 | 4.8 | 9.5 | 13.6 | 16.7 | 22.6 | 26.3 | 29.2 | 47.0 |
| 2 | 0 | 1.3 | 3.0 | 5.4 | 10.4 | 14.5 | 18.5 | 24.6 | 27.6 | 33.5 | 49.5 |
| 3 | 0 | 1.5 | 3.7 | 6.7 | 11.7 | 15.9 | 19.6 | 26.1 | 30.8 | 35.2 | 51.2 |
| 4 | 0 | 1.6 | 4.7 | 7.5 | 13.7 | 17.6 | 22.6 | 29.0 | 36.9 | 42.6 | 57.2 |
| 5 | 0 | 1.8 | 5.2 | 8.0 | 14.8 | 19.1 | 23.5 | 32.5 | 37.5 | 50.8 | 61.8 |
| 6 | 0 | 1.9 | 5.7 | 8.7 | 15.6 | 20.2 | 25.5 | 33.5 | 39.6 | 52.1 | 65.3 |
| 7 | 0 | 2.0 | 6.2 | 9.5 | 16.8 | 21.8 | 28.1 | 37.0 | 42.8 | 57.8 | 68.4 |
| 8 | 0 | 2.1 | 6.8 | 10.8 | 18.2 | 23.6 | 29.5 | 40.0 | 47.6 | 60.5 | 72.1 |
| 9 | 0 | 2.2 | 7.3 | 11.5 | 19.3 | 26.3 | 33.5 | 45.3 | 51.8 | 66.7 | 76.8 |
| 10 | 0 | 2.4 | 7.9 | 12.7 | 20.8 | 29.8 | 37.6 | 52.2 | 56.2 | 73.5 | 83.6 |
| 11 | 0 | 2.6 | 8.5 | 13.5 | 23.5 | 33.6 | 41.9 | 55.1 | 59.0 | 78.6 | 89.7 |
| 12 | 0 | 2.7 | 9.1 | 14.2 | 25.6 | 35.4 | 45.3 | 57.3 | 62.8 | 81.3 | 95.0 |
| 13 | 0 | 2.9 | 9.6 | 16.8 | 29.1 | 37.5 | 49.6 | 62.5 | 69.0 | 84.7 | 99.3 |
| 14 | 0 | 3.0 | 10.0 | 22.3 | 31.2 | 40.3 | 51.8 | 65.0 | 70.0 | 92.6 | 108.2 |
| 15 | 0 | 3.2 | 10.4 | 24.0 | 36.6 | 42.5 | 56.3 | 74.0 | 85.0 | 98.2 | 123.5 |
| 16 | 0 | 3.5 | 10.9 | 25.1 | 38.5 | 47.6 | 65.4 | 83.0 | 93.0 | 114.8 | 136.8 |
| 17 | 0 | 3.7 | 11.5 | 26.0 | 41.0 | 53.2 | 71.6 | 90.0 | 100.0 | 121.7 | 149.2 |
| 18 | 0 | 4.0 | 12.1 | 27.5 | 43.6 | 56.0 | 82.3 | 101.0 | 113.6 | 143.0 | 162.8 |
| 19 | 0 | 4.2 | 12.7 | 29.7 | 46.7 | 64.2 | 87.9 | 109.2 | 128.9 | 154.0 | 172.3 |
| 20 | 0 | 4.5 | 13.7 | 32.0 | 50.0 | 71.8 | 95.6 | 113.8 | 135.6 | 165.0 | 185.0 |
| 21 | 0 | 4.7 | 14.9 | 34.5 | 54.2 | 77.0 | 100.7 | 127.0 | 147.6 | 180.0 | 200.0 |
| 22 | 0 | 5.0 | 15.8 | 36.5 | 58.3 | 83.4 | 110.1 | 136.0 | 168.1 | 196.0 | 213.5 |
| 23 | 0 | 5.6 | 17.0 | 39.5 | 64.3 | 88.8 | 123.4 | 154.0 | 182.0 | 210.0 | 235.0 |
| 24 | 0 | 6.1 | 18.2 | 44.0 | 70.7 | 99.9 | 133.3 | 166.0 | 198.0 | 230.0 | 253.5 |
| 25 | 0 | 6.8 | 19.4 | 49.0 | 79.0 | 108.8 | 147.2 | 185.0 | 217.0 | 255.2 | 278.0 |
| 26 | 0 | 7.6 | 22.0 | 54.8 | 88.0 | 127.0 | 167.0 | 212.0 | 244.0 | 287.0 | 305.0 |
| 27 | 0 | 8.7 | 26.0 | 62.0 | 100.0 | 145.0 | 190.0 | 242.0 | 281.0 | 315.1 | 350.0 |
| 28 | 0 | 9.2 | 30.0 | 71.0 | 114.4 | 161.6 | 215.1 | 275.1 | 317.0 | 358.5 | 390.0 |
| 29 | 0 | 9.8 | 36.0 | 82.5 | 134.5 | 195.3 | 252.5 | 313.7 | 360.0 | 420.3 | 460.0 |
| 30 | 0 | 10.5 | 43.0 | 95.0 | 157.1 | 228.4 | 300.1 | 374.1 | 403.8 | 487.8 | 540.0 |
| 31 | 0 | 12.5 | 48.0 | 99.3 | 162.2 | 232.9 | 310.4 | 400.3 | 435.5 | 530.5 | 589.0 |
| 32 | 0 | 13.0 | 53.0 | 102.0 | 170.3 | 242.0 | 320.0 | 427.9 | 475.2 | 570.0 | 625.0 |

### Zweite Tabelle („mgarcea“, Nutzereinstellung)

Von einem Nutzer nachgemessen. Stufen 0–9 und die Spalten 0–40 U/min sind **identisch** mit der ersten Tabelle; ab Stufe 10 weichen nur die Spalten 50–100 ab (Interpolation und Regel ab 100 U/min wie oben):

| Stufe | 50 | 60 | 70 | 80 | 90 | 100 |
|---|---|---|---|---|---|---|
| 10 | 15.6 | 22.6 | 29.6 | 36.6 | 43.5 | 50.5 |
| 11 | 19.7 | 26.9 | 34.1 | 41.4 | 48.6 | 55.8 |
| 12 | 23.3 | 30.3 | 37.3 | 44.3 | 51.3 | 58.3 |
| 13 | 27.9 | 34.6 | 41.3 | 48.0 | 54.7 | 61.4 |
| 14 | 28.2 | 36.8 | 45.4 | 54.0 | 62.6 | 71.2 |
| 15 | 28.5 | 40.4 | 53.0 | 65.6 | 78.2 | 90.8 |
| 16 | 29.2 | 44.1 | 59.0 | 73.9 | 88.8 | 103.7 |
| 17 | 36.3 | 47.8 | 70.0 | 86.9 | 103.7 | 120.6 |
| 18 | 43.4 | 49.5 | 71.0 | 90.5 | 111.0 | 131.5 |
| 19 | 50.5 | 58.0 | 82.0 | 104.0 | 126.0 | 150.0 |
| 20 | 54.6 | 77.7 | 100.8 | 123.9 | 147.0 | 170.1 |
| 21 | 61.0 | 87.5 | 114.0 | 140.5 | 167.0 | 193.5 |
| 22 | 63.0 | 94.5 | 126.0 | 157.5 | 189.0 | 220.5 |
| 23 | 77.0 | 111.0 | 145.0 | 179.0 | 213.0 | 247.0 |
| 24 | 88.0 | 125.5 | 163.0 | 200.5 | 238.0 | 275.5 |
| 25 | 99.8 | 142.4 | 185.0 | 227.6 | 270.2 | 312.8 |
| 26 | 101.0 | 155.0 | 209.0 | 263.0 | 317.0 | 371.0 |
| 27 | 118.9 | 178.0 | 237.0 | 296.1 | 355.1 | 414.2 |
| 28 | 131.7 | 195.9 | 260.1 | 324.3 | 388.5 | 452.7 |
| 29 | 144.1 | 215.9 | 287.7 | 359.5 | 431.3 | 503.1 |
| 30 | 158.4 | 238.3 | 318.1 | 398.0 | 477.8 | 557.7 |
| 31 | 164.1 | 257.2 | 350.3 | 443.4 | 536.5 | 629.6 |
| 32 | 194.8 | 292.4 | 389.9 | 487.5 | 585.0 | 682.6 |

Ist ein externer Leistungsmesser gekoppelt, lernt QZ stattdessen eine eigene Tabelle (siehe `power-and-erg.md`).

**ERG:** Stufe `i` mit `W(i) ≤ Ziel ≤ W(i+1)` bei aktueller Trittfrequenz; bei RPM 0 → Stufe 1.

**Peloton-Umrechnung:** `P = 0.0097·s³ − 0.4972·s² + 10.126·s − 37.08` (min. 0).

## Quellen
- `src/devices/echelonconnectsport/echelonconnectsport.cpp` (`btinit`, `sendPoll`, `forceResistance`, `characteristicChanged`, `wattsFromResistance`, Bridge-Funktionen)
- `src/virtualdevices/virtualbike.cpp` (`relayEchelonPacket`, Echelon-Werbung)
- `src/devices/bluetooth.cpp` ~2369
