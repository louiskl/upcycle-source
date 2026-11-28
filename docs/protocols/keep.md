# Keep (Keep Bike C1 / CC) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

Name beginnt mit `KEEP_BIKE_` oder `KEEP_CC_`.

## GATT

| Rolle | UUID |
|---|---|
| Service | `0x00FF` |
| Write | `0xFF02` |
| Notify | `0xFF01` |

QZ aktiviert für dieses Bike unter iOS die vollständige Characteristic-/Descriptor-Discovery.

Es gibt **zwei Protokollgenerationen**. QZ macht beim Start beides und schaltet um, sobald ein Paket des neuen Formats eintrifft.

## Alte Generation

### Init (nach CCCD `01 00`)

Die Init-Pakete enthalten ASCII-Zeichenketten, die wie Geräte-/Sitzungskennungen aussehen (vermutlich aus einem Mitschnitt eines bestimmten Geräts):

1. `01 4B F6 00 2E 35 36 64 61 34 32 61 64 64 30 36 63 39 39 38`
2. `01 45 01 35 31 30 39 35 31 39 34 64 00 36 62 33 21 C8`
3. `01 45 02 63 38 66 65 63 65 35 37 36 38 63 66 33 33 30`
4. `01 50 03 34`
5. `01 53 21 00 00`
6. `04 53 22 00 00 80` (3× hintereinander)
7. `01 53 2A 00 00`

**Offen:** ob diese Kennungen gerätespezifisch sind. Funktioniert laut QZ bei Nutzern, also offenbar nicht streng geprüft.

### Polling

Jede Sekunde: `01 53 23 00 00`.

### Telemetrie (20-Byte-Pakete)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 3–4 | Zeit (Konsole) | BE, Sekunden |
| 14 | Widerstandsstufe | uint8 |
| 16 | Trittfrequenz | uint8 |
| 17–18 | **Leistung** | uint16 **BE**, Watt |

Geschwindigkeit liefert das Bike nicht; QZ berechnet sie aus der Leistung.

### Widerstand

Nur relative Tasten bekannt: hoch `5B 02 F1 02 5D`, runter `5B 02 F1 03 5D`. QZ sendet beim Setzen nur **einen Schritt „hoch“** – also faktisch **nicht zuverlässig steuerbar**.

## Neue Generation (Protobuf-ähnlich)

### Rahmen

```
A5 A5 | seq (LE16) | len (LE16) | body (len Byte) | crc (LE16)
```
- `crc` = CRC-16/CCITT (Polynom `0x1021`, Startwert `0x0000`, ohne Reflexion) über **alles davor** inkl. `A5 A5`.
- `seq`: QZ startet bei `0x00A0` und erhöht pro Befehl um `0x0100`.
- **Body (gesendet):** `32 16 EF 23 55` + Nachrichtentyp (1 Byte: `03` wenn Payload mit `02 B5 31 30 36 2F 34` beginnt, sonst `01`) + Session-ID (LE32, QZ nimmt die unteren 32 Bit der aktuellen Zeit in ms) + `00 00` + Payload.
- **Body (empfangen):** beginnt mit `EF 23 32 16 55 …`, Payload ab Body-Offset 12.

### Init-Reihenfolge (direkt im Anschluss an die alte Init, ohne auf eine Antwort zu warten)

Die alte und die neue Init laufen **immer beide** nacheinander. Jeder Schreibvorgang wartet nur auf die Write-Bestätigung (Write with response), nicht auf eine Antwort des Bikes.

1. Alte Init 1–5, dann `04 53 22 00 00 80` **dreimal**, dann alte Init 7.
2. Neue Session anlegen: Session-ID = untere 32 Bit der Uhrzeit in ms; `seq` = `0x00A0`.
3. Neue Frames in dieser Reihenfolge (jeweils `seq += 0x0100`):
   1. Geräte-ID
   2. Auth
   3. Modus
   4. Status
