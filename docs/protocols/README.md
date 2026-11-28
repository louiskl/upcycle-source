> **Quelle / Source:** Diese Protokoll-Notizen stammen größtenteils aus dem Quellcode von [qdomyos-zwift (QZ)](https://github.com/cagnulein/qdomyos-zwift) von Roberto Viola und den QZ-Mitwirkenden (GPL-3.0). Most notes here are derived from QZ's source code.

# Bike-Protokolle – quellenbasierte Übersicht aus qdomyos-zwift

> **Aktueller Teststand:** Diese Forschungsnotizen beschreiben den Stand vom 25.11.2026. Den späteren Hardware-Teststand und seine Grenzen dokumentiert [TESTING.md](../TESTING.md). Protokollanalyse ist keine Bestätigung aller genannten Modelle.


Stand: 25.11.2026. Quelle: QZ-Quellcode Commit `9152fd7` (21.08.2026) und die installierte QZ-App 2.21 (Build 1448), statisch mit REA geprüft.

**Ziel der bisherigen Arbeitsweise:** Protokoll-Fakten (UUIDs, Bytes, Formeln, Abläufe) in eigenen Worten dokumentieren und daraus implementieren, ohne QZ-Code oder Kommentare zu kopieren. Das ist eine Projektvorgabe, kein abgeschlossener Herkunfts- oder Lizenznachweis. Die Notizen wurden aus QZ-Quellcode erstellt. Auch die Bezeichnung „Clean-Room“ in einzelnen älteren Dateien belegt keine unabhängig abgeschirmte Entwicklung. Vor Veröffentlichung sind Implementierungen, übernommene Tabellen/Abläufe und jeweilige Rechte konkret zu prüfen.

## Dateien

| Datei | Inhalt |
|---|---|
| [ftms.md](ftms.md) | Generischer FTMS-Treiber (deckt ~100 Bike-Namen ab) |
| [domyos.md](domyos.md) | Domyos/Decathlon (proprietär **und** FTMS-Variante) |
| [yesoul.md](yesoul.md) | Yesoul (alt proprietär, neu FTMS) |
| [echelon.md](echelon.md) | Echelon Connect Sport / EX (inkl. Sperr-Problem) |
| [sportstech.md](sportstech.md) | Sportstech EW-BK / AF7019 / ESX500 |
| [renpho.md](renpho.md) | Renpho AI Bike (FTMS mit Eigenheiten) |
| [keep.md](keep.md) | Keep C1 (zwei Protokollgenerationen) |
| [schwinn.md](schwinn.md) | Schwinn 170/270 (proprietär) und IC4/IC8/C6 (FTMS, nur lesen) |
| [fitplus.md](fitplus.md) | FitShow-Familie: Merach MRK, VirtuFit, Sportstech SX600, Toorx H9110 |
| [snode.md](snode.md) | Snode / `TF-`-Bikes (minimales FTMS) |
| [lifespan.md](lifespan.md) | Lifespan Bike (Frage-Antwort-Polling) |
| [virtual-devices.md](virtual-devices.md) | Wie QZ sich Zwift & Co. präsentiert: FTMS, CPS, CSC, Zwift Hub/Play, DirCon, OpenBikeControl |
| [power-and-erg.md](power-and-erg.md) | Watt-Schätzung, ERG, Steigung → Widerstand, virtuelle Gänge |
| [cps.md](cps.md), [csc.md](csc.md) | Standard Cycling Power / Speed & Cadence (Empfängerseite) |
| [toorx.md](toorx.md) | Toorx / iConsole / TRX AppGate (viele Marken, Geräte-ID-Tabelle) |
| [sole.md](sole.md), [sportsplus.md](sportsplus.md), [skandika.md](skandika.md), [ultrasport.md](ultrasport.md), [pafers.md](pafers.md) | weitere proprietäre Heimtrainer |
| [nautilus.md](nautilus.md), [flywheel.md](flywheel.md), [mcf.md](mcf.md), [inspire.md](inspire.md), [chrono.md](chrono.md), [apex.md](apex.md), [mepanel.md](mepanel.md), [volava.md](volava.md), [xcx.md](xcx.md) | proprietäre Bikes, meist nur lesen |
| [technogym.md](technogym.md), [horizon-gr7.md](horizon-gr7.md), [kettler-c12.md](kettler-c12.md) | Studio-/Premium-Bikes |
| [kinetic.md](kinetic.md), [cycleops.md](cycleops.md), [bkool.md](bkool.md) | Smart-Trainer mit eigenem Steuerprotokoll |
| [npe-keiser.md](npe-keiser.md) | NPE-CABLE-Brücke, Keiser M3i (Werbedaten) |
| [ifit.md](ifit.md) | ProForm / NordicTrack / Freemotion (iFit, Teil-Spec) |

PitPat/DeerRun S500 ist bereits in `PitPatBridge/Bike/PitPatDriver.swift` umgesetzt und hier nicht erneut beschrieben.

## Legende

- **In Upcycle:** ✅ umgesetzt (Beta = nach Spec, nicht an echter Hardware geprüft) · 🟡 teilweise · – noch nicht

- **Watt:** `echt` = Bike misst/meldet Leistung · `geschätzt` = aus Stufe + Trittfrequenz · `Puls` = QZ schätzt aus Herzfrequenz (für uns: eigenes Modell nötig)
- **Widerstand setzbar:** ja / nein (manueller Knopf) / eingeschränkt
- **Aufwand für uns** (mit vorhandener PitPat-Architektur): **S** ≤ 1 Tag · **M** 2–4 Tage · **L** ≥ 1 Woche oder Gerätetest zwingend
- **Tiefe:** `Spec` = eigene Datei mit Bytes · `Scan` = nur aus automatischer Durchsicht der QZ-Treiber, nicht im Detail verifiziert

---

## (a) Standard-FTMS-Bikes

Ein Treiber nach [ftms.md](ftms.md) deckt alle ab. Erkennung in QZ über den BLE-Namen (Auswahl; Großschreibung, „beginnt mit“, sofern nicht anders angegeben). Besser für uns: **jedes Gerät, das `0x1826` bewirbt**, als FTMS-Kandidat behandeln und Fähigkeiten aus `0x2ACC` lesen.

| Hersteller / Modell | Namensmuster | Watt | Widerstand | Aufwand | Tiefe | In Upcycle |
|---|---|---|---|---|---|---|
| **Domyos (neu)** | `DOMYOS-BIKING-`, `Domyos-Bike` mit `0x1826` | Puls/geschätzt (Bike sendet keine Watt) | ja, Stufe 1–32, max. 1×/1,5 s | M | Spec | ✅ Beta – FTMS-Quirk (Stufe 1–32 direkt, 1,5 s, 3 s Backoff) |
| **Yesoul (neu)** | `YS_C1_`, `YS_G1_`, `YS_M1P_`, `YS_G1MPLUS`, `YS_G1MMAX`, `YS_A`, `YSV1`, `YSV`+9 | echt | laut FTMS-Feature | S | Spec | ✅ FTMS (Standard) |
| **Renpho** | `RQ`+3, `R-Q…` | echt | ja (Stufe×2), echtes ERG | M | Spec | ✅ Beta – FTMS-Quirk (halbe Stufen, ERG, Wake-up, Dauer-Senden) |
| **Snode** | `TF-…` (nicht `TF-T`), `FS-` (Option) | echt | nur durchgereicht | S | Spec | ✅ Beta – FTMS-Quirk (nur lesen) |
| **Schwinn IC4/IC8, Bowflex C6** | `IC BIKE`, `C7-` (≠17 Zeichen), `C9/C10` | echt | nein | S | Spec | ✅ Beta – FTMS-Quirk (nur lesen) |
| Zwift Hub | `ZWIFT HUB` | echt | ja, ERG | S | Scan | ✅ FTMS (Standard) |
| Merach (FTMS-Modelle) | `MERACH-MR667-`, `MERACH-667-`, `MRK-S26S-`, `MRK-S26C-`, `MRK-S28-`, `MRK-S38-` | echt/meist | ja | S | Scan | ✅ FTMS (MRK-S28: Zweibyte-Quirk) |
| Wattbike | `WATTBIKE` | echt | ja | S | Scan | ✅ FTMS (Standard) |
| Stages Bike, Elite Direto X, Elite Suito, JetBlack, Van Rysel RCR (Decathlon), Tacx Smart Bike | `STAGES BIKE`, `DIRETO X`, `SUITO`, `RCR-`, `TACX SMART BIKE` … | echt | ja | S | Scan | ✅ FTMS (Standard) |
| Bodytone | `DS25-`, `DU30-`, `DS60-` | ? | ? | S | Scan | ✅ FTMS (Standard) |
| Toputure, Cecotec, Sole SB700, Rogue Echo, Sprint XBR555, Pro FlexBike, Nexgim, iFit-fremde Spinbikes | `TOPUTURE-`, `CECOTEC`, `DT-`(≥14), `ECHO_BIKE_`, `XBR55`, `FLXCY-`, `QB-WC01` | ? | ? | S | Scan | ✅ FTMS (Standard) |
| Weitere Namen | `DHZ-`, `MKSM`, `3G CARDIO `, `MAGNUS ` (mit FTMS), `HAMMER `, `EW-JS-`, `URSB`+3, `DBF`+3, `KSU`+4, `BIKE-`, `M9-`, `SPAX-BK-`, `VOLT`(4), `VICTORY`, `ZYCLEZBIKE`, `ZBIKE2.0`, `WAVEFIT-`, `KETTLERBLE`, `JAS_C3`, `SCH_190U`, `SCH_290R`, `RAVE…`, `F…ARROW`, `ICSE`(4), `TUO`(3), `FLX`(10), `CSRB`(11), `BIKZU_`, `WLT8828`, `HARISON-X15`, `FEIVON V2`, `JUSTO`, `MYCYCLE `, `T2 `, `S18` (exakt), `RC-MAX-`, `TPS-SPBIKE-2.0`, `NEO BIKE SMART`, `NEO BIKE PLUS `, `ZDRIVE`, `TUNTURI E60-`/`F40-`, `JFBK5.0`, `JFBK7.0`, `NEO 3M `, `SPEED RACE S`, `SPEEDRACEX`, `POOBOO`, `ZYCLE ZPRO`, `SM720I`, `H9115 LYON`, `AVANTI`, `T300P_`, `T200_`, `BZ9110 `, `CFC`(14), `TITAN 7000`, `LYDSTO`, `CYCLO_`, `SL010-`, `EXPERT-SX9`, `ROBX`, `ORLAUF_ARES`, `SPEEDMAGPRO`, `SMARTBIKE-`, `D500V2`, `FBIKE-HEAVY-PRO`, `L-`(11), `DMASUN-…-BIKE`, `VFSPINBIKE`, `RIVO COG`, `BESP-`, `GLT`/`SPORT01-` (mit FTMS), `FS-YK-`, `T600E_`, `SPEEDBIKE S2`, `B56-`, `ZUMO`, `XS08-`, `B94`, `D2RIDE`, `USDC-D700-`, `SMB1`, `UBIKE FTMS`, `INRIDE`, `INCONDI`, `YPBM`(10), `DI`(2), `MOK`-Modelle | meist echt | meist ja | S je Gerät (Quirk-Flags) | Scan | ✅ FTMS (D500V2/USDC-D700: `08 01` vor Start; JFBK5.0, YPBM, FIT_BK, … : Zweibyte-Widerstand) |

Bekannte Modell-Eigenheiten (Flags) stehen in [ftms.md](ftms.md).

Ebenfalls Standard, aber andere Dienste (in Upcycle: ✅ Beta `CyclingPowerDriver` und `CadenceSensorDriver`, nach FTMS geprüft):
- **Cycling Power (`0x1818`) / CSC (`0x1816`)** ([cps](cps.md), [csc](csc.md)) – Leistungsmesser-Bikes und Sensoren: Stages (`STAGES `), Tacx Satori, `RACER S`, Elite-Trainer, Assioma; CSC-Bikes `JOROTO-BK-`, `BGYM`(8). Watt echt (CPS) bzw. nur Trittfrequenz (CSC), kein Widerstand. Aufwand **S**.

## (b) Proprietäre BLE-Protokolle

| Hersteller / Modell | Erkennung (Name / Dienst) | Familie | Watt | Widerstand | Aufwand | Tiefe | In Upcycle |
|---|---|---|---|---|---|---|---|
| **Domyos (alt)** | `Domyos-Bike` ohne `0x1826`; Dienst `49535343-FE7D-…` | „F0“, Summen-Prüfsumme | geschätzt (Formel/Drehmoment) | ja, 1–15 | M | Spec | ✅ Beta `DomyosDriver` |
| **Yesoul (alt)** | `YESOUL`, `YS_G1M_`; `0xFFF0` | eigenes, 12-Byte-Paket | **echt** | nein | S | Spec | ✅ Beta `YesoulDriver` |
| **Echelon** | `ECH…`; `0BF669F1-…` | „F0“, Summen-Prüfsumme | geschätzt (Tabelle) | ja, 1–32 | M (L mit Entsperr-Brücke) | Spec | ✅ Beta `EchelonDriver` (Sperre nur geloggt, keine Entsperr-Brücke) |
| **Sportstech** | `EW-BK`, `AF`+5; `0xFFF0` | „F2“, Summen-Prüfsumme | **echt** | ja, 0–23 | S–M | Spec | ✅ Beta `SportstechDriver` |
| **Keep** | `KEEP_BIKE_`, `KEEP_CC_`; `0x00FF` | alt: eigenes · neu: `A5 A5`+CRC16+Protobuf | **echt** | alt nein / neu ja | L | Spec | ✅ Beta `KeepDriver` (beide Generationen inkl. Auth) |
| **Schwinn 170/270** | `SCHWINN 170/270` | eigenes, Länge-basiert | **echt** | nein | M | Spec | ✅ Beta `Schwinn170Driver` |
| **FitShow-Familie** (Merach MRK, VirtuFit, H9110, SX600, generische `FS-`) | `MRK-`, `X100-`, `H9110 OSAKA`, `FS-`; `0xFFF0` | FitShow `02 … xor 03` | echt (Merach u. a.) / Puls (generisch) | ja (außer generisch) | M | Spec | 🟡 Beta `FitShowDriver` (Merach, VirtuFit, H9110, generisch `FS-` per Status-Probe; SX600 fehlt – kein eigener Name) |
| **Lifespan Bike** | `LIFESPAN` (+ Nutzerwahl Bike/Laufband); `0xFFF0` | Frage-Antwort `A1 xx` | „echt“ (Rohwert, Formel unsicher) | nein | M | Spec | ✅ Beta `LifespanDriver` (nimmt bei `LIFESPAN` immer Bike an) |
| PitPat / DeerRun | `PitPat-S…`; Werbung `FBA0`, GATT `FBB0` | eigenes | geschätzt | ja | – (fertig) | eigene App | ✅ `PitPatDriver` (an Hardware geprüft) |
| Sole (Bikes) | `LCB`, `LCR`, `R92`; `49535343-FE7D-…` (sonst FTMS) | `5B … 5D` | **echt** | nur Tasten hoch/runter (1–40) | M | Spec [sole](sole.md) | ✅ Beta `SoleDriver` (Widerstand per Tasten-Schritten, unbestätigt) |
| Sportsplus / Carefitness | `CARDIOFIT`, `HT`+8 Ziffern, `CARE`(11); `0xFFF0` | `40 00 …` Init, Stufe im Poll | echt (Carefitness: Tabelle) | ja, 0–24 (über Poll) | M | Spec [sportsplus](sportsplus.md) | 🟡 Beta `SportsplusDriver` (ohne 9600IE – nur per Option) |
| Skandika Wiri / X-2000 / Morpheus | `BFCP`, `HT`(11/12); `0xFFF0` | wie Sportsplus, BCD-Werte | echt (X-2000: nein) | ja, 1–32 (über Poll) | M | Spec [skandika](skandika.md) | 🟡 Beta `SkandikaDriver` (ohne X-2000 – nur per Option) |
| Ultrasport X-Bike | `X-BIKE`; `0xFFF0`/`FFF6` | eigenes, 18 Byte | **echt** | **nein** | S | Spec [ultrasport](ultrasport.md) (RPM-Byte unbestätigt) | ✅ Beta `UltrasportDriver` (RPM-Byte unbestätigt) |
| Apex | `WLT8266BM`; `0xFFF0` | `AA 55 …` / `EB …` | geschätzt (Tabelle) | **nein** | S | Spec [apex](apex.md) | ✅ Beta `ApexDriver` |
| MePanel | `MEPANEL`; `0xFFF0` (FFF1 = Write) | Typ-Byte + BE16 | **echt** | **nein** | S | Spec [mepanel](mepanel.md) | ✅ Beta `MePanelDriver` |
| Pafers | `PAFERS_` (Bike-Modus); `72D70001-…` | `55 …` | **echt** | ja, 1–24 | S–M | Spec [pafers](pafers.md) | ✅ Beta `PafersDriver` (nimmt bei `PAFERS_` immer Bike an) |
| Toorx / iConsole / TRX AppGate | `TC`+3 Ziffern, `TOORX`, `I-CONSOLE+`, `ICONSOLE+`, `FITHIWAY`, `PASYOU-`, `VIRTUFIT`, `IBIKING+`, `DKN MOTION`, `REEBOK`, `TUN `, `ADIDAS`+Ziffern … | `F0 … sum`, Geräte-ID je Hersteller | **echt** (meist) | ja, 1–32 | M | Spec [toorx](toorx.md) | 🟡 Beta `ToorxDriver` (TC, Tunturi, Fithiway, Bikzu, Pasyou, iBiking, VirtuFit, Adidas; `TOORX`/`ICONSOLE+`/`REEBOK`/`DKN` brauchen Nutzerwahl) |
| ProForm / NordicTrack / Freemotion (iFit BLE) | `I_EB`, `I_SB`, `…_IFIT_BIKE`; `00001533-1412-…` | iFit, gestückelt, Summen-Prüfsumme | echt | ja | L | Spec [ifit](ifit.md) (Teil: Standardmodell; Modell-Mitschnitte fehlen) | – (Poll-Bytes je Modell fehlen) |
| Nautilus Bike | `NAUTILUS B`; 3 mögliche Dienste | eigenes, 14/20 Byte | **echt** | nein | S | Spec [nautilus](nautilus.md) | ✅ Beta `NautilusDriver` |
| Flywheel / Life Fitness IC5/IC8 | `Flywheel`, `BIKE`+n (Option); Nordic UART | ICG `FF … 55`, XOR | **echt** | nein | M | Spec [flywheel](flywheel.md) | 🟡 Beta `FlywheelDriver` (`Flywheel`; `BIKE n` braucht Nutzerwahl) |
| MCF | `MCF-`; Nordic UART | `F9 …`, Summe | **echt** | nein | S | Spec [mcf](mcf.md) | ✅ Beta `MCFDriver` |
| Inspire | `IC`+6 (8 Zeichen); `7EE7E1FA-…` | nur Notify, 8 Byte | geschätzt (Formel) | nein | S | Spec [inspire](inspire.md) | ✅ Beta `InspireDriver` |
| Chrono | `CHRONO `; `A026EE07-…` | nur Notify, 19 Byte | **echt** | nein | S | Spec [chrono](chrono.md) | ✅ Beta `ChronoDriver` |
| Technogym | `MYCYCLING`, `BIKE `+Zahl (Option) | CPS + eigene Steuer-Characteristic | **echt** | ja (Stufe/Steigung/ERG) | M | Spec [technogym](technogym.md) | 🟡 Beta `TechnogymDriver` (`MYCYCLING`; `BIKE n` braucht Nutzerwahl) |
| Horizon GR7 | `JFIC` | FTMS oder `FFF3/FFF4` | echt (mit FTMS) | ja (als Simulation) | S–M | Spec [horizon-gr7](horizon-gr7.md) | ✅ Beta `HorizonGR7Driver` |
| Kettler C12 | `ERGO C12`, `KETTLER C12` | eigenes + CPS/CSC | **echt** | ERG (0–250 W) | M | Spec [kettler-c12](kettler-c12.md) | ✅ Beta `KettlerC12Driver` (nur ERG) |
| Kinetic Smart Control | `SMART CONTROL`; `E9410200-…` | Kinetic, Hash-verschleiert | **echt** | ja (ERG/Bremse/Simulation) | M – **blockiert** (Hashtabelle fehlt) | Spec [kinetic](kinetic.md) | – (blockiert: Hashtabelle unvollständig) |
| CycleOps Phantom | `INDOORCYCLE`, `MAGNUS ` ohne FTMS | CPS/CSC + `00 10 …`-Control-Point | **echt** | ERG | M | Spec [cycleops](cycleops.md) | ✅ Beta `CycleOpsDriver` |
| Volava | `XQ`(12) | `AA … sum` | **echt** | nein | S | Spec [volava](volava.md) | ✅ Beta `VolavaDriver` |
| XCX | `XCX-` (vor FTMS prüfen!) | `FA 05 …` auf FFF6 | echt (≤ 255 W gesichert) | nein | S | Spec [xcx](xcx.md) | ✅ Beta `XCXDriver` |
| BKOOL | `BKOOLSMARTPRO`, `BKOOLFBIKE`, `BKOOLFITNESSBIKE` | ANT+-FE-C-Seiten über BLE + CPS | **echt** | ERG + Steigung | M | Spec [bkool](bkool.md) | ✅ Beta `BkoolDriver` |
| Wahoo KICKR (Legacy), Tacx Neo (FE-C über BLE) | `KICKR …`, `TACX `, `THINK …` | Smart-Trainer-Protokolle | echt | ja | M | Scan – Zielgruppe hat meist schon Zwift-Support | – |
| NPE CABLE, Keiser M3i | `>CABLE`, `MD`(7), `BIKE`(6); Keiser `M3` per Werbedaten | Brücke (CPS/CSC/FTMS) / Broadcast | **echt** | nein | S / M | Spec [npe-keiser](npe-keiser.md) | 🟡 Beta `NPECableDriver` (`>CABLE`, `MD`; Keiser M3i fehlt – braucht Werbedaten-Empfang im BikeManager) |
| iConcept / BH Dualkit | `BH DUALKIT`, `BH-` | vermutlich Bluetooth Classic | – | – | L/unklar | Scan | – |

## (c) Auf iOS nicht (sinnvoll) machbar

| Gerät | Grund |
|---|---|
| ANT+-Bikes (`antbike`, `android_antbike`) | iPhone hat kein ANT+ |
| Computrainer, Kettler USB, Freebeat (seriell) | USB/Seriell, auf iOS nicht ansprechbar |
| Peloton Bike | QZ liest auf Android per ADB/Bildschirm-OCR |
| NordicTrack/ProForm iFit per ADB | Android-Debugging nötig |
| ProForm Wi-Fi / Telnet (`proformwifibike`, `proformtelnetbike`) | Netzwerk-Zugriff auf die Konsole; technisch auf iOS möglich, aber nur für gerootete/gehackte Konsolen – Nische, nicht empfohlen |
| `fakebike` | Testgerät |

## Zählung

- QZ enthält **52 Bike-Treiberordner** (`src/devices/*bike*`, plus Tacx Neo 2 separat), dazu ~100 FTMS-Namensmuster im generischen Treiber.
- **Standard-basiert (eine Implementierung):** FTMS, CSC, CPS, Zwift Hub, Schwinn IC4, Snode – 6 Treiber, die zusammen über 100 Modellnamen abdecken.
- **Proprietär und auf iOS machbar:** **36 Treiber** (inkl. PitPat, Renpho-Sonderfall; iConcept/BH unsicher).
- **Nicht machbar:** 10 Treiber (ANT+ ×2, USB/Seriell ×3, ADB ×2, Wi-Fi/Telnet ×2, Fake).

## Empfohlene Reihenfolge

1. **Generischer FTMS-Treiber** (ftms.md) inkl. Quirk-Flags für Domyos-neu, Renpho, Snode, Schwinn IC4 – größter Hebel, deckt auch neue Domyos- und Yesoul-Modelle ab.
2. **Domyos alt (F0-Protokoll)** – Zeitfenster Decathlon, gut dokumentiert.
3. **Echelon** – große Nutzerbasis mit Abo-Frust; Sperr-Hinweis von Anfang an einplanen.
4. **Sportstech EW-BK** – einfach, echte Watt, steuerbar.
5. **Yesoul alt** – sehr einfach (nur lesen).
6. **FitShow-Familie** (Merach zuerst).
7. **Schwinn 170/270**, **Lifespan**, **Keep** – nach Gerätetest.

Alles Weitere nach Nachfrage (Diagnose-Bildschirm „unbekanntes Gerät gefunden“ sammelt Namen + Dienste).

## Offene Punkte / Unbekanntes

- Kein Treiber wurde an echter Hardware geprüft; alle Specs beruhen auf QZ-Quellcode.
- Laufzeit-Beobachtung von QZ (Werbung, gesendete Bytes) wurde nicht gemacht: braucht einen BLE-Sniffer oder ein zweites Gerät und ein echtes Bike. Ein nativer Disassembler (Ghidra/Hopper) ist **nicht nötig**, weil der Quellcode vollständig vorliegt und der ausgelieferte Build per String-Abgleich dazu passt.
- Echelon-Entsperrung, Keep-Auth-Werte, FitShow-Zusatzbyte und Lifespan-Wattformel sind als „unbekannt“ markiert.
