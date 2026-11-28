# Lifespan (Bike) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

Name beginnt mit `LIFESPAN`. **Derselbe Name wird für Lifespan-Laufbänder (Walking Pads) benutzt**; QZ unterscheidet nur über eine Nutzereinstellung („Lifespan bike“). Für uns: Nutzer beim ersten Verbinden wählen lassen.

### Bike oder Laufband ohne Nutzerwahl? (Vorschlag, nicht aus QZ)

QZ kennt kein automatisches Merkmal. Unterschiede, die QZ-Treiber nutzen:

| | Bike | Laufband |
|---|---|---|
| Abfragen | `A1 91/81/8A/86/87/85/89/82/84` | `A1 82/85/87/89/88` |
| Typisch | `A1 8A` → Trittfrequenz, `A1 84` → Leistung, `A1 91` → Stufe | `A1 88` → Schritte (BE16), Steuerbefehle `D0` (Tempo), `E1` Start, `E0` Stopp |

Gleicher Dienst, gleiche Init (`02 00 00 00 00`), gleicher Name – die Abfragen überschneiden sich (`82/85/87/89`). Heuristik: einige Sekunden beide Sätze abfragen; antwortet das Gerät auf `A1 8A`/`A1 84` mit Werten ≠ 0, während `A1 88` (Schritte) bei 0 bleibt → Bike. Funktioniert nur, wenn der Nutzer schon tritt bzw. läuft; vorher den Nutzer fragen. **Unbekannt**, ob ein Laufband auf `A1 8A` überhaupt antwortet. Nie `D0`/`E1` an ein unbekanntes Gerät senden (das Laufband würde anlaufen).

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF2` (ohne Antwort schreiben, falls die Characteristic das anbietet) |
| Notify | `0xFFF1` |

## Init

Nach CCCD `01 00`: einmal `02 00 00 00 00`.

## Polling: Frage-Antwort im Rundlauf

Alle **500 ms** wird **eine** Abfrage gesendet, reihum:

| # | Befehl | Antwort-Auswertung |
|---|---|---|
| 1 | `A1 91 00 00 00` | Status: Byte 2 = Widerstandsstufe |
| 2 | `A1 81 00 00 00` | unbekannt (ignoriert) |
| 3 | `A1 8A 00 00 00` | Trittfrequenz: Byte 3 |
| 4 | `A1 86 00 00 00` | unbekannt (ignoriert) |
| 5 | `A1 87 00 00 00` | Kalorien: Byte 2–3 BE |
| 6 | `A1 85 00 00 00` | Distanz: Byte 2–3 BE ÷10 |
| 7 | `A1 89 00 00 00` | Zeit (ignoriert) |
| 8 | `A1 82 00 00 00` | Geschwindigkeit: Byte 2 = ganze km/h, Byte 3 = Hundertstel |
| 9 | `A1 84 00 00 00` | Leistungs-Rohwert: Byte 2–3 BE |

### Antwortformat (was QZ wirklich prüft)

- QZ ordnet **jede** Notification der zuletzt gesendeten Frage zu und setzt danach „keine offene Frage“. Eine zweite Notification ohne neue Frage wird ignoriert.
- Nach dem Senden wartet QZ bis zu **300 ms** auf die Antwort, dann geht es im 500-ms-Takt weiter (eine verlorene Antwort wird nicht nachgefragt).
- **Länge:** QZ verlangt nur eine Mindestlänge – Status ≥ 3 Byte, alle anderen ≥ 4 Byte; kürzere Antworten ergeben 0. Eine feste Länge prüft QZ nicht. Vermutlich ist die Antwort wie die Frage **5 Byte** lang.
- **Byte 0/1:** QZ wertet sie **nicht** aus. Ob sie die Frage spiegeln (`A1 8A …` als Antwort auf `A1 8A`), ist in QZ nicht belegt; die Wortwahl im QZ-Quelltext („A18A-Antworten“) deutet darauf hin. **Für uns:** Wenn Byte 0/1 der Frage entsprechen, zusätzlich als Prüfung nutzen; sonst wie QZ der letzten Frage zuordnen. Beim Gerätetest klären.
- 16-Bit-Werte stehen **Big Endian** in Byte 2–3.

Beispiel (Trittfrequenz): Frage `A1 8A 00 00 00`, Antwort mit Byte 3 = `43` → 67 U/min.

## Leistung

Rohwert aus `A1 84`. Im Bike-Modus rechnet QZ:

```
W = Rohwert × Stufe × (RPM / 60)
```
(wenn Rohwert, Stufe und RPM > 0; sonst Rohwert, gerundet). Ohne die Nutzeroption „Lifespan bike“ nimmt QZ den Rohwert direkt als Watt. Ob das physikalisch stimmt, ist **unbekannt** – vermutlich ist der Rohwert eine Art Drehmoment pro Stufe. Mit Gerät verifizieren.

## Widerstand setzen

**Nicht möglich** (QZ hat keinen Befehl).

## Quellen
- `src/devices/lifespanbike/lifespanbike.cpp` (`btinit`, `sendPoll`, `characteristicChanged`, `adjustedLifespanWatts`)
- `src/devices/bluetooth.cpp` ~2321
