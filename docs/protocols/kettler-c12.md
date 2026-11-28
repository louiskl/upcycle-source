# Kettler Ergo C12 – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten. Die QZ-Implementierung stammt laut eigener Angabe aus einem Bluetooth-Mitschnitt der App Kinomap.

## Erkennung

Name beginnt (Großschreibung egal) mit `ERGO C12` oder `KETTLER C12`.

## GATT

Herstellerdienst (erster gefundener):
1. `8CE5CC01-0A4D-11E9-AB14-D663BD873D93`
2. `638AF000-7BDE-3E25-FFC5-9DE9B2A0197A`
3. sonst der erste Dienst, der keine 16-Bit-Standard-UUID ist.

Characteristics (Basis `638A10xx-7BDE-3E25-FFC5-9DE9B2A0197A`):

| `xx` | Inhalt |
|---|---|
| `0E` | **Steuerung (Write)**; fehlt sie, die erste beschreibbare Characteristic des Dienstes |
| `1105` (`638A1105-…`) | Handshake (QZ nutzt sie nicht) |
| `01` | Widerstand (LE16) |
| `02` | Trittfrequenz (QZ wertet nicht aus) |
| `03` | Leistung (LE16, W) |
| `04` | Geschwindigkeit (LE16 ÷10 km/h) |
| `05`, `0A` | Widerstand (LE16, nur wenn ≤ 250) |
| `08` | Distanz (LE32 ÷1000 km) |

Zusätzlich, falls vorhanden: Standard **Cycling Power** `0x1818` / `0x2A63` (siehe `cps.md`) und **CSC** `0x1816` / `0x2A5B` (siehe `csc.md`) – daraus kommen Leistung und **Trittfrequenz**.

Auf allen Characteristics mit Notify CCCD `01 00`, mit Indicate `02 00`.

Leistungsquelle: Kam in den letzten 3 s ein CPS-Paket, gilt dessen Wert; sonst der Herstellerwert (`…1003`).

## Init (alles auf die Steuer-Characteristic, ohne auf Antwort zu warten)

1. `00 05 01 00 00 00 00 00 00 00 00 00`
2. `00 00 01 00 00 00 00 00 00 00 04 00 00`
3. `25 00`, `25 01`, `25 02`, `25 03`, `25 04`, `25 05 02 00`
4. `00 00 01 00 00 00 00 00 00 00 01 00 02`
5. `00 00 01 00 00 00 00 00 00 00 16 00 00`

Kein Polling (das Bike streamt nach dem Abonnieren; zusätzliche Abfragen können es laut QZ in einen anderen Modus bringen).

## Ziel-Leistung (Ergometer, ERG)

```
81 <seq> 00 06 84 12 01 0C <W LE16>
```
- `seq` startet bei `04` und steigt je Befehl um 1 (mod 256).
- W auf 0…250 begrenzt.
- Das Gerät ist ein **Ergometer**: QZ behandelt auch „Widerstand setzen“ als Ziel-Watt (Stufe = Watt, max. 250).

## Bewertung

Echte Watt, ERG setzbar, Kadenz über CSC/CPS. Aufwand M. **Offen:** Bedeutung der Init-Bytes; ob `seq` geprüft wird.

## Quellen
- `src/devices/kettlerc12bike/kettlerc12bike.cpp`, `.h`
- `src/devices/bluetooth.cpp` ~2122
