# Wie QZ sich gegenüber Zwift, MyWhoosh, Rouvy & Co. ausgibt

Stand: QZ `9152fd7` (Quellcode) und ausgelieferte App 2.21 (Build 1448) in `/Applications/qdomyoszwift.app` (statisch mit REA geprüft, siehe unten). Quellenbasierte Protokollnotizen.

QZ hat **zwei** Implementierungen: auf iOS/macOS eine native Swift-Peripheral (`src/ios/virtualbike_zwift.swift`), sonst Qt (`src/virtualdevices/virtualbike.cpp`). Für uns zählt die iOS-Variante.

## 1. BLE-Peripheral auf iOS

### Werbung (Advertising)

| Modus | Lokaler Name | Beworbene Dienste |
|---|---|---|
| Standard | `QZ` | `0x180D` Puls, `0x1826` FTMS, `0x1816` CSC, `0x1818` Cycling Power |
| „Puls ausblenden“ (für Garmin) | `QZ` | `0x1826`, `0x1816`, `0x1818` |
| Garmin-Kompatibilität | `QZ` | nur `0x1818` (und kein FTMS/CSC/HR angelegt) |
| „Tacx“-Modus | `Tacx Neo 17867` | `0x1818`, `0x1816` |

Hinweis: iOS kürzt Werbedaten; mit vier 16-Bit-UUIDs plus kurzem Namen passt alles in ein Paket – bei langen Namen landen Dienste in der Scan-Response. Unser aktueller Code (`FTMSPeripheralManager.swift`) wirbt mit FTMS, CPS, HR – vergleichbar.

### Dienste und feste Werte

| Characteristic | Eigenschaften | Wert / Format |
|---|---|---|
| `0x2ACC` FTMS Feature | read | `83 14 00 00 0C E0 00 00` → Machine Features (Bits): 0 Durchschnittsgeschw., 1 Trittfrequenz, 7 Widerstand, 10 Puls, 12 verstrichene Zeit (Bit 14 „Leistung“ ist **nicht** gesetzt, Apps lesen sie trotzdem); Target Settings: 2 Widerstand, 3 Leistung, 13 Indoor-Bike-Simulation, 14 Radumfang, 15 Spin-down |
| `0x2AD6` Resistance Range | read | `0A 00 96 00 0A 00` (min 1,0, max 15,0, Schritt 1,0) |
| `0x2AD9` Control Point | write, indicate, notify | siehe unten |
| `0x2AD2` Indoor Bike Data | notify, read | 12 Byte, siehe unten |
| `0x2ADA` Machine Status | notify | – |
| `0x2AD3` Training Status | read | `00 01` |
| `0x2A5C` CSC Feature | read | `02 00` (nur Kurbeldaten) |
| `0x2A5D` Sensor Location | read | `0D` (Hinterrad) |
| `0x2A5B` CSC Measurement | notify | `02 <Kurbelumdr. LE16> <letzte Kurbelzeit LE16 in 1/1024 s>` |
| `0x2A55` SC Control Point | write, indicate | – |
| `0x2A65` CP Feature | read | `08 00 00 00` (Kurbelumdrehungsdaten) |
| `0x2A63` CP Measurement | notify | siehe unten |
| `0x2A37` Heart Rate | notify | `00 <bpm> 00 00 00 00 00 00` (8 Byte, nur Byte 1 relevant) |

**Indoor Bike Data, wie QZ sie sendet:** Flags `64 02` → Geschwindigkeit, Trittfrequenz, Widerstand, Leistung, Puls:

```
64 02 | Speed LE16 (0,01 km/h) | Cadence LE16 (0,5 rpm) | Widerstand LE16 | Leistung LE16 | Puls u8 | 00
```

**Cycling Power Measurement:**
- Standard: Flags `30 00` (Rad- + Kurbeldaten): `30 00 | W LE16 | Radumdr. LE32 | Radzeit LE16 | Kurbelumdr. LE16 | Kurbelzeit LE16`. QZ fälscht Raddaten: Radumdrehungen = Kurbelumdrehungen × 3, Radzeit = Kurbelzeit × 2 (Einheit 1/2048 s).
- Garmin-Modus: Flags `20 00` (nur Kurbel): `20 00 | W | Kurbelumdr. | Kurbelzeit`; Kurbelumdrehungen werden aus der Trittfrequenz in Echtzeit hochgezählt.

**Senderhythmus:** ein Timer schickt reihum Indoor Bike Data → Puls → CSC → (Zwift-Play/Watt-Bike-Daten) → Cycling Power; jeder Schritt nur weiter, wenn `updateValue` true zurückgab.

### Control Point (`0x2AD9`) auf der virtuellen Seite

