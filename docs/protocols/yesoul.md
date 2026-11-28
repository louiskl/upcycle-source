# Yesoul – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

Yesoul hat zwei Welten:

| Variante | BLE-Name | Protokoll |
|---|---|---|
| Neuere Modelle | `YS_C1_…` (C1H), `YS_G1_…` (S3), `YS_M1P_…` (M1), `YS_G1MPLUS…`, `YS_G1MMAX…`, `YS_A…` (A1/A6), `YSV1…`, `YSV` + 9 Zeichen | **Standard-FTMS** → `ftms.md` |
| Ältere Modelle (S3 u. a.) | genau mit `YESOUL` beginnend, oder `YS_G1M_…` | **proprietär**, unten |

QZ-Sonderfall: Hat ein Gerät namens exakt `YESOUL` keinen proprietären Dienst, aber FTMS, wird es als FTMS behandelt.

## Proprietäres Protokoll

### GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF1` |
| Notify | `0xFFF4` |

### Init

1. Nach Service-Discovery einmal schreiben: `F5 20 20 40 F6`
2. CCCD von `0xFFF4` auf `01 00`.

Danach sendet das Bike von selbst. **Kein Polling, kein Keep-alive** nötig (QZ schreibt nach der Init nichts mehr).

### Telemetrie (Notify, nur Pakete mit 12 Byte)

| Offset | Länge | Inhalt | Kodierung |
|---|---|---|---|
| 2–3 | 2 | Distanz | uint16 **Big Endian**, ÷100 → km (QZ nutzt den Wert nur fürs Log) |
| 4 | 1 | Widerstandsstufe | uint8 |
| 6 | 1 | Trittfrequenz | uint8, U/min |
| 7–8 | 2 | **Leistung** | uint16 **Big Endian**, Watt (echter Wert vom Bike) |

Weitere Bytes: unbekannt.

- Watt werden auf 0 gesetzt, wenn Trittfrequenz 0 ist.
- Geschwindigkeit liefert das Bike nicht: QZ rechnet `km/h = 0.37497622 × RPM` (oder aus Leistung, siehe `power-and-erg.md`).
- Distanz integriert QZ selbst aus der Geschwindigkeit.

### Widerstand setzen

**Nicht möglich.** QZ kennt keinen Schreibbefehl, der Drehknopf am Bike regelt. (Maximal 15 Stufen angenommen.)
→ Für uns: Anzeige + Brücke zu Zwift/MyWhoosh ja, ERG/Steigung nein. Im FTMS-Peripheral dann keine Steuerung anbieten oder Steuerbefehle mit „Erfolg“ quittieren und ignorieren.

### Peloton-Umrechnung (nur Info)
Standard: `Stufe × 0.88`; alternative Formel `1.1099 × Stufe − 20.769`.

### Quellen
- `src/devices/yesoulbike/yesoulbike.cpp` (`btinit`, `characteristicChanged`, `serviceScanDone`)
- `src/devices/bluetooth.cpp` ~2544 (proprietär), ~1916 ff. (FTMS-Namensliste)
