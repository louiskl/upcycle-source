# Nautilus Bike (B616, B628, U626 …) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `NAUTILUS B`.

## GATT

Drei mögliche Dienste, in dieser Reihenfolge suchen:

| Service | Modell laut QZ |
|---|---|
| `B1F93401-D4BD-4839-B7D7-B7434E9656CC` | Standard (B628 u. a.) |
| `F755C9CF-E1FC-4ECD-8D90-F2D7EBF56B81` | **B616** |
| `44F8D44F-7E03-4BAF-9CC1-BD5A9C7A076B` | weitere |

In allen Fällen dieselben Characteristics:

| Rolle | UUID |
|---|---|
| Write | `1717B3C0-9803-11E3-90E1-0002A5D5C51B` |
| Notify 1 | `A46A4A80-9803-11E3-8F3C-0002A5D5C51B` |
| Notify 2 | `6BE8F580-9803-11E3-AB03-0002A5D5C51B` |

Auf beiden Notify CCCD `01 00`.

## Init / Start

Einmal `07 01 D3 00 1F 05 01` (auch erneut beim Start-Befehl). Danach **kein Polling** – das Bike sendet selbst.

## Telemetrie

**20-Byte-Paket:** Byte 16 = Puls (0 = keiner), Byte 18 = Widerstandsstufe.

**14-Byte-Paket:**

| Offset | Inhalt | Kodierung |
|---|---|---|
| 1 | Trittfrequenz | uint8 |
| 3–4 | Geschwindigkeit | **LE16** ÷100 |
| 6–7 | **Leistung** | **LE16** ÷100 → W |
| 12–13 | Distanz | BE16 ÷10 (in QZ nicht genutzt) |

Andere Längen ignorieren.

**Geschwindigkeitseinheit:** B628 und andere senden immer **mph** (× 1,60934). B616 sendet km/h, außer die Konsole steht auf Meilen.

## Widerstand

**Kein Befehl bekannt** – QZ setzt den Widerstand nicht (Stufe nur gelesen). Max-Stufe 25.

## Watt-Modell (Nautilus U626, für ERG-Rechnungen)

`C` = Trittfrequenz (5-s-Mittel), `R` = Stufe:
```
W = 12,1686 + 0,12260·C − 0,39241·R + 0,0046478·C² + 0,34516·C·R − 0,0103199·R²
```
(Nur relevant, wenn das Bike keine Leistung schickt; das 14-Byte-Paket liefert echte Watt.)

## Bewertung

Nur lesen, echte Watt. Aufwand S.

## Quellen
- `src/devices/nautilusbike/nautilusbike.cpp`
- `src/devices/bluetooth.cpp` ~1319
