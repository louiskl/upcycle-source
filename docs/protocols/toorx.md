# Toorx / iConsole / TRX AppGate (Bikes) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

Viele italienische/chinesische Konsolen (Toorx, iConsole+, DKN, Reebok, Tunturi, VirtuFit, Adidas, Fytter, JLL, Asviva, Hop-Sport, Enerfit, Hertz, Casall …) nutzen das Konsolenprotokoll der App „TRX AppGate“/„iConsole+“. Gleiche Rahmen, aber **pro Hersteller eine eigene Geräte-ID** im Paket und eigene Init.

## Erkennung (QZ)

| Name (Großschreibung egal) | Bedingung | Variante |
|---|---|---|
| `TC` + 3 Ziffern (genau 5 Zeichen) | – | TC (Standard) |
| `TUN ` | – | Tunturi |
| `FITHIWAY`, `FIT HI WAY` | – | Fithiway |
| `BIKZU_` | – | Bikzu |
| `PASYOU-` | – | Pasyou |
| `VIRTUFIT`, `VIFHTR…` | – | VirtuFit |
| `IBIKING+` | – | (mit Enerfit-Option: Hammer Speed Bike S) |
| enthält `RI009R` | – | Standard |
| `ADIDAS` + ≥ 4 Ziffern | – | Adidas C1 |
| `TOORX…`, `I-CONSOLE+`, `I-CONSOIE+` (Tippfehler im Gerät = Casall), `ICONSOLE+`, `VIFHTR2.1`, `REEBOK…`, enthält `CR011R`, `DKN MOTION`, `FAL-SPORTS` | **nur mit Option „Toorx Bike“** – sonst behandelt QZ diese Namen als Laufband | je nach Name |
| beliebiger dieser Namen + Nutzeroption | JLL IC400, Fytter RI08, Asviva, Hertz XR-770, Enerfit SPX 9500, Hop-Sport HS-090H, Toorx SRX-500, Taurua IC90 | Option schlägt Name |

Das Gerät meldet keinen „Bike/Laufband“-Typ; QZ entscheidet über Name + Option. Für uns: bei `TOORX`/`ICONSOLE+`/`REEBOK`/`DKN` den Nutzer einmal fragen.

## GATT – zwei Transporte

| | Variante A (`0xFFF0`) | Variante B (Microchip-UART) |
|---|---|---|
| Service | `0xFFF0` | `49535343-FE7D-4AE5-8FA9-9FAFD205E455` |
| Write | `0xFFF2` | `49535343-8841-43F4-A8D4-ECBE34729BB3` |
| Notify 1 | `0xFFF1` | `49535343-1E4D-4BD9-BA61-23C647249616` |
| Notify 2 (falls vorhanden) | `49535343-4C8A-39B3-2F49-511CFF073B7E` | `49535343-4C8A-39B3-2F49-511CFF073B7E` |

QZ wählt per Variante einen Dienst vor und weicht auf den anderen aus, wenn er fehlt. **Für uns einfacher:** nach der Dienstsuche nehmen, was da ist (UART bevorzugt, sonst `0xFFF0`). Auf beiden Notify-Characteristics CCCD `01 00`.

## Rahmen

```
F0 <cmd> <id1> <id2> [daten…] <sum>
```
- `sum` = Summe aller vorherigen Bytes **mod 256** (inkl. `F0`). Beispiel `F0 A2 01 01` → `94`.
- `id1 id2` = Geräte-/Herstellerkennung (Tabelle unten).
- **Zahlen in Antworten sind „+1-kodiert“**: Jedes Byte trägt Wert + 1, mehrbyteige Werte als Basis-100-Ziffern (`hi` = Hunderter). Beispiel Geschwindigkeit: `((b6−1)·100 + (b7−1)) / 10` km/h.

Befehle (Bedeutung abgeleitet, nicht bestätigt):

