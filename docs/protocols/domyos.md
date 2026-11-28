# Domyos (Decathlon) – Protokoll-Spezifikation

Stand: QZ-Quellcode, Commit `9152fd7` (21.08.2026). Quellenbasierte Protokollnotizen, kein übernommener Code.
Priorität: **höchste** (Domyos E-Connected wird eingestellt).

Domyos-Bikes gibt es in **zwei Generationen**, die völlig verschieden sprechen:

| Generation | Typischer BLE-Name | Erkennung | Protokoll |
|---|---|---|---|
| A – ältere Bikes (Chang-Yow/Telink-Elektronik) | `Domyos-Bike-…` | Name beginnt mit `Domyos-Bike` **und** kein FTMS-Dienst `0x1826` in der Werbung | proprietär, „F0-Protokoll“ (unten) |
| B – neuere Bikes | `Domyos-Bike-…` mit `0x1826`, oder `DOMYOS-BIKING-…` | Name + FTMS-Dienst wird beworben | Standard-FTMS mit Eigenheiten (unten, Abschnitt B) |

Namen, die mit `DomyosBridge` beginnen, ignoriert QZ (das ist Decathlons eigene Bridge). `Domyos-EL…` = Crosstrainer, `Domyos-TC…`/sonst `Domyos…` = Laufband, `DOMYOS-ROW` = Rudergerät – nicht Teil dieses Dokuments.

**Fallback-Regeln von QZ (übernehmenswert):**
- Wird Generation A angenommen, aber nach dem Verbinden fehlt der proprietäre Dienst und es gibt `0x1826` → als FTMS-Bike behandeln.
- Wird Generation B angenommen, aber nach dem Verbinden gibt es **keinen** FTMS-Dienst → als Generation A behandeln („gibt sich als FTMS aus, ist es aber nicht“).
QZ merkt sich das in einer Einstellung und verlangt einen Neustart; wir können einfach beide Pfade nach der Service-Discovery entscheiden.

---

## A. Proprietäres „F0“-Protokoll

### GATT

| Rolle | UUID |
|---|---|
| Service | `49535343-FE7D-4AE5-8FA9-9FAFD205E455` (Microchip/ISSC „Transparent UART“) |
| Write | `49535343-8841-43F4-A8D4-ECBE34729BB3` |
| Notify | `49535343-1E4D-4BD9-BA61-23C647249616` |

Ablauf: verbinden → Services entdecken → Notify per CCCD `01 00` einschalten → danach Init-Sequenz.

Hinweis: QZ unterscheidet intern zwischen „Telink“ (Bluetooth-Adresse beginnt mit `57`) und „Chang-Yow“, verwendet aber in der aktuellen Version **immer** die Chang-Yow-Sequenz. Auf iOS ist die MAC-Adresse ohnehin nicht sichtbar.

### Rahmenformat und Prüfsumme

- Jeder Befehl beginnt mit `F0`, zweites Byte = Befehlscode.
- **Letztes Byte = Summe aller vorherigen Bytes, modulo 256.**
- Befehle länger als 20 Byte werden in **zwei Writes** aufgeteilt (erste 20 Byte, dann der Rest). Der zweite Teil allein hat keine eigene Prüfsumme.
- QZ schreibt immer nur einen Befehl gleichzeitig und wartet auf eine Notification vom Bike (Antwort) oder max. **300 ms**, bevor der nächste geschrieben wird.

### Init-Sequenz (nach CCCD)

**Wiederhol-Logik (exakt wie QZ):**
- Pro Schritt: Merker „Antwort“ löschen → Befehl schreiben → warten, bis eine **Notification mit Länge ≠ 20** eintrifft oder **300 ms** vergangen sind.
- Kam keine solche Notification: **denselben Schritt sofort erneut** senden. **Kein Zähler, kein Abbruch** – QZ wiederholt unbegrenzt, bis das Bike antwortet oder die Verbindung abbricht (dann endet das Schreiben, weil der Dienst weg ist).
- Zweiteilige Schritte (8, 9, 10, 11): Teil a schreiben und nur auf die **Schreibbestätigung** warten (max. 300 ms), dann Teil b schreiben und auf die Antwort warten. Fehlt die Antwort, **beide Teile** neu senden.
- Erst wenn alle Schritte beantwortet sind, gilt die Init als fertig; vorher kein Polling.
- Warum „Länge ≠ 20“: Status- und Displayantworten sind länger als 20 Byte. Manche Konsolen schicken sie in einem Stück, andere teilen sie in ein 20-Byte-Paket plus Rest. Der Rest (≠ 20) zählt dann als Antwort.

**Für uns:** gleiche Logik, aber mit Obergrenze (z. B. 10 Versuche je Schritt, danach Verbindung trennen und Fehler melden), damit die App nicht endlos hängt.

