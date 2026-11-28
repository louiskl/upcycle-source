# Generische FTMS-Bikes (Bluetooth Fitness Machine Service) – Spezifikation

FTMS ist ein offener Bluetooth-SIG-Standard; die Bytes unten stammen aus der Spezifikation (GSS/FTMS 1.0), die QZ-spezifischen Eigenheiten aus QZ `9152fd7` (`src/devices/ftmsbike/ftmsbike.cpp`). **Ein guter FTMS-Treiber deckt auf einen Schlag rund 100 Bike-Namen ab** (Liste in `README.md`).

## GATT

| UUID | Name | Nutzung |
|---|---|---|
| `0x1826` | Fitness Machine Service | |
| `0x2ACC` | Fitness Machine Feature | lesen: was kann das Bike (Bit 14 „Power Measurement“, Target-Setting-Bits: Resistance, Power, Indoor Bike Simulation) |
| `0x2AD2` | Indoor Bike Data | Notify – Messwerte |
| `0x2AD6` | Supported Resistance Level Range | lesen: min/max/Schritt (sint16 je ×0,1) |
| `0x2AD8` | Supported Power Range | lesen |
| `0x2AD9` | Control Point | Write + Indicate |
| `0x2ADA` | Machine Status | Notify (optional) |

## Ablauf

1. Notify `0x2AD2`, Indicate `0x2AD9` einschalten.
2. `00` Request Control → Antwort `80 00 01`.
3. `07` Start/Resume.
4. Danach Steuerbefehle.

QZ-Eigenheiten: Manche Bikes verlangen vorher `01` Reset; „D500V2“, „USDC-D700“ brauchen statt Start zuerst `08 01`; bei Hammer Racer S, Schwinn SCH_190U/290R, Domyos, SMB1, FIT_BK nur Characteristics des FTMS-Dienstes abonnieren.

## Indoor Bike Data (`0x2AD2`)

Little Endian. Feldreihenfolge laut Flags (uint16):

| Bit | Feld | Größe | Einheit |
|---|---|---|---|
| 0 = 0 („More Data“ **nicht** gesetzt) | Momentangeschwindigkeit | uint16 | 0,01 km/h |
| 1 | Durchschnittsgeschwindigkeit | uint16 | 0,01 km/h |
| 2 | Trittfrequenz | uint16 | **0,5 U/min** (÷2) |
| 3 | Durchschnitts-Trittfrequenz | uint16 | 0,5 U/min |
| 4 | Gesamtdistanz | uint24 | m |
| 5 | Widerstandsstufe | sint16 | Einheit herstellerabhängig (oft ×1 oder ×10) |
| 6 | Momentanleistung | sint16 | W |
| 7 | Durchschnittsleistung | sint16 | W |
| 8 | Energie | uint16 + uint16 + uint8 | kcal gesamt, kcal/h, kcal/min |
| 9 | Herzfrequenz | uint8 | bpm |
| 10 | Metabolisches Äquivalent | uint8 | 0,1 |
| 11 | Verstrichene Zeit | uint16 | s |
| 12 | Restzeit | uint16 | s |

Achtung „More Data“: Bit 0 = **0** bedeutet, die Geschwindigkeit **ist** enthalten.

## Control Point (`0x2AD9`)

| Op | Befehl | Parameter |
|---|---|---|
| `00` | Request Control | – |
| `01` | Reset | – |
| `04` | Set Target Resistance Level | uint8, Einheit 0,1 (viele Bikes erwarten trotzdem die Stufe direkt) |
| `05` | Set Target Power | sint16 W |
| `07` | Start/Resume | – |
| `08` | Stop/Pause | uint8 (1 = Stop, 2 = Pause) |
| `11` | Indoor Bike Simulation | Wind sint16 (0,001 m/s), Steigung sint16 (0,01 %), Crr uint8 (0,0001), Cw uint8 (0,01 kg/m) |

Antwort: `80 <op> <ergebnis>`; `01` = Erfolg, `02` = nicht unterstützt, `03` = ungültiger Parameter, `04` = fehlgeschlagen, `05` = **Control not permitted** (dann erneut `00`).

## Wie QZ Widerstand an FTMS-Bikes sendet

Je nach Modell (Flags im Treiber):
- **Standard:** als **Simulation** `11 00 00 <Stufe×10 LE16> 28 19` – d. h. die gewünschte Stufe wird als „Steigung“ übertragen (Crr 0,0040, Cw 0,25).
- **„Resistance-Level-Modus“** (Domyos, 3G Cardio, JFBK5.0 u. a.): `04 <Stufe>` (1 Byte; bei 3G Cardio RB, SL010, MRK-S36C ×10).
- **Zweibyte-Variante** (JFBK5.0, Elite Direto XR, YPBM, FIT_BK, Zipro Rave, SpeedRaceX, MRK-S28, USDC-D700, FS-YK): `04 <Stufe×10 LE16>`.
- **MOK Fitness S10 Ultra:** lehnt `04` ab; stattdessen auf Dienst-Characteristic `0xFFF2`: `AF 05 04 <Stufe> AA`.
- Kann das Bike kein ERG, aber Steigung: QZ übersetzt die gewünschte Stufe über eine gelernte Stufe→Steigung-Tabelle.

**Wenn Zwift direkt über QZ steuert, reicht QZ die Control-Point-Befehle meist unverändert durch** (bei Gängen mit angepasster Steigung).

## Empfehlung für uns

1. `0x2ACC` lesen und daraus Fähigkeiten ableiten (Power ja/nein, ERG ja/nein, Widerstand ja/nein) – statt Namenslisten.
2. Namensliste nur für bekannte Abweichungen pflegen.
3. Bikes ohne Leistung (Bit 6 nie gesetzt) → Schätzung aus Stufe + RPM.
