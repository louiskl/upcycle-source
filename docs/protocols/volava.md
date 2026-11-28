# Volava (XQ…) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, Protokollanalyse (QZ-Treiber aus einem Mitschnitt).

## Erkennung

Name beginnt (Großschreibung egal) mit `XQ` und ist **genau 12 Zeichen** lang.

## GATT

| Rolle | UUID |
|---|---|
| Service | `00010203-0405-0607-0809-0A0B0C0D1910` |
| Notify | `00010203-0405-0607-0809-0A0B0C0D2B10` |
| Write | `00010203-0405-0607-0809-0A0B0C0D2B11` |

(UUID-Schema eines Telink-Funkmoduls.)

## Rahmen

```
AA <Gesamtlänge> <daten…> <sum>
```
`sum` = Summe aller vorherigen Bytes mod 256 (an beiden Befehlen nachgerechnet).

## Init

1. Nutzerprofil: `AA 0F 8A 03 01 05 02 09 06 20 50 30 80 20 9D` (Werte aus dem Mitschnitt; QZ vermutet „männlich, ~32 J., 80 kg“, Felder nicht entschlüsselt)
2. 200 ms warten
3. Start: `AA 06 80 E1 00 11`

Kein Polling.

## Telemetrie (≥ 16 Byte, Byte 0 = `AA`, Byte 2 = `00`, Byte 3 = `80`)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 6–7 | **Leistung** | **BE16**, W |
| 11 | Trittfrequenz | uint8 |
| 14 | Widerstandsstufe | uint8 |

Geschwindigkeit = `0,38 × RPM` km/h. Kein Puls.

## Widerstand

**Nicht setzbar** (kein Befehl bekannt).

## Bewertung

Nur lesen, echte Watt. Aufwand S. Seltenes Gerät.

## Quellen
- `src/devices/volavabike/volavabike.cpp`
- `src/devices/bluetooth.cpp` ~2395