| cmd | Zweck |
|---|---|
| `A0` | Verbinden/Hallo (oft zuerst mit ID `01 01` oder `00 00`, dann mit Geräte-ID) |
| `A1` | Geräteinfo |
| `A2` | **Abfrage (Poll)** – Antwort ist das Telemetriepaket |
| `A3` | Modus/Programm, Daten `01` |
| `A4` | Nutzer-/Trainingsparameter, Daten `01` × 10 |
| `A5` | Start (Daten `02`) |
| `A6` | **Widerstand setzen** |
| `AF` | Start (Standardvariante) |

## Varianten: Geräte-ID und Poll-Befehl

| Variante | ID | Poll (`A2`) |
|---|---|---|
| iConsole / iRunning / Pasyou / Hertz XR-770 (ohne Option „Toorx 3.0“) | `01 01` | `F0 A2 01 01 94` |
| DKN Motion | `02 01` | `F0 A2 02 01 95` |
| Tunturi | `03 01` | `F0 A2 03 01 96` |
| Fal-Sports | `1B 01` | `F0 A2 1B 01 AE` |
| VirtuFit | `1E 01` | `F0 A2 1E 01 B1` |
| Changyow / Enerfit / Hammer Speed Bike S / Toorx SRX-500 | `23 01` | `F0 A2 23 01 B6` |
| Reebok | `32 01` | `F0 A2 32 01 C5` |
| Casall | `3B 01` | `F0 A2 3B 01 CE` |
| Hop-Sport HS-090H | `3F 01` | `F0 A2 3F 01 D2` |
| Bikzu | `54 31` | `F0 A2 54 31 17` |
| Adidas C1 | `5B 01` | `F0 A2 5B 01 EE` |
| Taurua IC90 | `01 31` | `F0 A2 01 31 C4` |
| Asviva / Fytter RI08 | `00 C8` | `F0 A2 00 C8 5A` |
| JLL IC400 | wechselnd | `F0 A2 <n> C8 <cs>`: `n` startet bei `0B`, +`0C` je Poll; `cs` startet bei `65`, +`0C` je Poll (beide mod 256) – also normale Summenprüfung |
| **Standard** (TC, RI009R, Toorx 3.0 u. a.) | `23 D3` | `F0 A2 23 D3 88` |

**Takt:** 200 ms; bei den per Option gewählten Varianten (Hertz, Enerfit, JLL, Fytter, Asviva, Hop-Sport, SRX-500, Taurua) 500 ms. Jede Abfrage wartet bis 300 ms auf das Notify.

## Init je Variante

Nach jedem Befehl auf ein Notify warten (max. 300 ms). „(B)“ = QZ wartet nur auf die Schreibbestätigung.

