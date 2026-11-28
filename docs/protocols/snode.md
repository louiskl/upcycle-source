# Snode (und baugleiche FTMS-Bikes mit `TF-`/`FS-`-Namen) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

- `TF-…` (aber nicht `TF-T…`, das ist ein Laufband), solange die Option „Horizon-Laufband als FTMS erzwingen“ aus ist
- `FS-…` + Option „Snode bike“

## Protokoll: minimales FTMS

| Rolle | UUID |
|---|---|
| Service | `0x1826` |
| Notify | `0x2AD2` Indoor Bike Data |
| Write | `0x2AD9` Control Point |

- Nur CCCD von `0x2AD2` auf `01 00`. **Kein Request Control, kein Start**, kein Polling.
- Telemetrie: Standard-FTMS-Parsing (`ftms.md`), Trittfrequenz ÷2, Geschwindigkeit ÷100, **echte Leistung** vorhanden.
- QZ überschreibt die gemeldete Widerstandsstufe mit der Schwinn-Rückrechnung aus Leistung und Trittfrequenz (`schwinn.md`).

## Steuerung

QZ schreibt **nichts aktiv**. Wenn Zwift/MyWhoosh über QZs virtuelles FTMS steuert, **reicht QZ deren Control-Point-Befehle unverändert durch**, mit einer Ausnahme:
- `11` (Simulationsparameter) mit **negativer Steigung** → Steigung auf `00 00` setzen (Bike kommt mit Gefälle nicht klar).

Ob ERG (`05`) am Bike wirkt, ist in QZ nicht dokumentiert (wird nur durchgereicht) → **unbekannt**, beim Gerätetest prüfen.

## Bewertung

Sehr geringer Aufwand, sobald unser generischer FTMS-Treiber steht: Snode = FTMS-Treiber mit „kein Request Control“ + „negative Steigung auf 0“.

## Quellen
- `src/devices/snodebike/snodebike.cpp` (`stateChanged`, `ftmsCharacteristicChanged`, `characteristicChanged`)
- `src/devices/bluetooth.cpp` ~2942
