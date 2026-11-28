# FitPlus / FitShow-Familie (Merach MRK, VirtuFit, Sportstech SX600, Toorx/H9110 …) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

Viele chinesische Billig-Bikes nutzen das **FitShow**-Modul (App „FitShow“/„FitPlus“). Der BLE-Name beginnt oft mit `FS-`; **dasselbe Präfix nutzen aber auch FitShow-Laufbänder und Snode-Bikes** – QZ entscheidet daher über Einstellungen. Für uns: nach dem Verbinden anhand der Dienste und der ersten Pakete entscheiden, oder den Nutzer fragen.

## Erkennung (QZ)

| Name | Variante |
|---|---|
| `FS-…` + Option „FitPlus bike“ | generisch |
| `MRK-…` (außer bekannte FTMS-/Ruder-Modelle wie `MRK-S26S-`, `MRK-R06-` …) | **Merach MRK** |
| `X100-…` | **VirtuFit Etappe** |
| `H9110 OSAKA…` | **Toorx H9110**, max. 32 Stufen |
| Option „Sportstech SX600“ | **SX600** (meldet zusätzlich FTMS) |

Hat das Gerät keinen Dienst `0xFFF0`, aber FTMS → als FTMS-Bike behandeln.

**`FS-` ohne weitere Merkmale** behandelt QZ standardmäßig als **FitShow-Laufband**; Bike (FitPlus), Snode-Bike oder Crosstrainer nur per Nutzeroption. QZ selbst unterscheidet also **nicht automatisch**.

### Vorschlag: Unterscheidung ohne Nutzereinstellung (nicht aus QZ, beim Gerätetest prüfen)

Fakten, auf die sich das stützt:
- Snode-Bikes sind reine FTMS-Bikes: Dienst `0x1826` mit Indoor Bike Data `0x2AD2`, **kein** `0xFFF0` nötig.
- FTMS-Laufbänder melden statt `0x2AD2` die Characteristic **Treadmill Data `0x2ACD`** (Bluetooth-Standard).
- FitShow-**Laufbänder** sprechen auf `0xFFF0` die Befehlsgruppe `0x50–0x54` (Info `50`, Status `51`, Daten `52`, Steuerung `53`, Tasten `54`); ihre Antworten haben das Befehlsbyte an Offset 1. Info-Abfrage Modell: `02 50 00 <JJ MM TT hh mm ss> <xor> 03`.
- FitShow-**Bikes** sprechen auf `0xFFF0` die Gruppe `0x41–0x44` (`41` Geräteinfo, `42` Status, `43` Daten, `44` Steuerung) und antworten mit 13-, 14- oder 15-Byte-Paketen.

Entscheidungsbaum:
1. Nach der Dienstsuche: hat `0x1826` die Characteristic `0x2ACD` → Laufband (nicht unser Fall). Hat sie `0x2AD2` und es gibt **kein** `0xFFF0` → Snode/FTMS-Bike.
2. Gibt es `0xFFF0`: Notify `0xFFF1` einschalten, `02 42 42 03` (Bike-Status) senden und 1 s warten.
   - Antwort mit 13/14/15 Byte (Vermutung: beginnt mit `02 42`) → FitShow-Bike.
   - Keine passende Antwort: `02 51 51 03` (Laufband-Status) senden; Antwort mit Offset 1 = `51` → Laufband.
3. Gibt es `0xFFF0` **und** `0x2AD2` (wie SX600): Bike; Werte über FTMS lesen, Widerstand über `0xFFF2`.
4. Unter den Bikes: 15-Byte-Pakete → Variante mit Widerstand/Leistung (Merach-artig); 14-Byte-Pakete → generisch (nur RPM/Geschwindigkeit).

