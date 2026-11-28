# Watt-Schätzung und ERG-/Widerstandssteuerung in QZ

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen. Bike-spezifische Formeln/Tabellen stehen in den jeweiligen Bike-Dateien; hier das Gemeinsame.

## 1. Woher kommen die Watt?

Reihenfolge in QZ (pro Bike):
1. **Externer Leistungsmesser** (Pedale, Stages …) gekoppelt → dessen Wert.
2. **Bike meldet echte Leistung** (Yesoul, Sportstech, Keep, Schwinn, Renpho, viele FTMS) → Bike-Wert.
3. **Modell aus Stufe + Trittfrequenz** (Domyos, Echelon, VirtuFit, PitPat …): Formel oder Tabelle, siehe Bike-Datei.
4. **Gelernte Tabelle** (`ergTable`): nur wenn ein externer Leistungsmesser *einmal* mitläuft, sammelt QZ Tripel (RPM, Watt, Stufe) und schätzt später daraus (Interpolation über RPM bei nächstliegender Stufe). Mindestens 10 Messungen je Punkt (Median).
5. **Aus Herzfrequenz** (Notlösung, z. B. Domyos-FTMS, generische FitShow):
   lineare Gerade durch zwei Nutzerpunkte (Standard: 200 W bei 150 bpm, 230 W bei 170 bpm), mindestens 50 W; ohne Puls `W = 1,2 × RPM`.
   → Für uns **nicht** empfehlenswert (falsch bei jedem, der nicht dem Standardprofil entspricht). Besser: Stufe+RPM-Modell mit Kalibrier-Assistent.

Allgemein: **Watt = 0, wenn RPM = 0.**

### Häufige Modellformen

| Form | Beispiel | Hinweis |
|---|---|---|
| Drehmoment je Stufe | `W = Nm(Stufe) × RPM / 9.5488` | physikalisch sauber (P = M·ω); Domyos 500 |
| Exponentiell | `W = (a + b·(Stufe−1)) × e^(k·RPM)` | Domyos Standard (a 10.39, b 1.45, k 0.028) |
| Polynom 2. Ordnung in Stufe und RPM | Sportstech | aus Regression |
| 2-D-Tabelle Stufe × RPM (Schritt 10) | Echelon, VirtuFit | linear zwischen Spalten, ab 100 RPM proportional |
| Peloton-Brücke (Schwinn-Formel) | Schwinn, Snode, Merach | Rückrechnung Stufe aus W, siehe `schwinn.md` |

**Empfehlung für uns:** Ein Datenmodell „Tabelle Stufe × RPM“ für alle Bikes (Formeln einmalig in Tabellen umrechnen) + Kalibrier-Gain/Offset (QZ hat `watt_gain`/`watt_offset`).

### Weitere abgeleitete Größen (QZ)

- **Kalorien:** pro Intervall `((0,048·W + 1,19) · Gewicht · 3,5 / 200) / (60000 / Δt_ms)` – d. h. MET-ähnliche Formel pro Minute.
- **Geschwindigkeit ohne Sensor:** entweder `0,37497622 × RPM` (Echelon/Yesoul) oder aus Leistung über ein Fahrphysikmodell (Option „Speed power based“).
- **Kurbel-Ereignisse für CSC/CPS:** pro Paket mit RPM > 0: Umdrehungen +1, Zeit += `1024 / (RPM/60)` (Einheit 1/1024 s).

## 2. ERG-Modus (Ziel-Leistung)

Eingang: FTMS `05 <W>` oder Zwift-Hub-Protobuf.

1. Optional `bike_power_offset` addieren.
2. Hat das Bike **echtes ERG** (Renpho, viele FTMS-Trainer): Ziel direkt ans Bike (`05`).
   Mit externem Leistungsmesser korrigiert QZ: wenn |Ziel − Ist(5-s-Mittel)| unter dem Filter liegt, Ziel um die Differenz erhöhen (einfacher I-Anteil).
3. Sonst **Stufensuche**: `resistanceFromPowerRequest(Ziel)` = kleinste Stufe `i` mit `W(i, RPM) ≤ Ziel ≤ W(i+1, RPM)`; darunter 1, darüber Max. Bei RPM 0 → 1.
4. **Hysterese:** neue Stufe nur, wenn aktuelle Leistung mehr als **10 W** (Standard, je Richtung einstellbar) vom Ziel abweicht.
5. Ergebnis wird auf `zwift_erg_resistance_down … up` geklemmt (Standard 0 … 999, also aus).

Weil die Suche bei jeder neuen Trittfrequenz neu läuft, entsteht ein einfacher Regelkreis: Fahrer tritt schneller → W(Stufe) steigt → kleinere Stufe.