| Variante | Sequenz |
|---|---|
| iConsole/iRunning/Pasyou (ohne „Toorx 3.0“) | `F0 A0 01 01 92`, `F0 A1 01 01 93`, `F0 A3 01 01 01 96`, `F0 A5 01 01 02 99`, `F0 A6 01 01 06 9E` – bei iRunning/Pasyou je **400 ms Pause** danach |
| Hop-Sport | `F0 A0 01 00 91`, `F0 A0 3F 01 D0`, `F0 A1 3F 01 D1` (2×), `F0 A0 3F 01 D0`, `F0 A3 3F 01 01 D4`, `F0 A4 3F 01` + `01`×10 + `DE`, `F0 A5 3F 01 02 D7` |
| Toorx SRX-500 | `F0 A0 01 00 91`, dann 3× (`F0 A0 23 01 B4`, `F0 A1 23 01 B5`), `F0 A3 23 01 01 B8`, `F0 A4 23 01` + `01`×10 + `C2`, `F0 A5 23 01 02 BB` |
| VirtuFit | `F0 A0 01 01 92`, 2× (`F0 A0 1E 01 AF`, `F0 A1 1E 01 B0`), `F0 A0 1E 01 AF`, `F0 A3 1E 01 01 B3`, `F0 A4 1E 01` + `01`×10 + `BD`, `F0 A5 1E 01 02 B6` |
| Hertz XR-770 / Fithiway | `F0 A0 01 01 92` (B), `F0 A0 01 01 92`, 3× (`F0 A0 02 01 93`, `F0 A0 01 01 92`), `F0 A3 01 01 01 96`, `F0 A4 01 01` + `01`×10 + `A0` (2×), `F0 A5 01 01 02 99` |
| DKN Motion | `F0 A0 01 01 92` (B), `F0 A0 01 01 92`, `F0 A0 02 01 93`, `F0 A3 02 01 01 97` (B), `F0 A5 02 01 02 9A` (B, 2×), `40 00 9A 46 20`, `F0 A2 02 01 95`, `F0 A6 02 01 02 9B`, `F0 A6 02 01 03 9C`, `F0 A2 02 01 95`, `F0 A6 02 01 02 9B` |
| Changyow / Enerfit / Hammer | `F0 A0 01 01 92`, `F0 A0 23 01 B4`, `F0 A1 23 01 B5`, `F0 A3 23 01 01 B8`, `F0 A5 23 01 02 BB`, `F0 A6 23 01 06 C0` |
| JLL IC400 | `F0 A0 01 01 92`, `F0 A0 03 C9 5C`, `F0 A1 00 C8 59`, 4× (`F0 A0 01 C9 5A`, `F0 A1 00 C8 59`), `F0 A1 05 C8 5E`, `F0 A2 22 C8 7C`, `F0 A0 39 C9 92` |
| Asviva | `F0 A0 01 01 92`, `F0 A0 01 C9 5A`, `F0 A1 00 C8 59`, `F0 A0 01 C9 5A` (2×), `F0 A1 00 C8 59`, `F0 A0 01 C9 5A` (2×), `F0 A2 00 C8 5A`, `F0 A0 01 C9 5A` |
| Reebok | `F0 A0 32 01 C3` (2×), `F0 A3 32 01 01 C7` (10×), `F0 A4 32 01` + `01`×10 + `D1`, `F0 A5 32 01 02 CA` |
| Adidas C1 | `F0 A0 01 01 92`, `F0 A0 5B 01 EC`, `F0 A1 5B 01 ED`, `F0 A3 5B 01 01 F0`, `F0 A5 5B 01 02 F3` |
| Tunturi | `F0 A0 01 01 92`, `F0 A0 03 01 94`, `F0 A1 03 01 95`, `F0 A3 03 01 01 98`, `F0 A5 03 01 02 9B`, `F0 A2 03 01 96` (3×), `F0 A6 03 01 06 A0`, `F0 A2 03 01 96`, `F0 A6 03 01 09 A3` |
| Bikzu | `F0 A0 54 31 15` (3×), `F0 A3 54 31 01 19`, `F0 A4 54 31` + `01`×10 + `23`, `F0 A5 54 31 02 1C` |
| Fal-Sports | `F0 A0 01 01 92`, `F0 A0 1B 01 AC`, `F0 A1 1B 01 AD`, `F0 A3 1B 01 01 B0`, `F0 A5 1B 01 02 B3` |
| Fytter RI08 | `F0 A0 00 00 90`, `F0 A0 00 C8 58` |
| Casall | `F0 A0 00 00 90`, `F0 A0 3B 01 CC`, `F0 A1 3B 01 CD`, `F0 A5 3B 01 03 D4` (2×), `F0 A2 3B 01 CE` (4×), `F0 A3 3B 01 01 D0`, `F0 A4 3B 01` + `01`×10 + `DA`, `F0 A5 3B 01 02 D3` |
| Taurua IC90 | `F0 A0 01 00 91`, 2× (`F0 A0 01 31 C2`, `F0 A1 01 31 C3`), `F0 A3 01 31 01 C6`, `F0 A4 01 31` + `01`×10 + `D0`, `F0 A5 01 31 02 C9` |
| **Standard** | `F0 A0 01 01 92`, `F0 A5 23 D3 04 8F`, `F0 A0 23 D3 86`, `F0 A1 23 D3 87`, `F0 A3 23 D3 01 15 01 02 51 01 51 45`, `F0 A4 23 D3` + `01`×11 + `95`, `F0 AF 23 D3 02 97` |

