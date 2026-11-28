# Sportstech – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen.

## Erkennung

| Name | Treiber |
|---|---|
| `EW-BK…` | Sportstech-Bike-Protokoll (dieses Dokument) |
| `AF` + 5 Zeichen (Länge 7, z. B. `AF7019E`) | dasselbe Protokoll, andere Watt-Formel |
| SX600 | **kein** eigener Name: läuft in QZ über den FitShow-Treiber (`fitplus.md`, Option „Sportstech SX600“) |
| `EW-EP-` / `EW-ST-` / `EW-TM-` | Crosstrainer / Rudergerät / Laufband – nicht Teil dieses Dokuments |

## GATT

| Rolle | UUID |
|---|---|
| Service | `0xFFF0` |
| Write | `0xFFF2` |
| Notify | `0xFFF1` |

## Rahmen

`F2 <cmd> <len> <daten…> <cs>` – **cs = Summe aller vorherigen Bytes mod 256**. Nach jedem Write bis 300 ms warten.

## Init (nach CCCD `01 00`)

1. `F2 C0 00 B2`
2. `F2 C1 05 01 FF FF FF FF B5`
3. `F2 C4 0D 00 00 00 00 00 00 00 00 00 00 FF FF FF C0`
4. `F2 C3 07 01 00 00 00 00 FF FF BB`

## Polling = Widerstand setzen

Alle **200 ms** wird derselbe Befehl gesendet, der zugleich Keep-alive und Widerstand ist:

```
F2 C3 07 04 <Stufe> 00 00 00 FF FF <cs>
```

Beispiel Stufe 8: `F2 C3 07 04 08 00 00 00 FF FF C6`. QZ klemmt die Stufe auf 0–23.

Die Telemetrie meldet **keine eigene Stufe**: QZ übernimmt als „aktuelle Stufe“ einfach den zuletzt gesendeten Wert.

## Telemetrie (Notify, nur 20-Byte-Pakete)

| Offset | Länge | Inhalt | Kodierung |
|---|---|---|---|
| 3 | 1 | Minuten (Konsolenzeit) | uint8 |
| 4 | 1 | Sekunden | uint8 |
| 7–8 | 2 | Kalorien | uint16 **BE** |
| 9–10 | 2 | **Leistung** | uint16 **BE**, Watt (echter Konsolenwert) |
| 11 | 1 | Puls | uint8, 0 = keiner |
| 12–13 | 2 | Geschwindigkeit | uint16 BE, ÷10 → km/h |
| 15 | 1 | Widerstand (laut Paket) | uint8 – QZ wertet ihn aus, nutzt aber den gesendeten Wert |
| 17 | 1 | Trittfrequenz | uint8 |

Watt = 0, wenn Trittfrequenz 0.

## ERG (Zielleistung → Stufe)

Das Bike regelt selbst nicht auf Watt. QZ sucht die Stufe über ein Modell `W(Stufe, RPM)`:

- **EW-BK (Standard):**
  `W = 14.4968 − 4.1878·R − 0.5051·C + 0.00387·R² + 0.2392·R·C + 0.01108·C²` (R = Stufe, C = RPM)
- **AF7019E:**
  `W = 0.21645484·C + 0.06245436·C·R + 0.00351428·C² + 0.00071502·R·C²`
- **ESX500** (max. 10 Stufen): Messtabelle, siehe unten.

Suche wie überall: Stufe `i` mit `W(i) ≤ Ziel ≤ W(i+1)`; RPM 0 → 1.
Max. Stufe: 24 (ESX500: 10).

### ESX500

**Erkennung:** QZ erkennt das ESX500 **nicht automatisch**. Es meldet sich wie die anderen Sportstech-Bikes mit `EW-BK…`; der Nutzer muss in QZ die Option „Sportstech ESX500“ einschalten (danach Neustart). Ein zuverlässiges BLE-Merkmal (eigener Name, eigener Dienst) ist in QZ nicht hinterlegt. **Offen:** ob das ESX500 einen anderen Namenszusatz oder eine andere Stufen-Obergrenze im Paket meldet; ohne Gerät nicht prüfbar. Für uns: Modellwahl in der App („Sportstech ESX500“ / „Sportstech ESX600/andere“), Standard ESX600.

**Watt-Tabelle:** Zeile = Stufe 0…10, Spalten = Trittfrequenz 30, 31, 32 … 100 U/min (71 Werte, je 1 U/min; die `|` trennen 10er-Blöcke: 30–39, 40–49, …, 90–99, 100). `–` = nicht gemessen.

