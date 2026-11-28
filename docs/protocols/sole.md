# Sole (LCB, LCR, R92) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `LCB`, `LCR` oder `R92`. `R92` hat eine eigene Init-/Poll-Variante.

Fehlt der Sole-Dienst, das Gerät hat aber FTMS (`0x1826`), behandelt QZ es künftig als FTMS-Bike (siehe `ftms.md`).

## GATT (Microchip-UART, wie Domyos alt)

| Rolle | UUID |
|---|---|
| Service | `49535343-FE7D-4AE5-8FA9-9FAFD205E455` |
| Write | `49535343-8841-43F4-A8D4-ECBE34729BB3` |
| Notify | `49535343-1E4D-4BD9-BA61-23C647249616` |

CCCD auf `01 00`, dann Init.

## Rahmen

```
5B <len> <daten…> 5D
```
`len` = Anzahl der Datenbytes zwischen `len` und `5D`. Keine Prüfsumme. `4F 4B` = ASCII „OK“ (Quittung).

## Init

Jeder Befehl: schreiben, dann bis zu 300 ms auf ein Notify warten.

**LCB/LCR:**
1. `5B 01 F0 5D`
2. `5B 02 03 01 5D`
3. `5B 06 07 01 23 00 9B 43 5D`
4. `5B 03 08 10 01 5D`
5. `5B 05 04 00 00 00 00 5D`
6. `5B 02 02 02 5D` (3×)
7. `5B 02 03 04 5D`

**R92:**
`5B 01 F0 5D` (2×), `5B 04 00 13 4F 4B 5D`, `5B 02 03 01 5D`, `5B 04 00 14 4F 4B 5D`, `5B 02 03 01 5D`, `5B 04 00 14 4F 4B 5D` (2×), `5B 06 07 01 23 00 9B 43 5D`, `5B 03 08 10 01 5D`, `5B 05 04 00 00 00 00 5D`, `5B 02 02 02 5D`, `5B 04 00 09 4F 4B 5D`, `5B 04 00 10 4F 4B 5D`.

## Polling

Takt 300 ms; jeder dritte Tick (≈ 1 s) bleibt leer, sonst reihum eine Quittung:

| | LCB/LCR | R92 |
|---|---|---|
| 1 | `5B 04 00 10 4F 4B 5D` | `5B 04 00 10 4F 4B 5D` |
| 2 | `5B 04 00 06 4F 4B 5D` | `5B 04 00 06 4F 4B 5D` |
| 3 | `5B 04 00 13 4F 4B 5D` | `5B 04 00 14 4F 4B 5D` |

## Telemetrie

**Widerstand (5 Byte):** `5B 02 13 <Stufe> 5D` – Stufe nur übernehmen, wenn > 0.

**Messwerte (≥ 20 Byte, Byte 1 = `13`):** alle 16-Bit-Werte **Big Endian**.

| Offset | Inhalt | Umrechnung |
|---|---|---|
| 3–4 | Fahrzeit | Sekunden |
| 7–8 | Distanz | ÷100; Einheit **Meilen** (Konsole sendet immer Meilen) |
| 10 | Trittfrequenz | U/min |
| 11–12 | Geschwindigkeit | ÷100, **mph** |
| 13–14 | **Leistung** | Watt (echt) |

Hinweis: QZ rechnet Meilen nur in km um, wenn der Nutzer die Option „Sole miles“ setzt; sonst nimmt es die Zahl unverändert als km. Für uns: immer × 1,60934.

## Widerstand

Bereich 1–40. Bekannt sind nur Tasten: hoch `5B 02 F1 02 5D`, runter `5B 02 F1 03 5D`. QZ sendet beim Setzen **nur einen Schritt „hoch“** (gleich wie Keep alt) → **nicht zuverlässig steuerbar**. Möglich wäre: Schritte hoch/runter senden, bis die gemeldete Stufe (`5B 02 13 …`) stimmt – von QZ nicht umgesetzt, beim Gerätetest prüfen.

**Peloton-Umrechnung:** `P = 0,0097·s³ − 0,4972·s² + 10,126·s − 37,08` (min. 0).

## Bewertung

Echte Leistung: ja. Widerstand: nur Schritt-Tasten. Aufwand M.

## Quellen
- `src/devices/solebike/solebike.cpp`
- `src/devices/bluetooth.cpp` ~2890