| # | Bytes (hex) | Bedeutung laut QZ |
|---|---|---|
| 1 | `F0 C8 01 B9` | Geschwindigkeit/Steigung auf 0 |
| 2 | `F0 C9 B9` | |
| 3 | `F0 A3 93` | Start-Sequenz |
| 4 | `F0 A4 94` | |
| 5 | `F0 A5 95` | |
| 6 | `F0 AB 9B` | |
| 7 | `F0 C4 03 B7` | |
| 8a | `F0 AD FF FF FF FF FF FF FF FF FF FF FF FF FF FF FF FF 01 FF` | Teil 1 |
| 8b | `FF FF 8B` | Teil 2 – BT-Symbol auf der Konsole an |
| 9a | `F0 CB 02 00 08 FF FF FF FF FF FF FF FF FF FF FF FF FF 01 00` | |
| 9b | `00 01 FF FF FF FF B6` | „BT“-Schriftzug an |
| 10a | `F0 AD FF FF 00 05 FF FF FF FF FF FF FF 00 00 FF FF FF 01 FF` | |
| 10b | `FF FF 94` | „Start tape“ |
| (11a) | `F0 CB FF FF FF FF FF FF FF FF FF FF FF FF 01 00 14 01 FF FF` | nur wenn auf der Konsole Start gedrückt wurde |
| (11b) | `FF FF FF FF FF FF BD` | |

Wenn das Bike ein Paket mit Byte 22 = `06` (Start-Taste) meldet, schickt QZ die ganze Sequenz inkl. Schritt 11 erneut.

### Polling / Keep-alive

Takt: **300 ms**.
- Normalerweise pro Tick ein No-Op: `F0 AC 9C`.
- Etwa jede Sekunde stattdessen ein **Display-Update** (siehe unten).
- Während ein Telemetriepaket nur halb angekommen ist (siehe Split), schreibt QZ nichts.

### Telemetrie (Notify)

Nur Pakete mit **26 Byte** werden ausgewertet. Manche Bikes schicken sie in **zwei Notifications**: 20 Byte, die mit `F0 BC`, `F0 DB` oder `F0 DD` beginnen, gefolgt von 6 bzw. 7 Byte → zusammensetzen.

| Offset | Länge | Inhalt | Kodierung |
|---|---|---|---|
| 0–1 | 2 | Header, z. B. `F0 BC` | |
| 6–7 | 2 | Geschwindigkeit | uint16 **Big Endian**, ÷10 → km/h |
| 9 | 1 | Trittfrequenz | uint8, U/min |
| 10–11 | 2 | Kalorien | uint16 BE, kcal; `0xFFxx` beim Start = ungültig → 0 |
| 12–13 | 2 | Distanz | uint16 BE, ÷10 → km |
| 14 | 1 | Widerstandsstufe | uint8; Werte < 1 als 1 behandeln |
| 18 | 1 | Herzfrequenz | uint8, 0 = keiner |
| 22 | 1 | Tasten | `06` = Start gedrückt, `07` = Stopp gedrückt |
| 25 | 1 | Prüfsumme | |

**Keine echte Leistung im Paket** → Watt werden geschätzt (siehe unten).
Optional filtert QZ unplausible Trittfrequenzen über einen einstellbaren Grenzwert.

### Geteilte Pakete (Split)

Manche Konsolen schicken ein langes Paket als 20-Byte-Notification plus Rest. QZ setzt sie so zusammen:

| Erstes Paket (20 Byte) beginnt mit | Rest-Länge | Gesamt | QZ wertet aus? |
|---|---|---|---|
| `F0 BC` (Telemetrie) | 6 | **26** | ja (Tabelle oben) |
| `F0 DB` | 7 | **27** | nein – wird zusammengesetzt, dann verworfen |
| `F0 DD` | 7 | **27** | nein – wird zusammengesetzt, dann verworfen |

- Zusammensetzen nur, wenn das **vorige** Paket genau 20 Byte hatte, mit einem der drei Header begann und das neue genau 6 bzw. 7 Byte lang ist.
- Ausgewertet werden **nur Pakete mit genau 26 Byte**. Die 27-Byte-Varianten (`F0 DB`, `F0 DD`) sind laut QZ keine Telemetrie (vermutlich Antworten auf Display-/Statusbefehle); ihr Inhalt ist in QZ **nicht dokumentiert**.
- Solange nach einem 20-Byte-Teil mit einem dieser Header der Rest fehlt, schreibt QZ **nichts** (kein No-Op, kein Display, kein Widerstand), damit sich keine Antwort dazwischenschiebt.
- Eine Prüfsummenprüfung der empfangenen Pakete macht QZ nicht.

### Widerstand setzen

23-Byte-Befehl, Stufe in **Byte 10**, Prüfsumme in Byte 22, Versand in zwei Writes (20 + 3):

```
F0 AD FF FF FF FF FF FF FF FF <LV> FF FF FF FF FF FF 00 01 FF FF FF <CS>
```

