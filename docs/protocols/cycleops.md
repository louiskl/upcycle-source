# CycleOps / Saris Phantom (INDOORCYCLE, Magnus ohne FTMS) – Protokoll-Spezifikation

Stand: QZ `9152fd7`. Quellenbasierte Protokollnotizen, nur Fakten.

## Erkennung

| Name | Bedingung |
|---|---|
| beginnt mit `INDOORCYCLE` | – |
| beginnt mit `MAGNUS ` | nur wenn das Gerät **kein** FTMS (`0x1826`) anbietet (sonst generischer FTMS-Treiber) |

## GATT

Messwerte über Standarddienste (QZ abonniert alle Notify/Indicate):

| Dienst | Characteristic | Spec |
|---|---|---|
| Cycling Power `0x1818` | `0x2A63` | `cps.md` |
| CSC `0x1816` | `0x2A5B` | `csc.md` |
| Heart Rate `0x180D` | `0x2A37` | Puls = Byte 1 |

Steuerung herstellereigen:

| Rolle | UUID |
|---|---|
| Service | `C0F4013A-A837-4165-BAB9-654EF70747C6` |
| Control Point (Write + Indicate/Notify) | `CA31A533-A858-4DC7-A650-FDEB6DAD4C14` |

Kein Init, kein Polling.

## Steuerbefehl (10 Byte)

```
00 10 <Modus> <P1 LE16> <P2 LE16> 00 00 00
```

| Modus | Bedeutung | P1 / P2 |
|---|---|---|
| `00` | Headless (frei) | – |
| `01` | **Manuelle Leistung (ERG)** | P1 = Watt |
| `02` | Manuelle Steigung | P1 = Gewicht kg×100, P2 = Steigung %×10 (laut QZ-Nutzer funktioniert das **nicht**) |
| `03` | Leistungsbereich | |
| `04` | Aufwärmen | |
| `05` | Ausrollen (Kalibrierung) | |

**Timing:** Zwischen zwei manuellen Zielwerten ~**3 s** Abstand halten; die Bremse braucht 4–5 s, um zu reagieren.

**Steigung bei QZ:** Weil Modus `02` nicht klappt, rechnet QZ Steigung in Watt um: `W = 100 + Steigung × 10 × Gain + Offset` (Standard Gain 1, Offset 0) und sendet Modus `01`. „Widerstand“ (0–100) wird als Steigung = Stufe/10 behandelt. Virtuelle Gänge addieren sich zur Steigung.

## Antwort (Control Point)

Mindestens 10 Byte; Bytes 2–3 (LE) = `0x1000` → Statusmeldung: Byte 4 Modus, 5–6 P1, 7–8 P2, **Byte 9 Status**: `00` Tempo ok, `01` schneller treten, `02` langsamer treten, `03–06` Ausroll-Kalibrierung (Init, läuft, bestanden, fehlgeschlagen).

## Bewertung

Smart-Trainer, echte Watt (CPS), ERG. Aufwand M. **Offen:** ob Modus `02` mit anderer Skalierung doch geht.

## Quellen
- `src/devices/cycleopsphantombike/cycleopsphantombike.cpp`, `.h`
- `src/devices/bluetooth.cpp` ~1881
