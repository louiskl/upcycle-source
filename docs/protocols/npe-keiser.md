# NPE CABLE (Brücke) und Keiser M3i (Broadcast) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten. Zwei verwandte Fälle: Beide Geräte liefern Daten ohne eigenes Steuerprotokoll.

---

## A) NPE CABLE (Brücke für Studio-Bikes)

### Erkennung

| Name | Bedingung |
|---|---|
| beginnt mit `>CABLE` | – |
| `MD` + 5 Zeichen (genau 7) | – |
| `BIKE` + 2 Zeichen (genau 6, z. B. `BIKE 3`) | nur wenn **keine** IC5/IC8- und keine Technogym-Option gesetzt ist |

Bei `BIKE …`-Namen aktiviert QZ zusätzlich das Lesen des ICG-Rahmens (unten).

### GATT

QZ abonniert alle Notify/Indicate-Characteristics. Ausgewertet:

| Quelle | Inhalt | Spec |
|---|---|---|
| CSC `0x2A5B` | Kadenz | `csc.md` |
| Cycling Power `0x2A63` | Leistung (sint16 LE, Byte 2–3) | `cps.md` |
| Heart Rate `0x2A37` | Puls = Byte 1 | |
| Indoor Bike Data `0x2AD2` | Standard-FTMS-Felder | `ftms.md` |
| Nordic UART Notify `6E400003-…` (nur `BIKE …`) | 20-Byte-Pakete mit `FF 1F` am Anfang: **Byte 15 = Widerstandsstufe** | wie Flywheel/ICG |

Kein Init, kein Polling, **kein Widerstand setzbar**.

Geschwindigkeit, wenn nur Kadenz kommt: RPM × Nutzerfaktor (oder aus Leistung).

### Bewertung

Mit generischen CPS/CSC/FTMS-Parsern praktisch kostenlos (Aufwand S).

---

## B) Keiser M3i (nur Werbedaten, keine Verbindung)

### Erkennung

Name beginnt mit `M3` **und** die Herstellerdaten der Werbung lassen sich wie unten parsen. Optional: Nutzer wählt eine **Bike-ID** (0–255); dann nur Werbung mit passender `system_id` annehmen (wichtig im Studio mit vielen Bikes).

### Transport

Das M3i **sendet nur Werbepakete** (Advertising) – es gibt **keine GATT-Verbindung**. Auf iOS: dauerhaft scannen mit „Duplikate erlauben“ und die **Manufacturer Data** (`CBAdvertisementDataManufacturerDataKey`) jeder Werbung auswerten. QZ erklärt das Bike nach **5 s** ohne Werbung für getrennt und startet den Scan bei Ende neu.

### Herstellerdaten (4–19 Byte)

Beginnt das Feld mit `02 01` (Firmenkennung, so wie iOS sie liefert), diese 2 Byte überspringen. Danach (Offsets ab hier):

| Offset | Inhalt | Kodierung |
|---|---|---|
| 0 | Firmware-Hauptversion | muss **`06`** sein, sonst verwerfen |
| 1 | Unterversion | |
| 2 | Datentyp | |
| 3 | **Bike-ID** (`system_id`) | |
| 4–5 | Trittfrequenz | LE16, **÷10** |
| 6–7 | Puls | LE16, **÷10** |
| 8–9 | **Leistung** | LE16, W |
| 10–11 | Kalorien | LE16 |
| 12, 13 | Zeit | Minuten, Sekunden |
| 14–15 | Distanz | LE16; Bit 15 gesetzt → `(Wert & 7FFF)/10` km, sonst `/10` **Meilen** |
| 16 | Gang (≈ Widerstand) | nur bei Unterversion ≥ `21` |

Nach dem Versionsbyte müssen noch mindestens 14 Byte folgen.

### Auswertung (QZ)

- Geschwindigkeit berechnet QZ aus den Distanz-Deltas (gepuffert), alternativ aus der Leistung.
- **Pause-Erkennung:** 8 aufeinanderfolgende Pakete mit gleicher Zeit **oder** 10 s ohne Änderung → Pause.
- Puls nur > 5 bpm (Rohwert > 50) übernehmen.
- Springt die Zeit zurück (neue Sitzung am Bike), Offsets für Zeit/Distanz/Kalorien neu setzen.

### Bewertung

Nur lesen, echte Watt. Auf iOS machbar (Werbedaten sind lesbar), Aufwand M wegen Scan-Dauerbetrieb und Studio-ID-Wahl.

## Quellen
- `src/devices/npecablebike/npecablebike.cpp`
- `src/devices/m3ibike/m3ibike.cpp`, `.h`
- `src/devices/bluetooth.cpp` ~840 (M3i), ~1896 (NPE)
