# Cycling Power Service (CPS, `0x1818`) – Kurz-Spezifikation

Bluetooth-SIG-Standard (Cycling Power Profile/Service 1.1). Genutzt von Smart-Trainern, Leistungsmessern und Bikes wie Technogym, CycleOps, BKOOL, Kettler, NPE. Hier nur, was ein Empfänger braucht, plus QZ-Eigenheiten (Stand `9152fd7`).

## GATT

| UUID | Name | Nutzung |
|---|---|---|
| `0x1818` | Cycling Power Service | |
| `0x2A63` | Cycling Power Measurement | **Notify** – Messwerte |
| `0x2A65` | Cycling Power Feature | lesen (welche Felder es gibt) |
| `0x2A5D` | Sensor Location | lesen (optional) |
| `0x2A66` | Cycling Power Control Point | Write + Indicate (Kalibrierung u. a.; **kein** ERG im Standard) |

## Cycling Power Measurement (`0x2A63`), Little Endian

Immer: Flags (uint16, Byte 0–1), **Momentanleistung sint16 W (Byte 2–3)**. Danach optional, in dieser Reihenfolge:

| Flag-Bit | Feld | Größe |
|---|---|---|
| 0 | Pedal Power Balance | uint8 (½ %) |
| 1 | (Balance-Referenz: links) | – |
| 2 | Accumulated Torque | uint16 (1/32 Nm) |
| 3 | (Torque-Quelle: Kurbel) | – |
| 4 | **Wheel Revolution Data**: kumulierte Radumdrehungen uint32 + letzte Rad-Ereigniszeit uint16 (**1/2048 s**) | 6 |
| 5 | **Crank Revolution Data**: kumulierte Kurbelumdrehungen uint16 + letzte Kurbel-Ereigniszeit uint16 (**1/1024 s**) | 4 |
| 6 | Extreme Force Magnitudes | 4 |
| 7 | Extreme Torque Magnitudes | 4 |
| 8 | Extreme Angles | 3 |
| 9 | Top Dead Spot Angle | 2 |
| 10 | Bottom Dead Spot Angle | 2 |
| 11 | Accumulated Energy | uint16 kJ |
| 12 | Offset-Kompensations-Hinweis | – |

## Trittfrequenz berechnen

```
RPM = ΔUmdrehungen / (ΔZeit / 1024) × 60
```
- ΔZeit und ΔUmdrehungen als vorzeichenlose 16-Bit-Differenz rechnen (`(neu − alt) mod 65536`), dann ist der Überlauf automatisch korrekt.
- ΔUmdrehungen = 0 und ΔZeit = 0 → Paket wiederholt; letzte RPM behalten. Kommt länger (QZ: ~2 s) keine neue Umdrehung, RPM = 0.

## QZ-Eigenheiten

- Fehlen Kurbeldaten, aber Raddaten sind da, nimmt QZ die **Radumdrehungen als Kurbelumdrehungen** (Zeitbasis 1/2048 s) – manche Bikes (Technogym) melden so ihre Kadenz.
- Sind Rad- **und** Kurbeldaten da, die Kurbelwerte aber alle 0 (BKOOL), werden die Kurbeldaten ignoriert.
- Geschwindigkeit: aus RPM × Nutzerfaktor oder aus der Leistung (Physikmodell), nicht aus den Raddaten.

## Quellen
- Bluetooth SIG: Cycling Power Service 1.1
- QZ: `technogymbike.cpp`, `bkoolbike.cpp`, `cycleopsphantombike.cpp` (CPS-Auswertung)
