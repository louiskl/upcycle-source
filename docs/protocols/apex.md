# Apex (WLT8266BM) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

Name beginnt (Großschreibung egal) mit `WLT8266BM` (WLAN/BLE-Modul, auch in anderen Billig-Bikes).

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF2` |
| Notify | `0xFFF1` |

## Befehle

| Zweck | Bytes |
|---|---|
| Poll / Wachhalten | `AA 55 E0 00 00 00 00 E0 C3 3C` |
| Init | `EB 50 51 01 00 00 00 00 00 A2` (letztes Byte = Summe der Bytes 1–8 mod 256) |

## Init (mit Pausen)

Poll, **2 s** warten, Poll, **2 s** warten, dann 3× Init mit je **500 ms** Pause. Danach Poll alle **5 s**.

## Telemetrie (10 Byte, Byte 2 = `31`)

| Offset | Inhalt | Kodierung |
|---|---|---|
| 4 | Trittfrequenz | uint8 **×2** |
| 5 | Widerstand (roh) | uint8, **invertiert**: Stufe = `33 − roh` (roh 1 → 32, 32 → 1) |

Andere Pakete ignorieren (`30`-Pakete enthalten einen Zähler, keinen Distanzwert). Geschwindigkeit = `0,37497622 × RPM`. Keine Leistung, kein Puls.

## Watt-Schätzung (Stufe 1–19, größer → 19; RPM-Spalten)

| Stufe | 10 | 20 | 30 | 40 | 50 | 60 | 70 | 80 | 90 | 100 | 110 | 120 | 130 | 140 | 150 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 12 | 24 | 36 | 48 | 61 | 73 | 85 | 97 | 109 | 121 | 133 | 145 | 157 | 170 | 182 |
| 2 | 13 | 27 | 40 | 53 | 67 | 80 | 93 | 107 | 120 | 133 | 147 | 160 | 173 | 187 | 200 |
| 3 | 15 | 29 | 44 | 58 | 73 | 87 | 102 | 117 | 131 | 146 | 160 | 175 | 189 | 204 | 219 |
| 4 | 16 | 32 | 48 | 64 | 80 | 95 | 111 | 127 | 143 | 159 | 175 | 191 | 207 | 223 | 239 |
| 5 | 17 | 34 | 51 | 68 | 85 | 102 | 118 | 135 | 152 | 169 | 186 | 203 | 220 | 237 | 254 |
| 6 | 18 | 37 | 55 | 74 | 92 | 110 | 129 | 147 | 165 | 184 | 202 | 221 | 239 | 257 | 276 |
| 7 | 19 | 39 | 58 | 77 | 97 | 116 | 136 | 155 | 174 | 194 | 213 | 232 | 252 | 271 | 291 |
| 8 | 21 | 42 | 62 | 83 | 104 | 125 | 146 | 166 | 187 | 208 | 229 | 250 | 271 | 291 | 312 |
| 9 | 22 | 44 | 66 | 88 | 110 | 132 | 154 | 176 | 198 | 220 | 242 | 264 | 286 | 308 | 330 |
| 10 | 23 | 46 | 69 | 92 | 116 | 139 | 162 | 185 | 208 | 231 | 254 | 277 | 300 | 324 | 347 |
| 11 | 24 | 49 | 73 | 98 | 122 | 146 | 171 | 195 | 219 | 244 | 268 | 293 | 317 | 341 | 366 |
| 12 | 26 | 51 | 77 | 102 | 128 | 153 | 179 | 204 | 230 | 255 | 281 | 307 | 332 | 358 | 383 |
| 13 | 27 | 54 | 80 | 107 | 134 | 161 | 188 | 214 | 241 | 268 | 295 | 322 | 348 | 375 | 402 |
| 14 | 28 | 56 | 83 | 111 | 139 | 167 | 195 | 222 | 250 | 278 | 306 | 334 | 362 | 389 | 417 |
| 15 | 29 | 58 | 87 | 117 | 146 | 175 | 204 | 233 | 262 | 292 | 321 | 350 | 379 | 408 | 437 |
| 16 | 30 | 61 | 91 | 121 | 152 | 182 | 212 | 242 | 273 | 303 | 333 | 364 | 394 | 424 | 455 |
| 17 | 32 | 63 | 95 | 126 | 158 | 189 | 221 | 253 | 284 | 316 | 347 | 379 | 410 | 442 | 473 |
| 18 | 33 | 66 | 99 | 132 | 165 | 198 | 231 | 264 | 297 | 330 | 363 | 396 | 429 | 462 | 495 |
| 19 | 34 | 68 | 102 | 136 | 171 | 205 | 239 | 273 | 307 | 341 | 375 | 409 | 443 | 478 | 512 |

- Unter 10 U/min: `Wert(10) × RPM/10`; ab 150: `Wert(150) × RPM/150`; dazwischen linear.
- QZ-Eigenheit: Die Spaltenwahl rechnet `(RPM−1)/10` als *Index* der unteren Spalte, wodurch z. B. bei 15 U/min zwischen 20 und 30 (nach unten extrapoliert) statt zwischen 10 und 20 interpoliert wird. Für uns: normal zwischen den umgebenden Spalten interpolieren.
- RPM 0 oder Stufe 0 → 0 W.

Die Tabelle reicht nur bis Stufe 19, das Bike meldet bis 32.

## Widerstand

**Nicht setzbar** (QZ hat keinen Befehl).

## Bewertung

Nur lesen, Watt geschätzt. Aufwand S.

## Quellen
- `src/devices/apexbike/apexbike.cpp`
- `src/devices/bluetooth.cpp` ~2386