```
Stufe  0: – – – – – – – – – – | 11 11 12 13 14 15 16 17 18 19 | 20 22 25 27 30 32 35 37 40 42 | 43 45 46 47 47 48 49 49 50 51 | 52 53 54 55 56 57 58 59 60 61 | 62 63 64 65 66 67 68 69 70 71 | 73 74 76 78 80 82 84 86 88 90 | 92
Stufe  1: – – – – – – 9 9 10 10 | 11 12 13 14 14 15 16 17 18 19 | 20 22 25 27 30 32 35 37 40 42 | 43 45 46 47 47 48 49 49 50 51 | 52 53 54 55 56 57 58 59 60 61 | 62 63 64 65 66 67 68 69 70 71 | 73 74 76 78 80 82 84 86 88 90 | 92
Stufe  2: 11 11 12 13 13 14 15 15 16 17 | 18 19 20 21 22 23 24 25 26 27 | 28 30 33 35 38 41 43 46 48 51 | 53 54 55 55 56 57 57 58 58 59 | 60 61 62 63 65 66 67 69 70 71 | 73 74 76 78 80 82 84 86 88 90 | 92 94 96 98 100 102 104 106 108 110 | 112
Stufe  3: 13 14 15 16 17 18 19 20 21 22 | 23 24 25 26 27 29 30 31 32 33 | 35 37 40 43 46 49 51 54 57 60 | 63 63 64 65 66 67 68 69 70 71 | 72 74 77 79 82 85 87 90 92 95 | 98 100 102 104 106 109 111 113 115 117 | 120 123 126 129 133 136 139 143 146 149 | 153
Stufe  4: – – – – 24 26 27 28 29 30 | 31 32 33 34 35 36 36 37 38 39 | 40 43 46 49 52 56 59 62 65 68 | 72 73 75 77 79 81 82 84 86 88 | 90 93 97 100 104 107 111 114 118 121 | 125 128 131 134 137 140 143 146 149 152 | 156 159 163 167 171 175 178 182 186 190 | 194
Stufe  5: 22 24 26 28 29 31 33 34 36 38 | 40 41 42 43 44 45 46 47 48 49 | 50 53 56 59 62 65 68 71 74 77 | 80 83 86 89 92 95 97 100 103 106 | 109 112 116 120 124 128 131 135 139 143 | 147 150 154 158 161 165 169 172 176 180 | 184 187 190 193 196 199 202 205 208 211 | 215
Stufe  6: 28 29 31 33 35 37 39 41 43 45 | 47 48 50 52 54 56 57 59 61 63 | 65 67 70 72 75 77 80 82 85 87 | 90 94 98 102 106 110 114 118 122 126 | 131 135 139 143 147 151 155 159 163 167 | 172 176 180 184 188 192 196 200 204 208 | 212 215 218 221 225 229 232 235 239 242 | 246
Stufe  7: 33 35 37 39 41 44 46 49 51 53 | 56 58 60 62 64 66 68 70 72 74 | 77 79 81 83 85 88 90 92 94 96 | 99 104 110 115 121 127 132 138 143 149 | 155 160 165 170 175 180 185 190 195 200 | 205 209 213 218 222 227 231 235 240 244 | 249 252 256 260 264 268 271 275 279 283 | 287
Stufe  8: 38 40 43 46 48 51 54 56 59 62 | 65 67 69 71 74 76 78 81 83 85 | 88 90 92 94 96 98 100 102 104 106 | 108 115 122 129 137 144 151 159 166 173 | 181 185 189 193 197 201 205 209 213 217 | 221 225 230 235 239 244 248 252 257 262 | 267 272 277 282 287 292 297 302 307 312 | 317
Stufe  9: 42 45 48 51 54 57 60 63 66 69 | 72 73 75 77 79 81 82 84 86 88 | 90 92 95 98 100 103 106 108 111 114 | 117 125 134 142 151 159 168 176 185 193 | 202 207 212 217 222 228 233 238 243 248 | 254 259 265 271 277 283 289 295 301 307 | 313 317 322 326 331 336 340 345 349 354 | 359
Stufe 10: 46 49 52 55 59 62 65 69 72 75 | 79 80 82 84 85 87 89 90 92 94 | 96 99 102 105 108 111 114 117 120 123 | 126 135 144 153 163 172 181 191 200 209 | 219 224 230 236 242 248 254 260 266 272 | 278 284 290 296 302 309 315 322 328 334 | 339 345 350 355 360 365 370 375 380 385 | 390
```

**Interpolation:**
1. Trittfrequenz auf 30…100 begrenzen.
2. In der Zeile linker Wert = abgerundete RPM, rechter = aufgerundete RPM. Fehlt ein Wert (`–`), nach links bzw. rechts bis zum nächsten vorhandenen Wert ausweichen; fehlt einer ganz, den anderen nehmen; fehlen beide, 0 W.
3. Linear zwischen den beiden Spalten.
4. Gebrochene Stufe: zusätzlich linear zwischen den Zeilen ab- und aufgerundeter Stufe. Ergebnis runden, mindestens 0.

**ERG beim ESX500** (statt „untere Stufe“):
- Liegt das Ziel zwischen `W(i)` und `W(i+1)`: Stufe `i+1`, wenn Ziel ≥ Mittelwert der beiden, sonst `i`.
- Unter `W(1)` → 1, über allem → 10, RPM 0 → 1.
- **Anti-Hängen:** Ist die gemessene Leistung > 0 und mehr als 8 W unter dem Ziel, startet ein Timer (bei neuem Ziel neu). Nach 2,5 s darunter: eine Stufe höher (max. 10), Timer neu starten. Sonst Timer zurücksetzen.


## Quellen
- `src/devices/sportstechbike/sportstechbike.cpp` (`btinit`, `update`, `characteristicChanged`, `wattsFromResistance`, `resistanceFromPowerRequest`)
- `src/devices/bluetooth.cpp` ~2462
