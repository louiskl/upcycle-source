# Technogym (MyCycling, Bike + Nummer) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

| Name | Bedingung |
|---|---|
| beginnt mit `MYCYCLING` | immer |
| `BIKE ` + Zahl > 0 (z. B. `BIKE 12`) | nur mit Nutzeroption „Technogym Bike“ und ohne IC5/IC8-Option |

## GATT

QZ verbindet sich mit **allen** Diensten und abonniert jede Characteristic, die Notify (CCCD `01 00`) oder Indicate (`02 00`) anbietet.

| Rolle | UUID |
|---|---|
| Messwerte | Standard **Cycling Power Measurement** `0x2A63` (Dienst `0x1818`) – siehe `cps.md` |
| Steuerung (Write) | `58094966-498C-470D-8051-37E617A13895` (herstellereigen) |

Kein Init, kein Polling.

## Telemetrie

Aus `0x2A63`: Leistung (sint16 LE, Byte 2–3), Kurbel- bzw. Rad-Umdrehungen → Trittfrequenz. Besonderheit: Hat das Paket **nur Rad-Daten** (Flag-Bit 4, ohne Bit 5), nimmt QZ die Radumdrehungen als Kurbelumdrehungen mit Zeitbasis **1/2048 s** statt 1/1024 s.

Geschwindigkeit = RPM × Nutzerfaktor (Option „Kadenz-Geschwindigkeits-Verhältnis“) oder aus der Leistung. Eine Widerstandsstufe meldet das Bike nicht; QZ zeigt die aus Watt/RPM zurückgerechnete Peloton-Stufe.

## Steuerbefehle (11 Byte, auf `58094966-…`)

| Zweck | Bytes |
|---|---|
| **Ziel-Leistung (ERG)** | `F8 01 <W LE16> E4 02 18 01 03 19 00` |
| **Widerstand / Steigung** | `F9 01 <Wert LE16> E4 02 18 01 03 19 00` |

- Widerstand: `Wert = Stufe / 3` (Stufe 1–100 nach QZ-Skala, ganzzahlig geteilt). Mit virtuellen Gängen: Stufe + 5 × Gang.
- Steigung (wenn Zwift über FTMS-Simulation steuert): `Wert = Steigung in ganzen %` (FTMS-Wert ÷100, abgeschnitten) + Gang, min. die Nutzer-Mindeststeigung. Negative Werte als Zweierkomplement.
- Ziel-Leistung aus FTMS: `W + 10 × Gang`.
- Die Bytes 4–10 (`E4 02 18 01 03 19 00`) sind fest; Bedeutung unbekannt.
- Wird der ERG-Modus beendet, sendet QZ einmal den aktuellen Widerstand per `F9`, damit das Bike aus ERG herausgeht.

## Bewertung

Echte Watt (CPS), ERG und Steigung setzbar. Aufwand M (CPS-Parser + 2 Befehle). Name `BIKE n` braucht Nutzerwahl.

## Quellen
- `src/devices/technogymbike/technogymbike.cpp`, `.h`
- `src/devices/bluetooth.cpp` ~2080
