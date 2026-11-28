# Skandika Wiri / X-2000 / Morpheus (BFCP…, HT…) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

Verwandt mit `sportsplus.md` (gleiche `40 00 9A …`-Init und `20 01 <Stufe>`-Poll-Familie, „Delightech“-Protokoll).

## Erkennung

| Name | Variante |
|---|---|
| beginnt mit `BFCP` | Standard |
| `HT…` mit 11 Zeichen (z. B. `HT211212095`, Skandika X-2000 Foldaway) | Standard, mit Option „X-2000-Protokoll“ → **X-2000** |
| `HT…` mit 12 Zeichen (z. B. Skandika Morpheus) | Standard (Delightech) |

Achtung: `HT` + 10 Zeichen ist Sportsplus (`sportsplus.md`). Ob ein 11-stelliges HT-Gerät X-2000 spricht, entscheidet in QZ nur die Option; Unterscheidungsmerkmal im Betrieb: X-2000 schickt Stufen-Pakete mit **6**, Standard mit **5** Byte, und die Typ-Bytes unterscheiden sich (`20/30` statt `00/10`).

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF2` |
| Notify | `0xFFF1` |

## Init

- Standard: `40 00 9A 24 FE` (1×)
- X-2000: `40 00 9A 38 12` (2×)

## Polling = Widerstand

Takt **300 ms**; jeder dritte Tick (≈ 1 s) bleibt leer, sonst:
```
20 01 <Stufe> 00 <cs>
```
- `Stufe` = gewünschte Stufe 1–32 (0 → 1), `cs` = Summe der Bytes 0–3 mod 256 (= `21 + Stufe`).
- Kein eigener Widerstandsbefehl; die Stufe fährt mit jedem Poll mit. Das Bike übernimmt sie teils langsam; QZ zeigt daher die angeforderte Stufe an.

## Telemetrie

**Zahlen sind BCD**: Ein Byte `0x45` bedeutet 45 (Hex-Ziffern als Dezimalziffern lesen). Zwei Bytes = Hunderter + Rest.

| Paket | Bedingung | Inhalt |
|---|---|---|
| Stufe | Standard: Länge 5; X-2000: Länge 6 | Byte 2 = Stufe (nur wenn < 33) |
| Geschwindigkeit | Länge 12, Byte 1 = `00` (X-2000: `20`) | BCD(2)·100 + BCD(3), ÷10 → km/h |
| Trittfrequenz | Länge 12, Byte 1 = `10` (X-2000: `30`) | BCD(2)·100 + BCD(3) U/min |
| alle 12-Byte | – | Byte 8 = Puls; Kalorien BCD(6)·100 + BCD(7); **Leistung BCD(9)·100 + BCD(10)** W |

Andere Längen ignorieren. Stufe < 1 → 1.

**X-2000:** keine Leistung im Paket; QZ schätzt aus dem Puls. Für uns: Stufe/RPM-Schätzung (keine Tabelle in QZ).

## Bewertung

Widerstand 1–32 über den Poll setzbar. Echte Watt (außer X-2000). Aufwand M; mit `sportsplus.md` in einem Treiber kombinierbar (Unterschiede: Init-Bytes, Typ-Bytes, BCD).

## Quellen
- `src/devices/skandikawiribike/skandikawiribike.cpp`
- `src/devices/bluetooth.cpp` ~2903
