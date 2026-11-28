# Flywheel Home Bike / Life Fitness IC5 & IC8 (ICG) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

| Name | Bedingung | Variante |
|---|---|---|
| beginnt mit `Flywheel` | – | Flywheel (wie IC8) |
| `BIKE` + 2 Zeichen (genau 6 Zeichen, z. B. `BIKE 1`) | nur mit Nutzeroption „Life Fitness IC8“ oder „IC5“ | IC8 bzw. **IC5** |

`BIKE n` ist zu allgemein für eine automatische Erkennung; für uns: Nordic-UART-Dienst vorhanden **und** ein Live-Stream-Frame (unten) kommt an → ICG-Bike.

## GATT (Nordic UART)

| Rolle | UUID |
|---|---|
| Service | `6E400001-B5A3-F393-E0A9-E50E24DCCA9E` |
| Write | `6E400002-B5A3-F393-E0A9-E50E24DCCA9E` |
| Notify | `6E400003-B5A3-F393-E0A9-E50E24DCCA9E` |

## Rahmen

```
FF <L> <id> <daten…> <cs> 55
```
- `L` = Anzahl Bytes von `id` bis einschließlich `cs` (also Datenlänge + 2). `L = 0` ist ungültig.
- `cs` = **XOR** über `L`, `id` und alle Datenbytes (nachgerechnet an beiden Init-Paketen; QZ selbst prüft die Prüfsumme beim Empfang nicht).
- Ende `55`; anderes Endbyte → Frame verwerfen.
- Ein Frame kann über mehrere Notifications verteilt sein → Bytestrom mit Zustandsautomat lesen (sync `FF` → Länge → id → Daten → cs → `55`).

Nachrichten-IDs (Auszug): `02` Nutzerdaten setzen, `05` Telefonname setzen, **`0C` Live-Stream-Daten**, `0D` aggregierte Daten, `10` Trennen angefordert, `1D` Bremse muss kalibriert werden.

## Init

- **IC5:** `FF 10 05 55 6E 6B 6E 6F 77 6E 20 44 65 76 69 63 65 45 55` (Telefonname = ASCII „Unknown Device“), dann `FF 0C 02 00 2A 5B 02 00 E2 B8 01 4A 4A 26 55` (Nutzerdaten; Bedeutung der Felder unbekannt).
- **IC8 / Flywheel:** `F5 20 20 40 F6` (anderes Format, aus Mitschnitt).

Kein Polling; das Bike streamt selbst.

## Live-Stream (`id` = `0C`), Datenteil (gepackt, ohne Lücken)

| Offset | Größe | Inhalt | Kodierung |
|---|---|---|---|
| 0–1 | 2 | **Leistung** | **BE16**, W |
| 2–3 | 2 | FTP-Prozent | |
| 4 | 1 | Trainingszone | |
| 5 | 1 | Puls | (QZ nutzt ihn nicht) |
| 6–8 | 3 | Puls-% max, W/Puls, W/kg | |
| 9 | 1 | Trittfrequenz | U/min |
| 10–11 | 2 | Geschwindigkeit | **BE16** ÷10 km/h |
| 12 | 1 | Bremsstufe (Widerstand) | |
| 13 | 1 | Runde | |
| 14–17 | 4 | Rundenzeit | |
| 18–19 | 2 | Rundendistanz | |
| 20 | 1 | Runden gesamt | |
| 21–24 | 4 | Trainingszeit | |
| 25–26 | 2 | Distanz | |
| 27–28 | 2 | Kalorien | |

(Die 4-Byte- und übrigen 2-Byte-Felder nutzt QZ nicht; deren Byte-Reihenfolge ist daher unbestätigt.)

**Null-Filter:** QZ verwirft bis zu N aufeinanderfolgende Pakete, in denen RPM, Geschwindigkeit oder Leistung 0 ist (N = Nutzereinstellung), um Aussetzer zu glätten.

**Peloton-Stufe:** `0,8173 × Bremsstufe + 9,2712`.

## Widerstand

**Nicht setzbar** (QZ kennt keinen Befehl; Max-Stufe 15 nur intern).

## Bewertung

Nur lesen, echte Watt. Aufwand M (Bytestrom-Parser). IC5-Init-Werte stammen aus einem Mitschnitt.

## Quellen
- `src/devices/flywheelbike/flywheelbike.cpp`, `.h`
- `src/devices/bluetooth.cpp` ~2702