Sportstech ESX500 hat zusätzlich „Anti-Hängen“: liegt die Leistung > 2,5 s mehr als 8 W unter dem Ziel, eine Stufe höher.

## 3. Simulationsmodus (Steigung → Stufe)

Eingang FTMS `11`: Steigung `g` in 0,01 % (sint16), Crr, Cw.

**QZ-Standardformel für Widerstandsbikes:**

```
Stufe = round( (g × 1,5 / 100) × Gain ) + Offset + 1 + CRR_Offset + CW_Offset
```
- Standard: `Gain = 1,0`, `Offset = 4` → 0 % ≈ Stufe 5, 10 % ≈ Stufe 20, −3 % ≈ Stufe 0 → wird vom Bike-Treiber auf min. 1 geklemmt.
- `CRR_Offset = (Crr − 40) × 0,05 × CRRGain`, `CW_Offset` analog (Gains standardmäßig 0 → ohne Wirkung).
- Optional: negative Steigung ×2, globaler Steigungs-Gain/Offset, Mindeststeigung.

Danach: Stufe = `Stufe × Schwierigkeit + Gang-Modifikator`, geklemmt.

**Alternative (neuer):** Steigung + aktuelle Geschwindigkeit → **Ziel-Leistung** über Fahrphysik, dann wie ERG:
```
P = m·g·v·sinθ + m·g·Crr·v·cosθ + ½·ρ·CdA·v³
```
mit m = Fahrer + Rad (Fallback 85 kg), Crr Standard 0,005, ρ 1,204, CdA 0,4 m², v aus Bike oder (unter 5 km/h) `max(0,5; 0,3 × RPM)` km/h. Grade inkl. Gang: `g + Gang/2`. Neu berechnet höchstens alle 500 ms bzw. bei Änderung ≥ 3 W. Ergebnis 0…2000 W.

## 4. Virtuelle Gänge

- Gang ist eine Zahl (Standard additiv mit Offset); Modus „Zwift-Verhältnis“ klemmt auf 1–24.
- **Wirkung bei Widerstandsbikes:** Stufe += Gang (FTMS-Bikes im Stufenmodus: Gang × 5).
- **Wirkung bei Durchreichen an FTMS-Bikes:** Steigung += Gang × 0,5 %.
- Optional eigene Tabelle „Gang | Wert“ (−100…100).
- Zwift-Übersetzungen (Gang → Verhältnis): 1 0,75 · 2 0,87 · 3 0,99 · 4 1,11 · 5 1,23 · 6 1,38 · 7 1,53 · 8 1,68 · 9 1,86 · 10 2,04 · 11 2,22 · 12 2,40 · 13 2,61 · 14 2,82 · 15 3,03 · 16 3,24 · 17 3,49 · 18 3,74 · 19 3,99 · 20 4,24 · 21 4,54 · 22 4,84 · 23 5,14 · 24 5,49.
- Gangänderung wiederholt sofort die letzte Widerstandsanfrage mit neuem Modifikator.

## 5. Manuelle Knopf-Änderungen erkennen („Gears from bike“)

Echelon, FitShow, Renpho: Wenn die gemeldete Stufe von der zuletzt angeforderten abweicht (und Abweichung < 6), interpretiert QZ das als Gangwechsel des Fahrers, statt den Widerstand zurückzustellen. Renpho: Abweichung muss zweimal gleich und ≥ 0,5 sein.

## 6. Konsequenzen für unsere App (PitPatBridge)

Unser `FTMSPeripheralManager.resistanceLevel(forGrade:)` und `resistanceLevel(forTargetWatts:)` decken Punkt 2 und 3 schon grundsätzlich ab. Übernehmenswert:
- Hysterese (±10 W) gegen Pendeln.
- Ein gemeinsames Watt-Modell-Interface je Bike (Tabelle), Kalibrier-Gain/Offset.
- Steigung→Stufe-Offset als Nutzereinstellung („Schwierigkeit“).
- Physikmodell (Abschnitt 3, Alternative) für realistischeres SIM-Gefühl.
- Puls-basierte Watt **nicht** übernehmen.

## Quellen
- `src/devices/bike.cpp` (`changePower`, `changeResistance`, `gearsModifier`, `wattFromHR`, `computeSlopeTargetPower`, `updateSlopeTargetPower`, `gearsZwiftRatio`)
- `src/characteristics/characteristicwriteprocessor.cpp` (`changeSlope`), `characteristicwriteprocessor2ad9.cpp`
- `src/ergtable.h`, `src/qzsettings.h` (Standardwerte)
