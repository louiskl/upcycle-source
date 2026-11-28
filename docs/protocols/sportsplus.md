# Sportsplus / Carefitness (CardioFit, HT…, CARE…) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

| Name | Variante |
|---|---|
| beginnt mit `CARDIOFIT` | Sportsplus Standard |
| `HT` + 8 Ziffern (genau 10 Zeichen) | **HT-Variante** (BCD-Werte, eigenes Layout) |
| enthält `CARE`, genau 11 Zeichen (z. B. `CARE9040177`, Carefitness CV-351) | **Carefitness** |
| Option „Sportsplus HT-9600IE“ | 9600IE-Variante |

`HT…`-Namen nur, wenn der Nutzer kein FTMS-Bike fest eingestellt hat (manche HT-Geräte sind FTMS).

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF1` (Standard/HT/9600IE) bzw. `0xFFF2` (Carefitness) |
| Notify | `0xFFF1`, `0xFFF2`, `0xFFF3` – auf allen vorhandenen CCCD `01 00` |

Ja: Bei den meisten Varianten wird auf **dieselbe** Characteristic `0xFFF1` geschrieben, auf der die Daten kommen.

## Init

- Standard / HT: einmal `40 00 16 0A 60`.
- Carefitness und 9600IE: `40 00 9A 56 30` **6×**.

Jeweils bis 300 ms auf ein Notify warten.

## Polling = Widerstand

Alle **200 ms**:
```
20 01 <Stufe> 00 <21 + Stufe>
```
Der Poll trägt immer die **gewünschte Stufe** (0…24; Start: 1). Es gibt keinen separaten Widerstandsbefehl – Stufe ändern heißt: ab dem nächsten Poll die neue Stufe senden. Letztes Byte = `0x21 + Stufe` (= Summe der Bytes 0–3).

Die gemeldete Stufe übernimmt QZ **nicht** aus dem Paket, sondern setzt die angeforderte als aktuelle.

## Telemetrie (12-Byte-Pakete, Byte 1 = Pakettyp)

Andere Längen ignorieren. Byte 8 = Puls (alle Varianten).

**Standard (`CARDIOFIT`):**

| Typ (Byte 1) | Inhalt |
|---|---|
| `20` | Geschwindigkeit = BE16(2–3) / 100 km/h; Trittfrequenz = **Geschwindigkeit × 10 + 12** (abgeleitet, nicht gemessen) |
| `30` | **Leistung** = BE16(2–3) W |

Kalorien in allen Paketen BE16(6–7).

**HT-Variante** (Werte gepacktes BCD: `hi`-Nibble×1000 + `lo`-Nibble×100 + …, d. h. Byte `12 34` → 1234):

| Typ | Inhalt |
|---|---|
| `00` | Geschwindigkeit = BCD(2–3) / 10 km/h; Trittfrequenz = BE16(2–3) / 10 + 12 (roh, nicht BCD) |
| `10` | **Leistung** = BCD(9–10) W |

**9600IE (Option):** jedes Paket: Leistung = `b9 × 100` + BCD-Byte 10 (zwei Ziffern); Geschwindigkeit = `b2 × 100` + BCD-Byte 3, ÷10 km/h; Trittfrequenz = Geschwindigkeit × 2,685185.

**Carefitness:** Typ `30`: Trittfrequenz = BCD-Byte 3 (zwei Ziffern). Keine Leistung im Paket → Schätzung aus Tabelle (unten). Geschwindigkeit = 0,37497622 × RPM.

Leistung = 0, wenn RPM = 0.

## Watt-Schätzung (Carefitness)

Zeile = Stufe 0–23 (größer → 23), Spalten = Trittfrequenz **50, 60, 70, 80, 90, 100** U/min. Unter 50 → erste Spalte; dazwischen linear; ab 100 `W = RPM/100 × Wert(100)`.

| Stufe | 50 | 60 | 70 | 80 | 90 | 100 |
|---|---|---|---|---|---|---|
| 0 | 13 | 17 | 22 | 27 | 33 | 39 |
| 1 | 14 | 19 | 24 | 30 | 36 | 42 |
| 2 | 15 | 21 | 26 | 33 | 39 | 45 |
| 3 | 16 | 22 | 28 | 34 | 42 | 49 |
| 4 | 18 | 24 | 30 | 37 | 45 | 53 |
| 5 | 20 | 27 | 34 | 42 | 51 | 60 |
| 6 | 22 | 30 | 38 | 47 | 57 | 67 |
| 7 | 24 | 33 | 42 | 53 | 63 | 75 |
| 8 | 27 | 36 | 46 | 58 | 70 | 83 |
| 9 | 31 | 41 | 53 | 67 | 81 | 96 |
| 10 | 35 | 47 | 60 | 76 | 92 | 110 |
| 11 | 39 | 53 | 67 | 85 | 104 | 124 |
| 12 | 33 | 59 | 75 | 95 | 116 | 138 |
| 13 | 47 | 63 | 81 | 103 | 126 | 151 |
| 14 | 50 | 68 | 88 | 111 | 136 | 164 |
| 15 | 54 | 74 | 95 | 120 | 147 | 178 |
| 16 | 58 | 80 | 103 | 129 | 158 | 192 |
| 17 | 63 | 86 | 111 | 139 | 169 | 206 |
| 18 | 68 | 92 | 119 | 149 | 181 | 220 |
| 19 | 73 | 98 | 127 | 159 | 193 | 234 |
| 20 | 77 | 104 | 134 | 168 | 205 | 248 |
| 21 | 81 | 110 | 141 | 177 | 217 | 262 |
| 22 | 86 | 116 | 149 | 187 | 229 | 276 |
| 23 | 91 | 122 | 157 | 197 | 240 | 290 |

Auffällig: Stufe 12 / 50 U/min = 33 passt nicht in die Reihe (vermutlich Tippfehler, eher ≈ 43).

**ERG:** Stufe aus Tabelle suchen und per Poll senden. Peloton → Stufe: `Peloton × 24 / 100`.

## Bewertung

Max. Stufe 24, Widerstand setzbar (über den Poll). Echte Watt außer Carefitness. Aufwand M. **Offen:** Trittfrequenz beim Standard ist nur aus der Geschwindigkeit abgeleitet.

## Quellen
- `src/devices/sportsplusbike/sportsplusbike.cpp`
- `src/devices/bluetooth.cpp` ~2507