Beispiel Stufe 5: `F0 AD FF FF FF FF FF FF FF FF 05 FF FF FF FF FF FF 00 01 FF FF FF 92`

- Bereich **1–15** (QZ klemmt darauf).
- QZ sendet nur, wenn Ziel ≠ aktuell gemeldete Stufe.

### Konsolen-Display beschreiben (optional, Komfort)

27-Byte-Befehl `F0 CB 03 …` (Prüfsumme in Byte 26, Versand 20 + 7). Felder:
- Byte 3 = Minuten, Byte 4 = Sekunden der Fahrzeit
- Byte 7–8 = Geschwindigkeit × Multiplikator (BE), Byte 9 = Dezimalstelle (`02` bei < 10, `01` bei < 100, sonst `00`)
- Byte 12 = Puls
- Byte 16 = Trittfrequenz (bzw. Byte 15–16 BE, wenn Kalorienanzeige mit Faktor 10 aktiv)
- Byte 19–20 = Kalorien (BE)
- übrige Bytes: Vorlage `F0 CB 03 00 00 FF 01 00 00 02 01 00 00 00 01 00 00 01 01 00 00 01 FF FF FF FF`

Zusätzlich gibt es einen Distanz-Displaybefehl `F0 CD 01 <dist×10 BE> 01 FF…` (27 Byte). Für die erste Version verzichtbar – aber nett, weil die Konsole dann unsere Werte zeigt.

### Leistungsschätzung (Watt)

Bei Trittfrequenz 0 → 0 W. Sonst drei Varianten (Einstellungen in QZ):

1. **Standard-Formel:** `W = (10.39 + 1.45 × (Stufe − 1)) × e^(0.028 × RPM)`
2. **„500 Profil v1“:** Stufen 1–7 wie Standard; ab Stufe 8 Drehmoment-Tabelle: `W = Nm × RPM / 9.5488`
3. **„500 Profil v2“:** alle Stufen über Drehmoment-Tabelle.

Drehmoment je Stufe (Nm) – für das Domyos-500-Bike:

| Stufe | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Nm | 5.0 | 5.7 | 6.5 | 7.5 | 8.6 | 9.9 | 11.4 | 13.6 | 15.3 | 17.3 | 19.8 | 22.5 | 25.6 | 28.4 | 35.9 |

(`9.5488` = 60 / 2π, also W = Drehmoment × Winkelgeschwindigkeit.)

**ERG (Zielleistung → Stufe):** kleinste Stufe `i`, für die `W(i) ≤ Ziel ≤ W(i+1)` gilt; unter `W(1)` → 1, über `W(15)` → 15. Siehe `power-and-erg.md`.

### Sonstiges

- Geschwindigkeit kommt vom Bike (nicht berechnet).
- Peloton-Umrechnung in QZ: `Peloton = Stufe × 100 / 15`.
- Bei Verbindungsabbruch verbindet QZ sofort neu und startet die Init erneut.

---

## B. Domyos mit FTMS (neuere Generation)

Standard-FTMS (`0x1826`, Indoor Bike Data `0x2AD2`, Control Point `0x2AD9`), siehe `ftms.md`. Domyos-spezifische Abweichungen laut QZ:

| Thema | Verhalten |
|---|---|
| Erkennung | Name beginnt mit `DOMYOS` (nach Großschreibung) |
| Abonnieren | **nur** Characteristics des FTMS-Dienstes abonnieren, sonst kommen keine Messwerte |
| Widerstand | nur **Set Target Resistance Level** (`04 <Stufe>`), **1 Byte, Stufe direkt** (nicht ×10), max. **32** |
| ERG | Bike kann kein Set Target Power → ERG in der App (Zielwatt → Stufe) |
| Schreibrate | höchstens ein Widerstandsbefehl pro **1,5 s** |
| Fehler | Antwort `80 04 05` (Control not permitted) → **3 s Pause**, danach erneut `00` (Request Control) + Start, dann wiederholen |
| Leistung | Bike sendet **weder Watt noch Widerstand** in `0x2AD2` → QZ schätzt Watt aus der Herzfrequenz (siehe `power-and-erg.md`, „Watt aus Puls“). Für uns besser: Watt aus Stufe + Trittfrequenz schätzen (eigene Kalibrierung nötig, keine Tabelle in QZ). |

**Unbekannt / offen:** exakte Modellzuordnung (welches Domyos-Modell welche Generation hat). Für die Kompatibilitätsliste mit echten Geräten testen.

### Quellen (zur Verifikation)
- `src/devices/domyosbike/domyosbike.cpp` (Init `btinit_changyow`, `forceResistance`, `characteristicChanged`, `wattsFromResistance`)
- `src/devices/ftmsbike/ftmsbike.cpp` (Flag `DOMYOS`, Rate-Limit, Backoff)
- `src/devices/bluetooth.cpp` (Erkennung, Zeilen ~1196 und ~1964)
