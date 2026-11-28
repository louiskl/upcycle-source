# ProForm / NordicTrack / Freemotion (iFit-BLE) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten. **Teil-Spezifikation:** Transport, Prüfsumme, Standard-Telemetrie und Widerstandskodierung sind vollständig; die rund 25 modellspezifischen Init-/Poll-Mitschnitte in QZ (≈ 1500 Zeilen Bytefolgen) sind **nicht** übertragen – siehe „Modelle“.

## Erkennung

Name beginnt mit `I_EB` oder `I_SB`, oder enthält `_IFIT_BIKE`. Welches Modell es ist, verrät der Name nicht; QZ verlangt dafür eine **Nutzeroption** (Modellliste unten). Ohne Option gilt das Standardmodell.

## GATT

| Rolle | UUID |
|---|---|
| Service | `00001533-1412-EFDE-1523-785FEABCD123` |
| Write | `00001534-1412-EFDE-1523-785FEABCD123` |
| Notify | `00001535-1412-EFDE-1523-785FEABCD123` |

## Transport: Nachrichten in 20-Byte-Stücken

Eine Nachricht (Nutzlast `N` Byte) wird so verschickt:

1. **Kopf:** `FE 02 <N> <Anzahl Pakete inkl. Kopf>`
2. **Stücke:** `<Index> <Länge> <bis zu 18 Byte Nutzlast>`, auf 20 Byte mit `00` aufgefüllt. Index zählt `00, 01, …`; das **letzte** Stück hat Index **`FF`**.

Beispiel `N = 0x16` (22 Byte): `FE 02 16 03`, dann `00 12 <18 Byte>`, dann `FF 04 <4 Byte>`.

Die Antworten des Geräts kommen im selben Format.

## Nutzlast und Prüfsumme

```
02 04 02 <L> <daten: L−1 Byte> <cs>
```
- `L` = Anzahl Bytes nach `L` (Daten + Prüfbyte).
- **`cs` = Summe aller Datenbytes nach `L` mod 256** (also ab dem 5. Nutzlastbyte). Nachgerechnet an allen Widerstandsbefehlen zweier Modelle.

## Widerstand setzen (Standardmodell und X-Bike)

Nutzlast (`L = 09`):
```
02 04 02 09 07 09 02 01 04 <Wert LE16> 00 <cs>
```
in einem einzigen Paket mit Index `FF` (Kopf `FE 02 0D 02`; QZ schickt den Kopf beim Standardmodell nur bei „Cycle Trainer 300 CI“ mit).

`Wert` = Ziel-Widerstand in **0,01 % des Maximums**, knapp unter der Stufengrenze:
- **Standard (16 Stufen):** `Wert = 625 · Stufe − 63` (Stufe 1 → 562, … 16 → 9937).
- **ProForm X-Bike (10 Stufen):** `Wert = 1000 · Stufe − 100`.

Beispiel Standard, Stufe 1: `FF 0D 02 04 02 09 07 09 02 01 04 32 02 00 4B` (+ Füll-Nullen).

**ProForm Studio / TdF 10 / PFEVEX71316-0** nutzen eine längere Nachricht (`N = 0x16`), Stufe direkt als Byte:
- Stück 1: `00 12 02 04 02 12 08 12 02 04 00 00 00 04 00 00 00 00 <Stufe> 06` (PFEVEX71316-0: letztes Byte `00`)
- Stück 2: `FF 04 00 1B 00 <cs>` mit `cs = 0x45 + Stufe` (PFEVEX71316-0: `FF 04 00 10 00 <0x25 + Stufe>`)

## Telemetrie (Standardmodell)

Ausgewertet wird nur das **erste Stück** einer Antwort: genau 20 Byte, Beginn `00 12 01 04`; Pakete, deren Bytes 12–19 alle `FF` sind, verwerfen.

| Offset | Inhalt | Kodierung |
|---|---|---|
| 11 | Widerstands-Code | Standard: **Stufe = ⌊Code / 2⌋ + 1** (`00/01` → 1, `03` → 2, `05` → 3 … `26/27` → 20) |
| 12–13 | **Leistung** | LE16, W; > 3000 → 0 (Störwerte) |
| 18 | Trittfrequenz | uint8 |

Geschwindigkeit = Nutzerfaktor („Raddurchmesser-Verhältnis“) × RPM. Kein Puls.

**Studio / TdF 10:** Stück `00 12 01 04 02 2C …` (PFEVEX71316-0: `… 02 30`): Leistung LE16 Byte 14–15, Geschwindigkeit LE16 Byte 12–13 ÷100, Steigung sint16 LE Byte 10–11 ÷100 (nur Werte in 0,5-%-Schritten übernehmen). Stück mit Index `01`: Stufe = Byte 19, RPM = Byte 2.

## Polling (Standardmodell)

Takt 200 ms, sieben Schritte reihum: Kopf `FE 02 19 03` → Stück 1 → Stück 2 der ersten Abfrage; Kopf `FE 02 17 03` → Stück 1 → Stück 2 der zweiten Abfrage; `FE 02 0D 02`. Die Stückinhalte sind Mitschnitt-Bytes (Bitmasken der gewünschten Werte); sie unterscheiden sich je Modell.

## Modelle (Nutzeroptionen in QZ, jeweils eigene Init/Poll-Bytes)

Standard (ohne Option), ProForm Studio, Studio NTEX71021, TdF 10, Tour de France CLC, Bike SB, 225 CSX, 225 CSX PFEX32925, 325 CSX, 325 CSX PFEX439210, CSX210, Hybrid Trainer PFEL03815, Cycle Trainer 300 CI, Cycle Trainer 400, X-Bike, PFEVEX71316-0, PFEVEX71316-1, NordicTrack GX 2.7, GX 4.5, GX 4.5 Pro, GX 4.4 Pro, VR21, Freemotion Coachbike B22.7.

## Bewertung

Sehr verbreitet (USA), aber **kein einheitliches Protokoll**: jedes Modell braucht eigene Init/Poll-Mitschnitte und teils eigene Telemetrie-Layouts. Aufwand L. Empfehlung: Transport + Prüfsumme + Standardmodell bauen, weitere Modelle nur mit Nutzer-Mitschnitt. **Offen:** Bedeutung der Poll-Bitmasken; ob ein generisches Init genügt.

## Quellen
- `src/devices/proformbike/proformbike.cpp` (`forceResistance`, `update`, `characteristicChanged`, `btinit`)
- `src/devices/bluetooth.cpp` ~2561
