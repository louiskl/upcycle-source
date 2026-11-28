# Renpho (AI Bike / R-Q-Serie) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

- Name `RQ` + 3 Zeichen (Länge 5), oder `R-Q…` (Länge > 6)
- QZ nutzt denselben Treiber auch für `SCH130…` und (Option) `TOORX` – das sind keine Renpho, aber FTMS-Geräte mit ähnlichem Verhalten.

## Protokoll: FTMS mit Eigenheiten

Grundlage ist Standard-FTMS (`ftms.md`): Service `0x1826`, Indoor Bike Data `0x2AD2` (Notify), Control Point `0x2AD9` (Write/Indicate). QZ entdeckt alle Dienste und behandelt FTMS (`0x1826`) und CSC (`0x1816`) gesondert; Messwerte werden nur aus `0x2AD2` gelesen.

### Init

1. `00` – Request Control
2. `07` – Start/Resume
3. `11 00 00 F3 00 28 33` – Simulationsparameter (Wind 0, Steigung 2,43 %, Crr 0,0040, Cw 0,51). Laut QZ nötig, damit das Bike „aufwacht“.

### Telemetrie (`0x2AD2`) – Abweichung vom Standard

Standard-Parsing nach Flags (siehe `ftms.md`) mit einer Ausnahme:
- **Widerstand:** gemeldeter Wert **÷ 2** = Stufe (Renpho zählt halbe Stufen). Max. Stufe 80.
- Es gibt Geräte, die doppelt zählen (QZ-Option „double resistance“) – dann nicht teilen.
- Leistung, Trittfrequenz (÷2), Geschwindigkeit (÷100) wie Standard. **Echte Leistung vorhanden.**

### Widerstand setzen

`04 <Stufe × 2>` (1 Byte). Bei „double resistance“: `04 <Stufe>`.

Achtung: Renpho vergisst den Widerstand offenbar. QZ sendet bei aktivem Widerstandsziel den Wert **bei jedem Update-Tick erneut** („renpho forever“) – solange keine FTMS-App (Zwift) direkt steuert.

### ERG / Zwift

- **Ziel-Leistung:** Das Bike kann ERG selbst. QZ schickt `05 <Watt LE16>` direkt. Optional korrigiert QZ mit einem externen Leistungsmesser (Faktor aus 5-s-Mittelwert).
- **Durchreichen:** Wenn Zwift/MyWhoosh mit QZs virtuellem FTMS verbunden ist, **reicht QZ deren Control-Point-Befehle unverändert ans Bike durch** (ERG `05`, Simulation `11`). Ausnahmen:
  - Bei virtuellen Gängen wird die Steigung in `11` um `Gang × 50` (also 0,5 % je Gang) erhöht.
  - Option „Knob gears“: Statt `11` durchzureichen, rechnet QZ selbst eine Stufe aus der Steigung (Formel in `power-and-erg.md`) und erkennt Drehknopf-Änderungen des Fahrers als Gangwechsel (Abweichung muss zweimal hintereinander gleich und ≥ 0,5 sein).
- Wenn die automatische Widerstandssteuerung abgeschaltet ist, sendet QZ `08 01` (Stop/Pause).

### Peloton-Umrechnung (Info)
`P = 0.0069·s² + 0.3538·s + 24.207` (v2: `0.0283·s² + 0.6748·s + 24.518`).

## Quellen
- `src/devices/renphobike/renphobike.cpp` (`update`, `forceResistance`, `forcePower`, `ftmsCharacteristicChanged`, `characteristicChanged`)
- `src/devices/bluetooth.cpp` ~2917
