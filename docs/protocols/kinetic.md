# Kinetic Smart Control (inRide / Road Machine Smart) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten. QZ nutzt dafür Kinetics eigenes „SmartControl“-SDK (Copyright Kinetic, in QZ eingebettet) – die Bytes unten beschreiben das Verfahren, nicht den Code.

## Erkennung

Name beginnt (Großschreibung egal) mit `SMART CONTROL`.

## GATT

| Rolle | UUID |
|---|---|
| Service | `E9410200-B434-446B-B5CC-36592FC4C724` |
| Notify Leistungsdaten | `E9410201-B434-446B-B5CC-36592FC4C724` |
| Notify Konfiguration | `E9410202-B434-446B-B5CC-36592FC4C724` |
| Write Steuerung | `E9410203-B434-446B-B5CC-36592FC4C724` |
| Notify (weitere) | `E9410204-B434-446B-B5CC-36592FC4C724` |

## Verschleierung (alle Daten in beide Richtungen)

Kinetic „verschlüsselt“ jedes Paket mit einer 8-Bit-Hashkette:
- `H(h, b)` = `T[h XOR b]` mit einer festen **256-Byte-Tabelle `T`** aus Kinetics SDK (keine Standard-CRC – nachgeprüft, nicht linear).
- Das **letzte Byte** jedes Pakets ist ein Zufalls-Nonce und bleibt im Klartext.
- Startwert `h = H(0x42, nonce)`.
- Für jedes Byte `i` von vorn bis vor das Nonce: `verschlüsselt[i] = klar[i] XOR h`, danach `h = H(h, klar[i])` (Kette läuft immer über den **Klartext**). Entschlüsseln entsprechend.

**Wichtige Lücke:** Die Tabelle in QZ enthält nur die **ersten 104 der 256 Werte**, der Rest ist 0. Ob das Gerät damit vollständig funktioniert, ist unklar. Für uns: Tabelle aus Kinetics offizieller SDK-Veröffentlichung beziehen (Lizenz prüfen) – nicht aus QZ.

## Init

QZ sendet (unverschlüsselt, Herkunft Mitschnitt): `F0 A1 00 91` ×4, `F0 A3 00 93`, `F0 A1 00 91`, `F0 B0 01 01 A2`. Ob das für Smart Control nötig ist, ist **unbekannt** (passt eher zum Rahmenformat anderer Geräte).

## Leistungsdaten (`…0201`, nach Entschlüsseln, alle BE)

| Offset | Inhalt |
|---|---|
| 0 | Modus (`00` ERG, `01` Fluid, `02` Bremse, `03` Simulation) |
| 1–2 | Ziel-Widerstand |
| 3–4 | **Leistung** W |
| 5–6 | Rollen-Ticks (nur bei Paketen < 18 Byte): km/h = `6107,2561186 / Ticks` (0 oder `FFFF` → 0) |
| 12 | Trittfrequenz |
| 13–16 | Geschwindigkeit in m/h (nur bei ≥ 18 Byte) → ÷1000 km/h |

Pakete < 14 Byte verwerfen.

## Konfiguration (`…0202`, entschlüsselt, BE)

Byte 0 Update-Rate, 1–3 Tick-Rate (Standard 10000 Hz), 4 Firmware-Update-Status, 5–6 Systemstatus, 7 Kalibrierstatus, 8–11 Ausrollzeit in Ticks, 12–13 Kalibrierschwelle (m/h; Standard 33,8 km/h), 14–15 Bremsen-Kalibrierschwelle (Standard 45 km/h), 16 Bremsstärke (55), 17 Brems-Offset (128), 18 Rauschfilter (1).

## Befehle (Klartext vor dem Verschleiern; letztes Byte = Zufalls-Nonce)

| Zweck | Klartext |
|---|---|
| ERG | `00 00 <W BE16> <n>` |
| Fluid-Stufe 0–9 | `00 01 <Stufe> <n>` |
| Bremse 0–100 % | `00 02 <round(65535·Anteil) BE16> <n>` |
| Simulation | `00 03 <Gewicht kg×100 BE16> <Crr×10000 BE16> <Cw×10000 BE16> <Steigung %×100 sBE16, ±45 %> <Wind cm/s sBE16> <n>` |
| Ausroll-Kalibrierung Start | `03 01 <01 = Bremse, 00 = Rolle> <n>` |
| Kalibrierung Stopp | `03 00 00 <n>` |

QZ-Werte für Simulation: Gewicht = Nutzergewicht, Crr 0,004, Cw 0,6, Wind 0.

**QZ-Fehler (nicht nachbauen):** „Widerstand setzen“ übergibt die Stufe direkt als Brems-*Anteil* (0…1) – jede Stufe ≥ 1 bedeutet damit 100 % Bremse. Richtig wäre Stufe/Max.

## Bewertung

Smart-Trainer mit echter Leistung, ERG und Simulation. Aufwand M, **blockiert durch die fehlende Hashtabelle** (Lizenzfrage). Zielgruppe hat meist schon Zwift-Support → niedrige Priorität.

## Quellen
- `src/devices/kineticinroadbike/kineticinroadbike.cpp`, `SmartControl.cpp/.h`
- `src/devices/bluetooth.cpp` ~2108
