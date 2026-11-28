# Cycling Speed and Cadence (CSC, `0x1816`) – Kurz-Spezifikation

Bluetooth-SIG-Standard (CSC Profile/Service 1.0). Genutzt von Kadenz-/Geschwindigkeitssensoren und als Zusatzquelle bei Kettler, CycleOps, BKOOL, NPE. QZ-Eigenheiten: Stand `9152fd7`.

## GATT

| UUID | Name | Nutzung |
|---|---|---|
| `0x1816` | CSC Service | |
| `0x2A5B` | CSC Measurement | **Notify** |
| `0x2A5C` | CSC Feature | lesen: Bit 0 Rad, Bit 1 Kurbel, Bit 2 mehrere Sensorpositionen |
| `0x2A55` | SC Control Point | optional (Radumfang setzen u. a.) |

## CSC Measurement (`0x2A5B`), Little Endian

| Byte | Inhalt |
|---|---|
| 0 | Flags: Bit 0 = Raddaten vorhanden, Bit 1 = Kurbeldaten vorhanden |
| (Bit 0) | kumulierte Radumdrehungen uint32 + letzte Rad-Ereigniszeit uint16 (**1/1024 s**) |
| (Bit 1) | kumulierte Kurbelumdrehungen uint16 + letzte Kurbel-Ereigniszeit uint16 (1/1024 s) |

Mindestlängen: Flags `01` → 7 Byte, `02` → 5 Byte, `03` → 11 Byte. Achtung Unterschied zu CPS: Radzeit hier 1/1024 s, bei CPS 1/2048 s.

## Werte berechnen

- **Trittfrequenz** = ΔKurbelumdrehungen / (ΔZeit / 1024) × 60; Überlauf der Zeit (uint16) und der Umdrehungen (uint16) beachten.
- **Geschwindigkeit** = ΔRadumdrehungen × Radumfang / (ΔZeit / 1024); Radumfang vom Nutzer (Standard 2,105 m bei 700×25c).
- Keine neuen Ereignisse für ~2 s → RPM bzw. Tempo 0.

## QZ-Eigenheiten

- Flags `00` (keine Daten) oder zu kurze Pakete verwirft QZ.
- Hat das Paket **nur Raddaten** (Flag `01`), interpretiert QZ die Radumdrehungen bei Bikes als **Kurbelumdrehungen** (viele Bike-Sensoren sitzen am Schwungrad bzw. an der Kurbel und melden sich als „Rad“). Für uns: bei Bikes ohne Kurbeldaten die Raddaten optional als Kadenz anbieten.
- Geschwindigkeit nimmt QZ nicht aus den Raddaten, sondern RPM × Nutzerfaktor.

## Quellen
- Bluetooth SIG: Cycling Speed and Cadence Service 1.0
- QZ: `cycleopsphantombike.cpp`, `bkoolbike.cpp`, `npecablebike.cpp`, `kettlerc12bike.cpp` (CSC-Auswertung)