Muster: Die meisten Sequenzen sind „Hallo mit `01 01` → Hallo/Info mit Geräte-ID → `A3` → `A4` → `A5` Start“. Für einen generischen Treiber reicht vermutlich dieses Muster mit der passenden ID; die Wiederholungen stammen aus Mitschnitten.

## Telemetrie (Antwort auf `A2`)

Gültige Länge: **21 Byte** (Standard); **19 Byte** bei JLL, Asviva, Fytter, Pasyou, Hammer; Tunturi 20 oder 21; SRX-500 ≥ 19 (Fal-Sports wird nicht auf Länge geprüft). Andere Längen verwerfen.

Alle Felder „+1-kodiert“ (siehe Rahmen), Basis 100:

| Offset | Inhalt | Formel |
|---|---|---|
| 4–5 | Zeit | `(b4−1) + (b5−1)·60` s |
| 6–7 | Geschwindigkeit | `((b6−1)·100 + (b7−1)) / 10` km/h |
| 8–9 | Trittfrequenz | `(b8−1)·100 + (b9−1)` (JLL/Asviva/Fytter/Hammer **ohne** −1: `b8·100 + b9`) |
| 12–13 | Kalorien | `(b12−1)·100 + (b13−1)` kcal |
| 14–15 | Puls | `(b14−1)·100 + (b15−1)` (JLL/Asviva/Hammer: `b16·83 + b17`) |
| 16–17 | **Leistung** | `((b16−1)·100 + (b17−1)) / 10` W |
| 18 | Widerstand | `b18 − 1` (min. 0) |

Abweichungen:
- **Tunturi, Fal-Sports:** Geschwindigkeit = `0,374074 × RPM`; Widerstand und Leistung wie oben.
- **Fytter RI08:** Geschwindigkeit aus RPM wie oben; Leistung = `(b6−1)·100 + b7` (wenn `b6` ≠ 0), kein Widerstand.
- **JLL IC400, Asviva, Hammer Speed Bike S:** keine Leistung im Paket (QZ schätzt aus Puls – für uns: aus Stufe/RPM-Tabelle), Geschwindigkeit aus RPM.
- Leistung = 0, wenn RPM = 0.

## Widerstand setzen

```
F0 A6 <id1> 01 <Stufe+1> <sum>
```
- `id1`: `02` DKN Motion, `1E` VirtuFit, `5B` Adidas, `3F` Hop-Sport, `23` SRX-500, `1B` Fal-Sports, **sonst `01`** (auch bei der Standardvariante `23 D3` und bei Changyow – QZ sendet dort `01`). Das zweite ID-Byte ist immer `01`.
- Stufe 1–32 (QZ klemmt), nur senden, wenn ≠ aktueller Stufe und Init fertig.
- Beispiel Stufe 5, ID `01`: `F0 A6 01 01 06 9E`.

## Watt-Schätzung / ERG

Echte Leistung bei den meisten Varianten. ERG über die gelernte Tabelle (`power-and-erg.md`); ohne externen Leistungsmesser kein Modell in QZ.

**Peloton-Umrechnung** (nur Anzeige): quadratische Rückrechnung aus Watt und RPM, siehe `schwinn.md` (gleiche Koeffizienten).

## Bewertung

Sehr verbreitet (Toorx, iConsole, DKN, Reebok, Tunturi, VirtuFit). Echte Watt, Widerstand setzbar. Aufwand M: ein Treiber mit ID-Tabelle. **Offen:** ob ein generisches Init (Muster oben) für alle IDs reicht; welche ID ein unbekanntes Gerät hat (Vorschlag: Standard `23 D3` versuchen, sonst ID aus der ersten Antwort ablesen – Byte 2/3 der Antwort, **unbestätigt**).

## Quellen
- `src/devices/trxappgateusbbike/trxappgateusbbike.cpp`
- `src/devices/bluetooth.cpp` ~829, Bike-Zweig mit `toorx_bike`