4. Erst wenn ein gültiger `A5 A5`-Frame (Länge und CRC stimmen) eintrifft, gilt das Bike als „neue Generation“: ab dann Polling und Widerstand nur noch im neuen Format. Vorher wird im alten Format gepollt.

### Payloads (Pfad-artige ASCII-Kennungen wie `106/7`)

| Zweck | Payload (hex) | ASCII-Anteil |
|---|---|---|
| Geräte-ID | `01 B3 31 2F 31 FF 61 34 63 36 64 32 34 38 35 35 66 62 39 30 37 63 00` | `1/1`, dann `a4c6d24855fb907c` + Nullbyte |
| Auth | `04 61 00 55 31 30 36 2F 33 FF 0A 18 35 39 66 39 35 32 63 32 31 63 66 33 64 31 30 39 30 64 36 61 38 37 63 33 12 10 66 64 32 65 35 30 31 65 36 65 35 64 64 36 32 30` | `106/3`; Feld 1 (Länge 24) = `59f952c21cf3d1090d6a87c3`, Feld 2 (Länge 16) = `fd2e501e6e5dd620` |
| Modus | `04 61 00 55 31 30 36 2F 36` | `106/6` |
| Status | `04 61 00 55 31 30 36 2F 34` | `106/4` |
| Messwerte abfragen (jede Sekunde) | `01 B5 31 30 36 2F 37` | `106/7` |
| Widerstand setzen | `01 B5 31 30 36 2F 37 FF` + Varint-Feld: Schlüssel `0x20` (Feld 4), Wert **Stufe × 1000** als Varint | |

Die Auth-Payload ist nach dem `FF` selbst Protobuf: `0A 18` = Feld 1, Länge 24; `12 10` = Feld 2, Länge 16. Alle Werte sind fest (aus einem Mitschnitt), QZ leitet sie nicht vom Gerät ab. **Offen:** ob sie bei jedem Keep-Bike angenommen werden; laut QZ-Nutzern offenbar ja. Widerstand wird vor dem Senden auf 1…36 geklemmt.

### Antworten

Gültigkeit eines empfangenen Frames: beginnt mit `A5 A5`, Gesamtlänge = Body-Länge + 8, CRC über alles außer den letzten 2 Bytes stimmt.

- **Messwerte:** Body beginnt mit **6** Bytes `EF 23 32 16 55 45`, Body mindestens 20 Byte; Payload (ab Body-Offset 12) beginnt `01 B5 31 30 36 2F 37 FF`, danach Protobuf-Varint-Felder (nur Wire-Type 0):
  Feld 1 = Zeitstempel (≠ 0 = gültig), 2 = Zeit (s), 5 = Widerstand, 6 = Trittfrequenz, **7 = Leistung (W)**, 8 = Status.
- **Widerstand:** Body beginnt mit `EF 23 32 16 55` (5 Bytes), Body mindestens 19 Byte; Payload beginnt mit `01|02|04 B5 31 30 36 2F 34 FF`, Feld 1 = Stufe (direkt, nicht ×1000).
- Ein Wire-Type ≠ 0 im Protobuf-Teil macht das ganze Paket ungültig. Messwerte mit Feld 1 = 0 werden verworfen. Widerstand 0 in den Messwerten wird ignoriert.

Widerstand **1–36**, in der neuen Generation **setzbar**.

## Bewertung für uns

Echte Leistung: ja. Widerstand: nur neue Generation. Aufwand mittel–hoch (Auth-Werte aus Mitschnitt, unklar ob überall gültig). Erst nach Gerätetest priorisieren.

## Quellen
- `src/devices/keepbike/keepbike.cpp` (`btinit`, `btinitNewProtocol`, `buildNewProtocolFrame`, `newProtocolCrc`, `parseNewProtocolMetricsFrame`, `characteristicChanged`)
- `src/devices/bluetooth.cpp` ~2879