**Offen:** ob Laufbänder auf `42` überhaupt reagieren, und ob ein Bike auf `51` stört. Erst nach Gerätetest ohne Rückfrage nutzen; bis dahin bei `FS-` den Nutzer einmal „Bike oder Laufband?“ fragen.

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF2` |
| Notify | `0xFFF1` |
| (SX600 zusätzlich) | FTMS `0x1826`, Notify `0x2AD2` |

## Rahmen (FitShow)

```
02 <cmd> [daten…] <xor> 03
```
`xor` = XOR aller Bytes **zwischen** `02` und dem Prüfbyte. Beispiel: `02 44 05 01 F9 B9 03` (44⊕05⊕01⊕F9 = B9).

Ausnahme Merach-Init: `AA 01 00 01 55`.

## Init je Variante

| Variante | Sequenz |
|---|---|
| Merach MRK | `AA 01 00 01 55` |
| H9110 | `02 AB 3B 30 2A 0D 60 01 14 11 E3 03`, `02 43 01 42 03`, `02 42 42 03`, `02 44 01 45 03`, `02 44 02 46 03` (2×), `02 41 02 43 03` |
| VirtuFit | `02 42 42 03` (2×), `02 41 02 43 03`, `02 41 03 42 03`, `02 44 01 45 03`, `02 44 0A 00 00 00 00 3C AA 18 00 C0 03`, `02 42 42 03`, `02 44 0B 01 00 00 00 00 00 00 00 4E 03`, `02 44 02 46 03` |
| SX600 | siehe unten; max. 32 Stufen |
| generisch | `02 44 01 45 03`, `02 44 0B 00 00 00 00 00 00 00 00 4F 03`, `02 44 0A 00 00 00 00 46 AA 19 00 BB 03`, `02 44 02 46 03`, `02 41 02 43 03` |

**Taktung aller Inits:** Schreibtyp richtet sich nach der Characteristic (Write without response, wenn `0xFFF2` das anbietet). Nach jedem Befehl wartet QZ entweder auf **ein Notify-Paket** („auf Antwort warten“) oder nur auf die Schreibbestätigung – jeweils höchstens **300 ms**. Einfach: nach jedem Init-Befehl bis zu 300 ms auf ein Notify warten.

**SX600 vollständig** (`S` = `02 53 9F 02 00 00 CE 03`; bei `S` und den Schritten 8/10 wartet QZ nur auf die Schreibbestätigung, sonst auf ein Notify):

1. `02 42 42 03`
2. `S`
3. `02 44 01 45 03`
4. `S`
5. `02 44 0A 00 00 00 00 3C AA 18 00 C0 03`
6. `S`
7. `02 44 0B 01 00 00 00 00 00 00 00 4E 03`
8. `02 42 42 03` (ohne Bestätigung)
9. `02 44 02 46 03`
10. `02 42 42 03` (ohne Bestätigung)

Eigenheit: In Schritt 8 und 10 schreibt QZ wegen einer vertauschten Längenangabe **8 statt 4 Bytes** (die 4 Bytes danach sind zufällig). Gemeint ist `02 42 42 03`; wir senden 4 Bytes.

Bei VirtuFit wartet QZ nach `02 44 01 45 03` und `02 44 0A …` nur auf die Schreibbestätigung, sonst auf ein Notify. Bei SX600 mit FTMS-Dienst schaltet QZ zusätzlich Notify auf `0x2AD2` ein, bevor die Init startet.

Bedeutung (abgeleitet, nicht bestätigt): `44 01` = Start, `44 02` = Weiter/Run, `44 0A/0B` = Trainingsparameter, `41 xx` = Geräteinfo, `42` = Status.

## Polling

Alle **200 ms** abwechselnd `02 42 42 03` (Status) und `02 43 01 42 03`. SX600: Zyklus aus 5 Befehlen (`02 42 42 03`, `02 02 43 01 42 03 01 03`, `02 53 9F 02 00 00 CE 03`, `02 43 01 42 03`, `02 53 9F 02 00 00 CE 03`).

## Telemetrie

**Merach / VirtuFit / H9110 / SX600 ohne FTMS** – 15-Byte-Paket:

| Offset | Inhalt |
|---|---|
| 5 | Widerstandsstufe |
| 6 | Trittfrequenz |
| 9–10 | **Leistung** LE16, ÷10 → W |

(13-Byte-Pakete werden ignoriert.) Geschwindigkeit berechnet QZ aus der Leistung.

**Generisch** – 14-Byte-Paket: Byte 6–7 (LE16) ÷10 = km/h, Byte 8 = Trittfrequenz. **Kein Widerstand, keine Leistung**: QZ schätzt Watt dann aus dem Puls (siehe `power-and-erg.md`) – für uns besser über eine Trittfrequenz-Formel.

**SX600 mit FTMS:** Werte aus `0x2AD2` nach Standard; Widerstand dort ÷10.

## Widerstand setzen (nur Merach, VirtuFit, H9110, SX600)

```
02 44 05 <Stufe> <P> <xor> 03
```
Das Byte `<P>` ist **nicht** aus der Stufe ableitbar, sondern stammt aus Mitschnitten. Werte je Stufe:

| Stufe | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Merach/VirtuFit/H9110 | F9 | F9 | FA | FB | FC | FD | FE | FF | 00 | 00 | 01 | 03 | 03 | 05 | 05 | 06 |
| SX600 | 00 | 00 | FA | FB | 00 | FD | FE | 00 | 00 | 00 | 00 | 03 | 03 | 00 | 05 | 06 |

| Stufe | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 | 25–32 |
|---|---|---|---|---|---|---|---|---|---|
| Merach/VirtuFit/H9110 | 07 | 08 | 09 | 0A | 0B | 0C | 0D | 0E | 00 |
| SX600 | 00 | 08 | 00 | 00 | 00 | 00 | 00 | 00 | 00 |

Hinweise (nachgerechnet): Die erste Zeile ist vollständig XOR-konsistent. Bei SX600 sendet QZ für Stufe 1 das Stufen-Byte `00` (nicht `01`), und für Stufe 26 und 28 stehen in QZ Prüfbytes, die nicht zur XOR-Regel passen. Wir berechnen das Prüfbyte immer selbst; ob das Bike falsche Prüfbytes toleriert, ist **unbekannt** → beim Gerätetest prüfen. Vermutung: `<P>` hat keine Bedeutung und `00` würde reichen (SX600 nutzt bei vielen Stufen `00`).

Generische FS-Bikes: kein Widerstandsbefehl bekannt.

## Leistungsschätzung

- **VirtuFit Etappe 2.0i** (`X100-…` oder Option): Tabelle unten. Zeile = Stufe 0–24 (größer → 24), Spalte = Trittfrequenz in 10er-Schritten. Zwischen den Spalten linear; ab 100 U/min `W = RPM/100 × Wert(100)`. Hinweis: Die Spalten 10–30 sind je Zeile gleich (Messung bei niedriger RPM vermutlich ungenau).

| Stufe | 0 | 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 | 90 | 100 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 15 | 15 | 15 | 20 | 30 | 32 | 38 | 44 | 56 | 66 |
| 1 | 0 | 15 | 15 | 15 | 20 | 30 | 32 | 38 | 44 | 56 | 66 |
| 2 | 0 | 16 | 16 | 16 | 22 | 30 | 38 | 45 | 53 | 67 | 79 |
| 3 | 0 | 18 | 18 | 18 | 26 | 34 | 43 | 52 | 62 | 78 | 92 |
| 4 | 0 | 20 | 20 | 20 | 28 | 38 | 48 | 59 | 71 | 89 | 105 |
| 5 | 0 | 23 | 23 | 23 | 32 | 43 | 54 | 66 | 80 | 100 | 118 |
| 6 | 0 | 24 | 24 | 24 | 35 | 46 | 59 | 73 | 89 | 110 | 130 |
| 7 | 0 | 26 | 26 | 26 | 37 | 51 | 65 | 81 | 98 | 122 | 143 |
| 8 | 0 | 28 | 28 | 28 | 41 | 56 | 71 | 88 | 107 | 133 | 156 |
| 9 | 0 | 30 | 30 | 30 | 44 | 60 | 77 | 96 | 116 | 144 | 169 |
| 10 | 0 | 33 | 33 | 33 | 47 | 65 | 83 | 103 | 125 | 155 | 182 |
| 11 | 0 | 34 | 34 | 34 | 50 | 70 | 89 | 110 | 134 | 166 | 195 |
| 12 | 0 | 37 | 37 | 37 | 54 | 74 | 94 | 117 | 143 | 177 | 208 |
| 13 | 0 | 38 | 38 | 38 | 56 | 78 | 100 | 125 | 152 | 188 | 220 |
| 14 | 0 | 41 | 41 | 41 | 60 | 82 | 106 | 132 | 161 | 199 | 233 |
| 15 | 0 | 43 | 43 | 43 | 62 | 86 | 111 | 139 | 170 | 209 | 245 |
| 16 | 0 | 45 | 45 | 45 | 66 | 91 | 117 | 147 | 180 | 220 | 259 |
| 17 | 0 | 48 | 48 | 48 | 70 | 96 | 124 | 155 | 190 | 232 | 273 |
| 18 | 0 | 50 | 50 | 50 | 73 | 101 | 130 | 163 | 200 | 244 | 287 |
| 19 | 0 | 52 | 52 | 52 | 76 | 106 | 136 | 171 | 210 | 256 | 300 |
| 20 | 0 | 54 | 54 | 54 | 80 | 111 | 143 | 179 | 220 | 268 | 314 |
| 21 | 0 | 57 | 57 | 57 | 84 | 116 | 149 | 187 | 230 | 279 | 327 |
| 22 | 0 | 59 | 59 | 59 | 87 | 121 | 155 | 195 | 240 | 290 | 340 |
| 23 | 0 | 62 | 62 | 62 | 91 | 126 | 162 | 203 | 250 | 302 | 353 |
| 24 | 0 | 64 | 64 | 64 | 94 | 130 | 168 | 211 | 260 | 313 | 366 |

- Sonst: gelernte Tabelle (nur mit externem Leistungsmesser).

## Quellen
- `src/devices/fitplusbike/fitplusbike.cpp` (`btinit`, `update`, `forceResistance`, `characteristicChanged`, `wattsFromResistance`)
- `src/devices/bluetooth.cpp` ~2956
