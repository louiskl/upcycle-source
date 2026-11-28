# MCF – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `MCF-`.

## GATT (Nordic UART)

| Rolle | UUID |
|---|---|
| Service | `6E400001-B5A3-F393-E0A9-E50E24DCCA9E` |
| Write | `6E400002-B5A3-F393-E0A9-E50E24DCCA9E` |
| Notify | `6E400003-B5A3-F393-E0A9-E50E24DCCA9E` |

## Rahmen (immer 20 Byte)

```
F9 <cmd> <len> <daten: len Bytes> <sum> 00 … (auf 20 Byte mit 00 auffüllen)
```
`sum` = Summe von `F9` bis zum letzten Datenbyte, mod 256 (an allen Init-Paketen nachgerechnet).

## Init

Reihenfolge (`I1`…`I6` siehe unten): I1, I2, I3, I1, I1, I4, I5, I6, I5 – je bis 300 ms auf ein Notify warten.

| | Bytes (ohne Füll-Nullen am Ende) |
|---|---|
| I1 | `F9 D0 00 C9` |
| I2 | `F9 D1 05 01 00 00 00 00 D0` |
| I3 | `F9 D3 0D 01 00 00 34 01 00 63 00 B7 00 00 00 00 29` |
| I4 | `F9 D4 0F 00 00 00 00 00 00 00 00 00 00 00 00 00 1F 0F 0A` |
| I5 | `F9 D5 0D 00 00 00 00 00 00 00 00 00 00 00 00 00 DB` |
| I6 | `F9 D5 0D 01 00 00 00 00 00 00 00 00 00 00 00 00 DC` |

Bedeutung unbekannt (aus Mitschnitt); `D5 … 01` = vermutlich „Start/Live-Daten an“.

## Polling

Takt 300 ms, bei **jedem** Tick I6 (`F9 D5 0D 01 … DC`).

## Telemetrie (20 Byte, Byte 1 = Typ)

Typ `E5`:

| Offset | Inhalt | Kodierung |
|---|---|---|
| 9–10 | **Leistung** | BE16, W |
| 11–12 | Geschwindigkeit | BE16 ÷10 km/h |
| 13 | Widerstandsstufe | uint8 |
| 15 | Trittfrequenz | uint8 |

Typen `E6`, `E7` werden ignoriert. Kein Puls.

## Widerstand

**Nicht setzbar** – QZ hat keinen Befehl (Aufruf auskommentiert). Max-Stufe 14.

Watt-Modell (nur für ERG-Rechnung, wie Domyos): `W = (10,39 + 1,45·(Stufe−1)) · e^(0,028·RPM)`. Peloton = Stufe × 100/14.

## Bewertung

Nur lesen, echte Watt. Aufwand S.

## Quellen
- `src/devices/mcfbike/mcfbike.cpp`
- `src/devices/bluetooth.cpp` ~2721
