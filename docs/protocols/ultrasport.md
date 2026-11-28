# Ultrasport X-Bike – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `X-BIKE`.

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write **und** Notify | `0xFFF6` (dieselbe Characteristic) |

CCCD `01 00` auf `0xFFF6`.

## Init

`A` = `FF FD 03 00 EC`, `B` = `FF AA EC`. Reihenfolge: `A`, `B`, `A` × 7, `B`. Nach jedem Befehl bis 300 ms auf ein Notify warten.

## Polling

Takt 300 ms; etwa **einmal pro Sekunde** `FF FD 03 00 EC`.

## Telemetrie (genau 18 Byte, sonst ignorieren)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 5–6 | **Leistung** | BE16, W |
| 9 | Puls | uint8, 0 = keiner |
| 10 | Trittfrequenz (?) | uint8 – in QZ **auskommentiert**, also unbestätigt |

Geschwindigkeit liefert QZ nur aus der Leistung (Physikmodell). Ein Geschwindigkeits-/Distanzfeld ist in QZ angelegt, aber nicht aktiv.

**Trittfrequenz:** QZ liest sie aus diesem Paket **nicht**; ohne externen Sensor bleibt sie 0 – und damit gilt bei QZ auch die Leistung als 0 (Watt = 0 bei RPM = 0). Für uns: Byte 10 als Trittfrequenz testen.

## Widerstand

**Nicht setzbar** (QZ hat keinen Befehl; Max-Stufe 40 nur als Rechengröße). Peloton-Umrechnung wie bei Sole.

## Bewertung

Nur lesen, echte Watt. Aufwand S, aber RPM-Quelle unbestätigt → erst nach Gerätetest.

## Quellen
- `src/devices/ultrasportbike/ultrasportbike.cpp`
- `src/devices/bluetooth.cpp` ~2867
