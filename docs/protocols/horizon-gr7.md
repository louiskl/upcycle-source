# Horizon GR7 (JFIC…) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `JFIC`.

## GATT – zwei Firmware-Varianten

QZ abonniert auf allen Diensten jede Notify/Indicate-Characteristic und sucht dann:

| Variante | Daten | Schreiben |
|---|---|---|
| **mit FTMS** | Indoor Bike Data `0x2AD2` (Standard, siehe `ftms.md`) | Control Point `0x2AD9` |
| **ohne FTMS** | herstellereigen `0xFFF4` | `0xFFF3` |

Gibt es `0x2AD9`, wird **nur** über FTMS geschrieben; sonst über `0xFFF3`.

## Init

- Mit FTMS: keine (QZ sendet weder Request Control noch Start).
- Ohne FTMS: einmal `55 AA 00 00 02 16 00 00 00 00 0D 0A` auf `0xFFF3`.

Kein Polling.

## Telemetrie

**Mit FTMS:** Standard-`0x2AD2` (Geschwindigkeit, RPM ÷2, Widerstand, Leistung, Puls …).

**Ohne FTMS (`0xFFF4`, genau 13 Byte):**

| Offset | Inhalt |
|---|---|
| 11 | Trittfrequenz |
| 12 | Widerstandsstufe |

Keine Leistung → QZ schätzt aus Puls; Geschwindigkeit = RPM × Nutzerfaktor. Für uns: Schätzung über Stufe/RPM (kein Modell in QZ).

## Widerstand setzen

Immer als **FTMS-Simulation**, auch ohne FTMS-Dienst (dann eben auf `0xFFF3`):
```
11 00 00 <Stufe × 100 LE16> 00 00
```
d. h. Wind 0, „Steigung“ = Stufe in ganzen Prozent, Crr 0, Cw 0. Stufe 1–12.

Steuert Zwift über QZ, reicht QZ die FTMS-Control-Point-Befehle **unverändert** an `0x2AD9` durch und sendet selbst nichts.

## Bewertung

Mit FTMS wie ein FTMS-Bike (generischer Treiber + Namensquirk „kein Request Control“). Ohne FTMS nur RPM/Stufe. Aufwand S–M. **Offen:** ob das Bike den Simulationsbefehl ohne vorheriges `00` (Request Control) annimmt – QZ sendet keins.

## Quellen
- `src/devices/horizongr7bike/horizongr7bike.cpp`
- `src/devices/bluetooth.cpp` ~2094
