# BKOOL (Smart Pro, Fitness Bike) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `BKOOLSMARTPRO`, `BKOOLFBIKE` oder `BKOOLFITNESSBIKE` (Letzteres = Variante „Fitness Bike“ mit eigener Init).

## GATT

QZ abonniert auf allen Diensten jede Notify-/Indicate-Characteristic.

| Zweck | UUID |
|---|---|
| Messwerte | Standard Cycling Power `0x2A63` (`cps.md`), CSC `0x2A5B` (`csc.md`), Heart Rate `0x2A37` |
| **Steuerung (Write)** | `F03EE002-4910-473C-BE46-960948C2F59C` (herstellereigen) |
| Trittfrequenz (Herstellerformat) | `F03EE006-4910-473C-BE46-960948C2F59C` |
| (vorhanden, nicht genutzt) | Cycling Power Control Point `0x2A66` |

## Befehlsformat = ANT+-FE-C-Datenseiten über BLE

Jeder Befehl ist eine 8-Byte-**FE-C-Seite** (öffentliches ANT+-Fitness-Equipment-Profil); Byte 0 = Seitennummer, Byte 1 hier immer `25`.

| Seite | Zweck | Bytes |
|---|---|---|
| `30` | Grundwiderstand | `30 25 FF FF FF FF FF 00` (Init: Widerstand 0) |
| `31` | **Ziel-Leistung (ERG)** | `31 25 FF FF FF FF <W×4 LE16>` (Einheit ¼ W) |
| `32` | Wind | Init: `32 25 FF FF FF 1E 7F 00` (Fitness Bike zusätzlich `… 25 7F 00`) |
| `33` | **Steigung (Track Resistance)** | `33 25 FF FF FF <(Steigung % + 200) × 100 LE16> A0` – Byte 7 = Rollwiderstand (`A0`); Init-Variante `33 25 FF FF FF 20 4E 00` (= 0 %) |
| `37` | Nutzer-/Radkonfiguration | siehe Init |

## Init (beim Verbinden)

1. `30 25 FF FF FF FF FF 00`
2. `32 25 FF FF FF 1E 7F 00`
3. `33 25 FF FF FF 20 4E 00`
4. Smart Pro: `37 4C 1D FF 80 0C 46 21`, `37 EE 16 FF 80 0C 46 21`
   Fitness Bike: `37 4C 1D FF 80 0C 46 21`, `37 C8 19 FF E0 0A 46 21` (2×), `32 25 FF FF FF 25 7F 00`

Schritte 1–3 und der letzte Fitness-Bike-Befehl ohne Warten; Seite `37` wartet jeweils bis 300 ms auf ein Notify. Kein Polling.

## Telemetrie

- Leistung und Kadenz aus CPS (bei CPS mit Rad- **und** Kurbeldaten, in denen die Kurbelwerte alle 0 sind, ignoriert QZ die Kurbeldaten).
- **Herstellerkadenz (`…E006`)**, genau 5 Byte: Rohwert LE16 aus Byte 2–3, **Kadenz = Rohwert / 36**; 0 → 0; Werte ≥ 255 verwerfen. Nur wenn kein externer Kadenzsensor.
- Puls aus `0x2A37` Byte 1.
- Eine Widerstandsstufe gibt es nicht; QZ zeigt die Steigung (bzw. ×10) als „Widerstand“.

## Widerstand / Gänge (QZ-Logik)

Kein Widerstand im Gerät → „Widerstand“ 0–100 wird als Steigung = Stufe/10 gesendet; virtuelle Gänge addieren sich zur Steigung.

## Bewertung

Smart-Trainer, echte Watt, ERG + Steigung. Aufwand M. FE-C-Seiten sind öffentlich dokumentiert → robust.

## Quellen
- `src/devices/bkoolbike/bkoolbike.cpp`
- `src/devices/bluetooth.cpp` ~2404
