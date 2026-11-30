# Treiber-Abgleich mit QZ (30.11.2026, Runde 1–3: alle 33 Treiber)

Vergleich unseres Codes mit QZ `9152fd7` (Startsequenz, Abfrage, Byte-Positionen, Umrechnung, Modellvarianten)
plus QZ-GitHub-Issues. 🟢 an echter Hardware bestätigt · 🟡 deckungsgleich mit QZ (QZ hat Nutzer damit) · ⚪ nicht geprüft.

| Marke / Treiber | Ampel | Ergebnis |
|---|---|---|
| PitPat / DeerRun | 🟢 | Louis' Bike. Strecke jetzt aus Tempo (Byte 7–8 war kein Zähler). |
| FTMS (Standard) | 🟢 | an Hardware geprüft. |
| Schwinn 170/270 | 🟡 | nach verifiziertem Protokoll (ha-schwinn-bike) neu; QZ lag hier teils falsch. Wartet auf Jims Fahrt. |
| FitShow (Merach MRK, VirtuFit, Toorx H9110, FS-) | 🟡 | Start, Widerstand (alle 32 Stufen), Paket identisch. **Fix:** Tempo fehlte → Tempo/Strecke blieben 0. |
| Merach über FTMS (S28, S36C) u. a. | 🟡 | **Fix:** QZs Stufenmodus + Stufenbereiche übernommen (S28 ließ sich sonst nicht steuern, QZ #4196). Offen: S26C meldet falsche Watt (QZ rechnet Stufe × Kadenz × 1,16). |
| Domyos (alt, F0) | 🟡 | identisch. **Fix:** Strecke aus Tempo wie QZ. QZ-Issues: EB900B über FTMS teils instabil. |
| Yesoul (alt) | 🟡 | identisch (nur lesen, echte Watt). **Fix:** Strecke aus Tempo. |
| Echelon | 🟡 | identisch. **Fix:** Leistung aus QZs gemessener Tabelle statt Faustformel (war ~2× zu hoch). |
| Sportstech | 🟡 | identisch (Watt vom Bike, 23 Stufen). |
| Sole | 🟡 | identisch (Meilen). **Fix:** Strecke aus Tempo. QZ hat bei Watt einen Vorzeichen-Fehler, wir nicht. |
| Nautilus | 🟡 | identisch, richtige Steuer-Characteristic. |
| Skandika | 🟡 | **Fix (Runde 2):** 11-stellige `HT…`-Namen (z. B. X-2000 Foldaway) nutzen bei QZ standardmäßig das X-2000-Protokoll (andere Startsequenz, 6-Byte-Stufenpakete, Typen 20/30) – bei uns kamen dort nur Nullen an. |
| Kettler Ergo C12 | 🟡 | identisch (Herstellerkennungen 638A…, Leistung, Strecke vom Gerät). |
| Toorx / iConsole | 🟡 | 7 Varianten identisch. QZ kennt ~20; die übrigen (Hertz, Enerfit, JLL, Fytter, Asviva, Hop-Sport, SRX-500, Taurua) wählt der QZ-Nutzer per Einstellung, am Namen nicht erkennbar. Hammer `HAMMER …` läuft auch bei QZ über FTMS. |
| Sportsplus / Carefitness / CardioFit | 🟡 | alle drei Varianten identisch (inkl. BCD-Werten). |
| Ultrasport X-Bike | 🟡 | identisch; Tempo leitet auch QZ ab (jetzt zentral bei uns). |
| Horizon GR7, Flywheel | 🟡 | identisch. |
| Keep, Lifespan, Pafers, Inspire, Chrono, Volava, XCX, MePanel, MCF | 🟡 | Runde 3: Byte-Positionen, Umrechnungen und Startsequenzen identisch mit QZ. |
| Apex (WLT8266BM) | 🟡 | identisch (Stufe 33 − Rohwert, Kadenz × 2). QZs Sonderweg über einen Streckenzähler ist dort inzwischen abgeschaltet. |
| NPE CABLE | 🟡 | **Fix (Runde 3):** QZ ordnet auch „BIKE 1“, „BIKE 2“ … (6 Zeichen) zu und liest deren Stufe über den Nordic-UART (`FF 1F`, Byte 15) – ergänzt. |
| Technogym, CycleOps, BKOOL | 🟡 | Steuerbefehle und Init-Pakete wie QZ (Smart-Trainer, nicht unsere Kernzielgruppe). |

Muster: QZ vertraut Strecken-Feldern im Paket fast nie und leitet Tempo ab, wo keins kommt. Beides fehlte bei uns –
jetzt zentral im BikeManager gelöst (Strecke aus Tempo, Tempo aus Kadenz, wenn das Bike nichts meldet).