- Jeder Write wird mit ATT-Erfolg beantwortet und zusätzlich per Indication `80 <op> 01` (Erfolg) quittiert – **auch nicht unterstützte Befehle**.
- `11` (Simulation): Steigung = Bytes 3–4 (sint16, 0,01 %), Crr = Byte 5, Cw = Byte 6 → an die Bike-Logik.
- `05` (Ziel-Leistung): Bytes 1–2 (uint16 W) → ERG.
- `04` (Widerstand): Byte 1 ÷ 10 → Stufe (nur wenn ERG aus).
- Den ersten empfangenen Befehl merkt sich QZ, damit „durchreichende“ Bike-Treiber (Renpho, Snode, FTMS) ihn ans echte Bike weitergeben können.
- Modus-Umschaltung: `05` schaltet ERG an; `04`, `11` (und Steigung) schalten ERG aus.

## 2. Zwift-spezifisch: virtuelle Gänge / „Zwift Play“-/„Zwift Hub“-Emulation

Optional emuliert QZ einen **Zwift-Hub-Trainer** mit Zwift-Play-ähnlichem Dienst. Damit funktionieren Zwifts **virtuelle Gänge** (Zwift „Ride“-Erlebnis).

| Rolle | UUID |
|---|---|
| Service | `00000001-19CA-4651-86E5-FA29DCDD09D1` |
| Write (von Zwift) | `00000003-19CA-4651-86E5-FA29DCDD09D1` |
| Notify (Daten) | `00000002-19CA-4651-86E5-FA29DCDD09D1` |
| Indicate (Antworten) | `00000004-19CA-4651-86E5-FA29DCDD09D1` |

Ablauf (Präfix-Erkennung der Zwift-Writes):

| Zwift schreibt (Präfix) | Bedeutung | QZ antwortet |
|---|---|---|
| `52 69 64 65 4F 6E 02` („RideOn“ + 02) | Handshake | zwei Info-Nachrichten auf Notify, dann `RideOn 02 00` auf Indicate |
| `41 08 05` | Geräteinfo-Anfrage | Protobuf mit Gerätedaten (QZ gibt sich als „KICKR CORE“ aus) |
| `00 08 88 04` | Anfrage Gangverhältnis | aktuelle Übersetzung |
| `04 22 …` | **Simulation** (Steigung als Protobuf-SInt) | Steigung übernehmen, Riding-Data senden |
| `04 2A …` | **Physikparameter / Gangverhältnis** (`GearRatioX10000`) | Gang ermitteln, bestätigen |
| `04 18 <varint>` | **ERG-Ziel-Leistung** | ERG |

Laufende Daten: Protobuf **HubRidingData** auf Notify (`03` + Nachricht): Feld 1 Leistung, 2 Trittfrequenz, 3 Geschwindigkeit×100, 4 Puls, 5/6 unbekannt (QZ erzeugt Feld 5 als langsam steigenden Zähler).
Protobuf-Schema (öffentlich bekannt, in QZ als `Zwift hub.proto`): `HubCommand { PowerTarget=3; Simulation=4 {Wind, InclineX100, CWa, Crr}; Physical=5 {GearRatioX10000=2, BikeWeightx100=4, RiderWeightx100=5} }`.

**Gänge:** Zwift sendet das Übersetzungsverhältnis ×10000 als Varint. QZ ordnet bekannte Werte den Gängen 1–24 zu (Ratio 0,75 … 5,49, siehe `power-and-erg.md`) und erzeugt daraus Gang-hoch/runter-Ereignisse. Für Widerstandsbikes wird der Gang dann als **Steigungs-Offset** umgesetzt.

Rechtliche Anmerkung: Das ist eine Emulation von Zwifts proprietärem Protokoll. Vor Nutzung in einer bezahlten App juristisch prüfen.

Weitere optionale Emulationen in QZ: **Wattbike-Atom** (Service `B4CC1223-BC02-4CAE-ADB9-1217AD2860D1`, sendet `seq 03 B6 <Gang>`), **Tacx-FE-C über BLE** (`6E40FEC1-…`), **virtuelles iFit-Bike** (Name `I_EB`, Dienst `00001533-1412-EFDE-1523-785FEABCD123`, nur Qt-Variante), **virtuelle Echelon-Brücke** (`echelon.md`).

## 3. DirCon (Wahoo Direct Connect, über WLAN/TCP)

Alternative zu BLE, wichtig wenn Zwift auf einem anderen Gerät (Apple TV, PC) läuft.

- **Bonjour/mDNS:** Dienst `_wahoo-fitness-tnp._tcp`, TXT-Einträge `ble-service-uuids` (z. B. `0x1826,…`), `mac-address`, `serial-number`.
- **Gerätename:** `Wahoo KICKR <ID>` (Rouvy-Modus: `ELITE AVANTI <ID> W`). Weitere Instanzen: `Wahoo HRM`, `Wahoo SPEED <ID>`.
- **Port:** Basis **36866** (+ Index je virtuellem Gerät).
- **Paketformat:** 6-Byte-Header `Version | Nachrichtentyp | Sequenz | Antwortcode | Länge (BE16)` + Nutzdaten.
  Typen: `01` Dienste entdecken, `02` Characteristics entdecken, `03` lesen, `04` schreiben, `05` Benachrichtigung an/aus, `06` unaufgeforderte Benachrichtigung, `07` unbekannt (mit Erfolg beantworten), `FF` Fehler.
  Antwortcodes: `00` Erfolg, `01` unbekannter Typ, `02` Fehler, `03` Dienst fehlt, `04` Characteristic fehlt, `05` Operation nicht erlaubt, `06` Schreiben fehlgeschlagen, `07` unbekanntes Protokoll.
  UUIDs werden als volle 128-Bit-Werte übertragen; Characteristic-Einträge = 16 Byte UUID + 1 Byte Eigenschaften (`01` read, `02` write, `04` notify, `08` indicate).
- **Inhalt:** dieselben FTMS-Characteristics wie über BLE (`0x2ACC` = `83 14 00 00 0C E0 00 00`, `0x2AD6`, `0x2AD9`, `0x2AD2`, `0x2AD3`), plus `0xE005` (Wahoo-spezifischer Write) und optional Zwift-Play-Characteristics.
- Info.plist der ausgelieferten App: `NSLocalNetworkUsageDescription` + `NSBonjourServices` = `_wahoo-fitness-tnp._tcp`, `_openbikecontrol._tcp`, `_qz_ipad._tcp`, `_qz_iphone._tcp`.

## 4. OpenBikeControl (MyWhoosh-Fernbedienung)

Neu in QZ: Gangschaltung/Steuertasten für MyWhoosh über das offene „OpenBikeControl“-Protokoll.
- mDNS `_openbikecontrol._tcp`, Hostname `qdomyos-openbikecontrol`, TXT: `version=1`, `id`, `name`, `service-uuids`, `manufacturer`, `model`.
- TCP **und** UDP auf Port **36867**.
- Nachricht „Tastenstatus“: `01` + Paare `<Tasten-ID> <Zustand>`. IDs: `01` Gang hoch, `02` Gang runter, `10–17` Navigation, `18/19` Lenken, `20` Emote, `37` U-Turn, `40` Kamera. Gangtasten werden als Drücken + sofortiges Loslassen (`00`) gesendet.
- Weitere Typen: `02` Gerätestatus, `03` Haptik, `04` App-Info.

Für uns spannend: **virtuelle Gänge in MyWhoosh ohne Zwift-Protokoll**.

## 5. ERG-relevante Punkte

- Zwift schickt in ERG `05 <W>`; in SIM `11 …`. Eine App darf nur eines aktiv haben → Modusflag wie QZ.
- QZ quittiert alles mit Erfolg; das ist pragmatisch, verhindert Abbrüche bei Bikes ohne Aktor.
- Die Steigung kommt in 0,01 %; QZ rechnet daraus Stufe (`power-and-erg.md`).

## REA-Befund (ausgelieferte App)

Statische Prüfung von `/Applications/qdomyoszwift.app/Wrapper/qdomyoszwift.app` (iOS-Build „Designed for iPad“, Version 2.21/1448; Info.plist per REA `inspect_plist`, Evidence `ev_e283225c…`):
- UIBackgroundModes `bluetooth-central` + `bluetooth-peripheral` (beides nötig für Bike + virtuelles Gerät im Hintergrund).
- Im Binary gefunden (Qt-Strings in UTF-16): Domyos-Dienst-UUID, Echelon-UUID, `Domyos-Bike`, `KEEP_BIKE_`, `SCHWINN 170/270`; in UTF-8: Zwift-Play-UUID, `_wahoo-fitness-tnp._tcp`, `openbikecontrol`. → Quellstand und ausgelieferte Version passen zusammen.
- Nicht gefunden: `Tacx Neo 17867`, `QZ SMART TRAINER` (Swift-Strings können anders abgelegt sein) → **unbestätigt** für 2.21.
- Laufzeit-Beobachtung der Werbung wurde **nicht** gemacht: dafür bräuchte es einen BLE-Sniffer oder ein zweites Gerät; ohne Nutzerfreigabe nicht gestartet.

## Quellen
- `src/ios/virtualbike_zwift.swift`, `src/ios/BLEPeripheralManager.swift`
- `src/virtualdevices/virtualbike.cpp`
- `src/characteristics/characteristicwriteprocessor2ad9.cpp`, `characteristicwriteprocessor.cpp`
- `src/devices/dircon/*`, `src/mywhooshlink.cpp`, `src/devices/zwifthubbike/Zwift hub.proto`
