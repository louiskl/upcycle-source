#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Writes the INPUT side of the shared test vectors (core/testdata/*.json).

The expected outputs ("out") come from the Swift app, the reference implementation:
    python3 core/tools/vectors.py          # inputs, keeps existing outputs of unchanged cases
    core/tools/record.sh                   # runs the Swift vector test in record mode, fills "out"
Kotlin (`./gradlew jvmTest`) and Swift (`VectorTests`) then check against the same files.

Case: {"fn": name, "args": {...}, "out": ...}. "swift": false marks logic that is private in the
iOS app (bridge packets, inline formulas); its "out" is written by hand here and only Kotlin runs it.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "testdata")


def hx(bs):
    return "".join(f"{b & 0xFF:02x}" for b in bs)


def b(n, sets=None):
    a = [0] * n
    for i, v in (sets or {}).items():
        a[i] = v
    return hx(a)


def c(fn, out=None, swift=True, **args):
    case = {"fn": fn, "args": args}
    if not swift:
        case["swift"] = False
        case["out"] = out
    return case


def le16(v):
    return [v & 0xFF, (v >> 8) & 0xFF]


def be16(v):
    return [(v >> 8) & 0xFF, v & 0xFF]


files = {}

# ---------------------------------------------------------------- shared helpers, levels, power
files["power"] = [
    *[c("levels.device", app=a, lo=lo, hi=hi) for a in (0, 1, 2, 12, 16, 17, 31, 32, 40) for lo, hi in ((1, 15), (0, 23), (1, 100), (0, 100), (1, 32), (1, 24))],
    *[c("levels.app", device=d, lo=lo, hi=hi) for d in (0, 1, 2, 8, 12, 15, 24, 32, 36, 200) for lo, hi in ((1, 15), (1, 24), (1, 32), (1, 36))],
    *[c("levels.speed", cadence=x) for x in (0, 1, 60, 85, 120)],
    c("bytes.sum8", hex="f0b1010a"), c("bytes.sum8", hex="ffffff"), c("bytes.xor8", hex="440501f9"), c("bytes.xor8", hex=""),
    *[c("power.estimate", level=l, cadence=cd, factor=f) for l, cd, f in
      ((12, 85, 0.16), (32, 0, 0.16), (1, 1, 0.16), (22, 70, 0.16), (2, 100, 0.16), (12, 85, 0.2), (32, 120, 0.4), (7, 33, 0.123))],
    *[c("power.distanceStep", speedKmh=s, dt=dt) for s, dt in ((30, 1), (30, 0.5), (30, 5), (30, -1), (0, 1), (36, None), (25.5, 2))],
    *[c("erg.level", watts=w, cadence=cd, factor=f, minLevel=m) for w, cd, f, m in
      ((163, 85, 0.16, 2), (2000, 60, 0.16, 2), (10, 100, 0.16, 2), (200, 0, 0.16, 3), (150, 90.333, 0.16, 2), (250, 75, 0.0, 2), (120, 80, 0.2, 1))],
    *[c("manager.looksLikeFitness", name=n, services=s) for n, s in
      (("Kopfhörer", []), ("", ["1826"]), ("", ["180D"]), ("mrk-x", []), ("My Bike", []), ("Cycle Pro", []), ("ZWIFT HUB", []), ("Watch", ["FFF0"]))],
]

# ---------------------------------------------------------------- FTMS + standard sensors
ftms_flags = (1 << 2) | (1 << 4) | (1 << 5) | (1 << 6)
files["ftms"] = [
    c("ftms.indoorBikeData", hex=hx(le16(ftms_flags) + [0x10, 0x0B, 0xAA, 0x00, 0xE8, 0x03, 0x00, 0x0C, 0x00, 0xC8, 0x00])),
    c("ftms.indoorBikeData", hex="0500aa00"),
    c("ftms.indoorBikeData", hex="440010"),
    c("ftms.indoorBikeData", hex=""),
    c("ftms.indoorBikeData", hex=hx(le16(0x3FE) + [1, 2, 3, 4, 0xB4, 0, 5, 6, 0x10, 0x27, 0, 0xF6, 0xFF, 0x2C, 0x01, 7, 8, 9, 10, 11, 12, 13, 140])),
    c("ftms.indoorBikeData", hex=hx(le16(0x0044) + [0xC4, 0x09, 0x9C, 0x00, 0x38, 0xFF])),
    c("ftms.features", hex=hx([0, 0x40, 0, 0, 0x0C, 0x20, 0, 0])),
    c("ftms.features", hex="0000000000000000"), c("ftms.features", hex="00000000"),
    c("ftms.range", hex="0a00e8030a00"), c("ftms.range", hex="0000c8000500"), c("ftms.range", hex="e8030a000a00"), c("ftms.range", hex="0a00"),
    *[c("ftms.deviceValue", min=mn, max=mx, step=st, level=l, appMax=32) for mn, mx, st in ((1, 100, 1), (0, 20, 0.5), (1, 80, 1), (0, 10, 0), (1, 24, 1)) for l in (1, 2, 12, 16, 31, 32)],
    *[c("ftms.appLevel", min=mn, max=mx, step=1, value=v, appMax=32) for mn, mx in ((1, 100), (1, 24), (5, 5), (0, 32)) for v in (0, 1, 12, 24, 50, 100, 150, 500)],
    c("ftms.controlPoint", hex="800001"), c("ftms.controlPoint", hex="800405"), c("ftms.controlPoint", hex="810001"),
    c("ftms.controlPoint", hex="801102"), c("ftms.controlPoint", hex="800009"), c("ftms.controlPoint", hex="8000"),
    *[c("ftms.cmd", op="setResistance", value=v) for v in (12.4, 12.5, 0, 300, -3)],
    *[c("ftms.cmd", op="setResistance16", value=v) for v in (12.4, 1, 4000, -2.5)],
    *[c("ftms.cmd", op="setTargetPower", value=v) for v in (250, 0, -10, 40000)],
    *[c("ftms.cmd", op="simulation", value=v) for v in (2.5, -1, 0, 2.43, 400, -0.005)],
    *[c("ftms.cmd", op=o, value=0) for o in ("requestControl", "startOrResume", "stop")],
    *[c("ftms.quirks", name=n) for n in ("", "Domyos-Bike-1", "RQ123", "R-Q-12345", "RQ1234", "TF-123", "TF-T12", "IC Bike 1", "C7-1234",
                                          "C7-12345678901234", "C9 abc", "JFBK5.0-x", "SL010-1", "MRK-S36C-9", "Suito", "D500V2-x", "USDC-D700-3",
                                          "S18", "ICSE", "YPBM123456", "YPBM12", "Magnus 1", "Echelon", "IC3.5_21_B650")],
    c("cps.power", hex=hx(le16(0) + le16(200))),
    c("cps.power", hex=hx(le16(1 << 5) + le16(-5 & 0xFFFF) + le16(1234) + le16(4321))),
    c("cps.power", hex=hx(le16((1 << 4) | (1 << 5) | 1 | 4) + le16(300) + [50] + le16(99) + [1, 2, 3, 4] + le16(2048) + le16(7) + le16(1024))),
    c("cps.power", hex=hx(le16(1 << 5) + le16(100) + [1, 2])),
    c("cps.power", hex="0000"),
    c("csc.measure", hex=hx([3, 1, 0, 0, 0] + le16(500) + le16(12) + le16(3000))),
    c("csc.measure", hex=hx([2] + le16(65535) + le16(1))),
    c("csc.measure", hex=hx([1, 5, 0, 0, 0] + le16(10))), c("csc.measure", hex="00"), c("csc.measure", hex=""), c("csc.measure", hex="0201"),
    c("cadence.track", steps=[
        {"revolutions": 10, "eventTime": 1000, "tps": 1024, "t": 0},
        {"revolutions": 11, "eventTime": 1700, "tps": 1024, "t": 0.7},
        {"revolutions": 12, "eventTime": 2400, "tps": 1024, "t": 1.4},
        {"revolutions": 12, "eventTime": 2400, "tps": 1024, "t": 2.5},
        {"expire": True, "t": 3.0}, {"expire": True, "t": 3.5},
        {"revolutions": 65535, "eventTime": 65000, "tps": 1024, "t": 4},
        {"revolutions": 1, "eventTime": 1000, "tps": 1024, "t": 4.8},
        {"revolutions": 3, "eventTime": 3048, "tps": 2048, "t": 5.8},
    ]),
]

# ---------------------------------------------------------------- driver matching
names = [("PitPat-S01", []), ("", ["FBA0"]), ("", ["FBB0"]), ("PitPat-S01", ["FBA0", "1826"]), ("IC Bike", ["1826"]), ("Kopfhörer", []),
         ("Domyos-Bike-1234", []), ("Domyos-Bike-1234", ["1826"]), ("DomyosBridge", []), ("ECH-SPORT-1", []), ("ECH-ROW-1", []), ("ECHO_BIKE", ["1826"]),
         ("EW-BK-123", []), ("AF7019E", []), ("YESOUL", []), ("YESOUL", ["1826"]), ("YS_G1M_1234", []), ("MRK-S01-1", []), ("MRK-S26S-1", ["1826"]),
         ("X100-1", []), ("H9110 OSAKA", []), ("FS-1234", []), ("FS-1234", ["1826"]), ("FS-1234", ["1826", "FFF0"]), ("SCHWINN 170/270", []),
         ("LIFESPAN-1", []), ("KEEP_BIKE_1", []), ("KEEP_CC_2", []), ("LCB-1", []), ("R92-7", []), ("TC123", []), ("RI009R x", []), ("TUN 1", []),
         ("Fithiway", []), ("BIKZU_1", []), ("PASYOU-1", []), ("IBIKING+", []), ("VIRTUFIT-1", []), ("VIFHTR2.1", []), ("ADIDAS 1234", []),
         ("ADIDAS 12", []), ("CARDIOFIT 1", []), ("HT12345678", []), ("HT12345678", ["1826"]), ("XXXCARE1234", []), ("BFCP1", []), ("HT123456789", []),
         ("HT1234567890", []), ("X-BIKE", []), ("PAFERS_1", []), ("NAUTILUS B616", []), ("FLYWHEEL 1", []), ("MCF-1", []), ("IC123456", []),
         ("IC BIKE1", []), ("CHRONO 1", []), ("XQ1234567890", []), ("XCX-1", ["1826", "1818"]), ("MEPANEL", []), ("WLT8266BM", []),
         ("JFIC1", ["1826"]), ("MYCYCLING", []), ("INDOORCYCLE", []), ("MAGNUS 1", []), ("MAGNUS 1", ["1826"]), ("BKOOLSMARTPRO", []),
         ("ERGO C12", []), (">CABLE", []), ("MD12345", []), ("BIKE 1", []), ("Power", ["1818"]), ("Cad", ["1816"]), ("Watch", ["180D"])]
files["matching"] = [c("drivers.match", name=n, services=s) for n, s in names]

# ---------------------------------------------------------------- proprietary drivers
pit = lambda level=12, odo=123, speed=234, cad=85: b(30, {5: level, 7: odo >> 8, 8: odo & 255, 23: speed >> 8, 24: speed & 255, 25: cad})
dom = b(26, {0: 0xF0, 1: 0xBC, 6: 0x00, 7: 0xE6, 9: 80, 12: 0x00, 13: 0x0C, 14: 8})
db20 = b(20, {0: 0xF0, 1: 0xDB})
files["drivers"] = [
    c("pitpat.parse", hex=pit()), c("pitpat.parse", hex=pit(0, 0, 0, 0)), c("pitpat.parse", hex=pit(32, 0, 0xFFFF, 255)),
    c("pitpat.parse", hex="6a065182010cd843"), c("pitpat.parse", hex=""),
    *[c("pitpat.resistance", level=l) for l in (0, 1, 12, 32, 99)],

    c("domyos.parse", hex=dom), c("domyos.parse", hex="f0ac9c"), c("domyos.parse", hex=b(26, {14: 0, 9: 0})),
    *[c("domyos.resistance", level=l) for l in (-1, 1, 5, 15, 99)],
    c("domyos.init", startPressed=False), c("domyos.init", startPressed=True),
    c("domyos.reassemble", chunks=[dom[:40], dom[40:], db20, b(7), dom[:40], "010203", dom, b(20, {0: 0xF0, 1: 0xDD}), "0102030405"]),

    c("echelon.parse", hex="f0d2010ccf"), c("echelon.parse", hex=b(13, {0: 0xF0, 1: 0xD1, 7: 1, 8: 0xF4, 10: 90})),
    c("echelon.parse", hex=b(8, {0: 0xF0, 1: 0xE0})), c("echelon.parse", hex="f0a5010ea4"), c("echelon.parse", hex="f0d201"), c("echelon.parse", hex="00"),
    *[c("echelon.poll", counter=x) for x in (0, 1, 200, 255)],
    *[c("echelon.resistance", level=l) for l in (0, 10, 32, 40)],
    *[c("echelon.watts", level=l, cadence=cd) for l, cd in ((0, 0), (1, 5), (12, 85), (32, 100), (32, 110), (40, 55), (-1, 30), (20, 99))],

    c("sportstech.parse", hex=b(20, {9: 0, 10: 0xC8, 12: 1, 13: 0x0E, 17: 75})), c("sportstech.parse", hex=b(20, {10: 0xC8})), c("sportstech.parse", hex=b(19)),
    *[c("sportstech.resistance", level=l) for l in (-2, 0, 8, 23, 30)],

    c("yesoul.parse", hex=b(12, {2: 0, 3: 0x7B, 4: 15, 6: 80, 7: 0, 8: 0xFA})), c("yesoul.parse", hex=b(12, {4: 0, 7: 1})), c("yesoul.parse", hex=b(11)),

    *[c("fitshow.variant", name=n) for n in ("MRK-S01", "MRK-S26S-1", "MRK-R1", "X100-2", "H9110 OSAKA 1", "fs-1", "other")],
    c("fitshow.parse", hex=b(15, {5: 12, 6: 80, 9: 0xD0, 10: 0x07}), variant="merach"),
    c("fitshow.parse", hex=b(15, {5: 30, 6: 0, 9: 5}), variant="h9110"),
    c("fitshow.parse", hex=b(15, {5: 1, 6: 60, 9: 0x05}), variant="virtufit"),
    c("fitshow.parse", hex=b(14, {6: 0xFA, 7: 0, 8: 77}), variant="generic"),
    c("fitshow.parse", hex=b(13), variant="merach"), c("fitshow.parse", hex=b(15), variant="generic"),
    *[c("fitshow.resistance", level=l) for l in (0, 1, 8, 24, 25, 32, 40)],
    *[c("fitshow.init", variant=v) for v in ("merach", "virtufit", "h9110", "generic")],
    c("fitshow.looksLikeBike", hex=b(14, {1: 0x42})), c("fitshow.looksLikeBike", hex=b(14, {1: 0x51})), c("fitshow.looksLikeBike", hex=b(12)),
    c("fitshow.looksLikeBike", hex=b(16)),

    c("schwinn170.run", steps=[
        {"hex": hx([0x11, 0x20, 0x00, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5]), "t": 0},
        {"hex": hx([0x11, 0x20, 0x00, 0x80, 10, 0, 0, 0] + le16(512) + [0] * 6 + [5]), "t": 0.5},
        {"hex": hx([0x11, 0x20, 0x00, 0, 11, 0, 0, 0] + le16(1024) + [0] * 6 + [6]), "t": 1.0},
        {"hex": hx([0x11, 0x20, 0x00, 0x80, 11, 0, 0, 0] + le16(1536) + [0] * 6 + [30]), "t": 1.5},
        {"hex": hx([0, 0, 0x61] + le16(1500) + [0x60] + le16(15000) + [0, 0, 0, 0x3E] + le16(123)), "t": 1.6},
        {"idle": True, "t": 2.0},
        {"idle": True, "t": 4.5},
        {"hex": hx([0, 0, 0x61] + le16(0) + [0x60] + le16(0) + [0, 0, 0, 0x3E] + le16(124)), "t": 5.0},
        {"idle": True, "t": 6.0},
        {"hex": hx([0x11, 0x20, 0x00, 0, 12, 0, 0, 0] + le16(65000) + [0] * 6 + [3]), "t": 7.0},
        {"hex": hx([0x11, 0x20, 0x00, 0, 13, 0, 0, 0] + le16(464) + [0] * 6 + [3]), "t": 8.0},
        {"hex": "0102", "t": 8.1},
    ]),

    c("lifespan.run", steps=[{"query": 0x91, "hex": "000005"}, {"query": 0x8A, "hex": "00000050"}, {"query": 0x85, "hex": "0000007b"},
                             {"query": 0x82, "hex": "00172d00"}, {"query": 0x84, "hex": "00000096"}, {"query": 0x84, "hex": "a1810096"},
                             {"query": 0x81, "hex": "00000000"}, {"query": 0x8A, "hex": "000000"}, {"query": 0x91, "hex": "a19100"}]),
    *[c("lifespan.watts", raw=r, level=l, cadence=cd) for r, l, cd in ((150, 5, 80), (150, 0, 80), (0, 5, 80), (150, 5, 0), (7, 3, 61))],

    c("keep.parseOld", hex=b(20, {14: 18, 16: 85, 17: 0, 18: 0xC8})), c("keep.parseOld", hex=b(20, {14: 0})), c("keep.parseOld", hex=b(19)),
    c("keep.payloads"),
    c("keep.frame", payload="01b53130362f37", seq=0x00A0, session=0x12345678),
    c("keep.frame", payload="02b53130362f34ff", seq=0x01A0, session=0xFFFFFFFF),
    c("keep.crc16", hex=""), c("keep.crc16", hex="313233343536373839"),
    *[c("keep.varint", value=v) for v in (0, 1, 127, 128, 300, 36000, 4294967296)],
    *[c("keep.resistancePayload", level=l) for l in (0, 1, 18, 36, 99)],
    c("keep.fields", hex="080110ac02"), c("keep.fields", hex="0a00"), c("keep.fields", hex="08"), c("keep.fields", hex=""),
    c("keep.parseNew", hex=hx([0xEF, 0x23, 0x32, 0x16, 0x55, 0x45, 0, 0, 0, 0, 0, 0, 0x01, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x37, 0xFF,
                               0x08, 0x05, 0x28, 0x12, 0x30, 0x55, 0x38, 0xC8, 0x01])),
    c("keep.parseNew", hex=hx([0xEF, 0x23, 0x32, 0x16, 0x55, 0x45, 0, 0, 0, 0, 0, 0, 0x01, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x37, 0xFF,
                               0x08, 0x05, 0x28, 0x00, 0x30, 0x00, 0x38, 0xC8, 0x01])),
    c("keep.parseNew", hex=hx([0xEF, 0x23, 0x32, 0x16, 0x55, 0x45, 0, 0, 0, 0, 0, 0, 0x01, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x37, 0xFF, 0x08, 0x00])),
    c("keep.parseNew", hex=hx([0xEF, 0x23, 0x32, 0x16, 0x55, 0x01, 0, 0, 0, 0, 0, 0, 0x02, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34, 0xFF, 0x08, 0x12])),
    c("keep.parseNew", hex=hx([0xEF, 0x23, 0x32, 0x16, 0x55, 0x01, 0, 0, 0, 0, 0, 0, 0x02, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34, 0xFF, 0x0A, 0x12])),
    c("keep.parseNew", hex=b(18)),
    c("keep.extract", chunks=["0011", "a5a5a000", "0300aabbcc", "", "ffff", "a5a5010002001122", "0000a5a5"]),
    c("keep.extractFramed", payloads=["01b53130362f37", "02b53130362f34ff0801"], session=7),

    c("sole.parse", hex=b(20, {1: 0x13, 7: 0, 8: 100, 10: 80, 11: 0x07, 12: 0xD0, 13: 0, 14: 0xFA})), c("sole.parse", hex=b(22, {1: 0x13, 13: 1})),
    c("sole.parse", hex=b(20, {1: 0x12})), c("sole.parse", hex=b(19, {1: 0x13})),
    c("sole.parseLevel", hex="5b02130a5d"), c("sole.parseLevel", hex="5b0213005d"), c("sole.parseLevel", hex="5b02120a5d"), c("sole.parseLevel", hex="5b02130a"),
    c("sole.step", **{"from": 5, "to": 8}), c("sole.step", **{"from": 8, "to": 5}), c("sole.step", **{"from": 5, "to": 5}),
    c("sole.init", r92=False), c("sole.init", r92=True),

    *[c("toorx.variant", name=n) for n in ("TC123", "TC12A", "x RI009R", "TUN 1", "FIT HI WAY", "BIKZU_9", "PASYOU-1", "IBIKING+", "VIRTUFIT",
                                           "VIFHTR1", "VIFHTR2.1", "ADIDAS 1234", "ADIDAS", "other")],
    c("toorx.parse", name="TC123", hex=b(21, {6: 3, 7: 51, 8: 1, 9: 86, 16: 3, 17: 51, 18: 13})),
    c("toorx.parse", name="TUN 1", hex=b(20, {8: 1, 9: 91, 16: 1, 17: 1, 18: 0})),
    c("toorx.parse", name="PASYOU-1", hex=b(19, {8: 2, 9: 1, 16: 4, 17: 1, 18: 40})),
    c("toorx.parse", name="TC123", hex=b(20)),
    *[c("toorx.resistance", name=n, level=l) for n in ("TC123", "VIRTUFIT", "ADIDAS 1234") for l in (0, 16, 40)],
    *[c("toorx.poll", name=n) for n in ("TC123", "TUN 1", "BIKZU_1")],

    *[c("sportsplus.variant", name=n) for n in ("CARDIOFIT1", "HT12345678", "HT1234567A", "ABCDCARE123", "CARE", "x")],
    *[c("sportsplus.poll", level=l) for l in (-1, 0, 12, 24, 30)],
    c("sportsplus.run", variant="cardiofit", steps=[b(12, {1: 0x20, 2: 0x09, 3: 0xC4}), b(12, {1: 0x30, 2: 0, 3: 150}), b(12, {1: 0x20}), b(12, {1: 0x10}), b(11)]),
    c("sportsplus.run", variant="ht", steps=[b(12, {1: 0x00, 2: 0x02, 3: 0x45}), b(12, {1: 0x10, 9: 0x01, 10: 0x23}), b(12, {1: 0x00})]),
    c("sportsplus.run", variant="care", steps=[b(12, {1: 0x30, 3: 0x85}), b(12, {1: 0x20})]),

    *[c("skandika.poll", level=l) for l in (0, 1, 16, 32, 40)],
    *[c("skandika.isX2000", name=n) for n in ("HT123456789", "ht123456789", "HT1234567890", "BFCP")],
    c("skandika.run", x2000=False, steps=["0000100000", "0000400000", b(12, {1: 0, 2: 0x02, 3: 0x45, 9: 0x01, 10: 0x50}), b(12, {1: 0x10, 2: 0, 3: 0x85}), b(6), b(13)]),
    c("skandika.run", x2000=True, steps=["000008000000", "0000100000", b(12, {1: 0x20, 2: 0x01, 3: 0x00}), b(12, {1: 0x30, 3: 0x90, 10: 0x99}), b(12, {1: 0})]),

    c("ultrasport.parse", hex=b(18, {5: 0, 6: 0x96, 10: 70})), c("ultrasport.parse", hex=b(18, {6: 9})), c("ultrasport.parse", hex=b(17)),
    c("pafers.parse", hex=b(10, {3: 28, 5: 12, 7: 80, 8: 0, 9: 0xB4})), c("pafers.parse", hex=b(10, {5: 0, 9: 3})), c("pafers.parse", hex=b(11)),
    *[c("pafers.resistance", level=l) for l in (0, 12, 30)],
    c("nautilus.parse", hex=b(14, {1: 70, 3: 0xC4, 4: 0x09, 6: 0x10, 7: 0x27}), mph=True),
    c("nautilus.parse", hex=b(14, {1: 70, 3: 0xC4, 4: 0x09, 6: 0x10, 7: 0x27}), mph=False),
    c("nautilus.parse", hex=b(14, {6: 5}), mph=True), c("nautilus.parse", hex=b(13), mph=True),

    c("flywheel.frame", id=0x0C, hex="0102"), c("flywheel.frame", id=0x01, hex=""),
    c("flywheel.extract", chunks=["00ff04", "0c0102", "0b55ff", "01", "ff0201", "0355ff03aa", "bbcc55"]),
    c("flywheel.parseLive", hex=hx(be16(250) + [0] * 7 + [88] + be16(312) + [9])), c("flywheel.parseLive", hex=hx(be16(250) + [0] * 11)),
    c("flywheel.parseLive", hex=b(12)),
    c("mcf.frame", cmd=0xD0, hex=""), c("mcf.frame", cmd=0xD5, hex="01" + "00" * 12), c("mcf.frame", cmd=0xD4, hex="00" * 13 + "1f0f" + "0102030405"),
    c("mcf.parse", hex=b(20, {1: 0xE5, 9: 0, 10: 0xC8, 11: 1, 12: 0x0E, 13: 7, 15: 90})), c("mcf.parse", hex=b(20, {1: 0xE4})), c("mcf.parse", hex=b(20, {1: 0xE5, 13: 0, 10: 3})),
    *[c("horizon.resistance", level=l) for l in (0, 1, 6, 12, 20)],
    c("horizon.parseVendor", hex=b(13, {11: 77, 12: 6})), c("horizon.parseVendor", hex=b(13)), c("horizon.parseVendor", hex=b(12)),
    c("inspire.parse", hex=b(8, {3: 80, 6: 20})), c("inspire.parse", hex=b(8)), c("inspire.parse", hex=b(9)),
    c("chrono.parse", hex=b(19, {6: 0xC4, 7: 0x09, 8: 170, 17: 0xC8, 18: 0})), c("chrono.parse", hex=b(19, {8: 1, 17: 5})), c("chrono.parse", hex=b(18)),
    c("volava.parse", hex=b(16, {0: 0xAA, 3: 0x80, 6: 0, 7: 0xC8, 11: 85, 14: 16})), c("volava.parse", hex=b(20, {0: 0xAA, 3: 0x80})),
    c("volava.parse", hex=b(16, {0: 0xAA, 2: 1, 3: 0x80})),
    c("xcx.parse", hex=b(20, {0: 0xFA, 1: 5, 6: 0xFA, 13: 85, 17: 200, 18: 16})), c("xcx.parse", hex=b(23, {0: 0xFA, 1: 5, 13: 0x2C, 14: 1, 18: 0, 19: 1})),
    c("xcx.parse", hex=b(21, {0: 0xFA, 1: 5})),
    c("mepanel.run", steps=["1e09c4", "2d0055", "690b54", "4400", "1e00", "2d0000"]),
    c("apex.parse", hex=b(10, {2: 0x31, 4: 42, 5: 13})), c("apex.parse", hex=b(10, {2: 0x31, 5: 40})), c("apex.parse", hex=b(10, {2: 0x30})),
    *[c("apex.command", t=t) for t in (0, 1, 2, 3, 4, 5, 6, 7, 10, 11, 15)],
    *[c("technogym.resistance", level100=l) for l in (1, 50, 100)], *[c("technogym.power", watts=w) for w in (-5, 150, 600)],
    *[c("cycleops.watts", level100=l) for l in (0, 55)], *[c("cycleops.erg", watts=w) for w in (-1, 200, 1000)],
    c("bkool.init", fitnessBike=False), c("bkool.init", fitnessBike=True),
    *[c("bkool.power", watts=w) for w in (-1, 250)], *[c("bkool.grade", grade=g) for g in (0, 5.5, -3.2, 10)],
    c("bkool.vendorCadence", hex="0000c00b00"), c("bkool.vendorCadence", hex="0000ffff00"), c("bkool.vendorCadence", hex="0000c00b"),
    *[c("kettler.power", watts=w, seq=s) for w, s in ((-5, 4), (180, 5), (300, 255))],
    c("npe.level", hex=b(20, {0: 0xFF, 1: 0x1F, 15: 16})), c("npe.level", hex=b(20, {0: 0xFF, 1: 0x1F})), c("npe.level", hex=b(20, {0: 0xFF, 1: 0x1E, 15: 3})),
]

# ---------------------------------------------------------------- programs, .zwo
zwo = """<workout_file>
    <author>Test</author>
    <name>Over-Unders</name>
    <sportType>bike</sportType>
    <workout>
        <Warmup Duration="300" PowerLow="0.40" PowerHigh="0.75"/>
        <IntervalsT Repeat="3" OnDuration="60" OffDuration="120" OnPower="1.20" OffPower="0.50"/>
        <SteadyState Duration="600" Power="0.88"/>
        <FreeRide Duration="120"/>
        <Cooldown Duration="180" PowerLow="0.60" PowerHigh="0.40"/>
    </workout>
</workout_file>"""
files["programs"] = [
    c("program.presets"),
    *[c("program.freeRide", minutes=m) for m in (10, 30, 60)],
    *[c("program.ftp", avg=w) for w in (0, 100, 220, 251)],
    *[c("program.format", seconds=s) for s in (0, 9, 60, 61, 3599, 3600, 7322)],
    *[c("program.level", out=o, swift=False, flat=f, delta=d, minLevel=m) for f, d, m, o in
      ((12, 0, 2, 12), (12, -11, 2, 2), (12, 25, 2, 32), (8, 4, 2, 12), (12, -3, 10, 10))],
    *[c("program.ergTarget", out=o, swift=False, ftp=f, percent=p) for f, p, o in ((150, 0.55, 83), (200, 0.9, 180), (250, 1.1, 275), (151, 0.5, 76))],
    c("zwo.parse", xml=zwo, fallback="Import"),
    c("zwo.parse", xml="<html></html>", fallback="Import"), c("zwo.parse", xml="kein xml", fallback="Import"),
    c("zwo.parse", xml='<workout_file><workout><SteadyState Duration="60" Power="0.7"/></workout></workout_file>', fallback="datei"),
    c("zwo.parse", xml='<workout_file><name>  Ramps </name><workout><Ramp Duration="45" PowerLow="0.5" PowerHigh="1.0"/>'
                       '<ramp duration="650" powerlow="1.0" powerhigh="0.5"/><MaxEffort Duration="30"/><FreeRide Duration="0"/>'
                       '<IntervalsT Repeat="0" OnDuration="30" OffDuration="0" OnPower="1.5"/><Cooldown Duration="0"/>'
                       '<SteadyState Duration="10"/></workout></workout_file>', fallback="x"),
    c("zwo.parse", xml="<workout_file><workout></workout></workout_file>", fallback="x"),
]

# ---------------------------------------------------------------- FTMS bridge (private in Swift: outputs by hand)
def round_half_away(x):
    import math
    return math.floor(x + 0.5) if x >= 0 else -math.floor(-x + 0.5)


def bridge_ibd(cad, w, spd, km, hr):
    flags = (1 << 2) | (1 << 4) | (1 << 6) | ((1 << 9) if hr > 0 else 0)
    def clamp(v, lo, hi): return max(lo, min(hi, v))
    p = le16(flags) + le16(clamp(round_half_away(spd * 100), 0, 65535)) + le16(clamp(cad * 2, 0, 65535))
    d = clamp(round_half_away(km * 1000), 0, 0xFFFFFFFF)
    p += [d & 255, (d >> 8) & 255, (d >> 16) & 255] + le16(clamp(w, -32768, 32767) & 0xFFFF)
    if hr > 0: p.append(clamp(hr, 0, 255))
    return hx(p)

ibd_cases = [(85, 163, 31.875, 1.234, 0), (0, 0, 0, 0, 0), (90, 250, 33.7, 12.3456, 142), (300, 40000, 700, 20000, 300), (60, -40000, 20.004, 0.0005, 1)]
files["bridge"] = [
    *[c("bridge.indoorBikeData", out=bridge_ibd(*a), swift=False, cadence=a[0], watts=a[1], speedKmh=a[2], distanceKm=a[3], heartRate=a[4]) for a in ibd_cases],
    *[c("bridge.cyclingPower", out=hx(le16(32) + le16(max(-32768, min(32767, w)) & 0xFFFF) + le16(r) + le16(t)), swift=False, watts=w, revs=r, time=t)
      for w, r, t in ((200, 10, 1024), (-5, 65535, 0), (50000, 1, 2))],
    *[c("bridge.heartRate", out=hx([0, min(bpm, 255)]), swift=False, bpm=bpm) for bpm in (60, 142, 300)],
]

# Crank counter: advanceCrankCounter() with a 0.5 s notify interval, mirrored here.
def crank(cads):
    frac, revs, time, out = 0.0, 0, 0, []
    for cd in cads:
        if cd > 0:
            frac += cd / 60.0 * 0.5
            whole = int(frac)
            if whole > 0:
                frac -= whole
                revs = (revs + whole) & 0xFFFF
                ticks = max(0, min(65535, int(round_half_away(60.0 / cd * whole * 1024.0))))
                time = (time + ticks) & 0xFFFF
        out.append({"revs": revs, "time": time})
    return out

crank_steps = [85, 85, 85, 0, 120, 120, 7, 7, 7, 200] + [180] * 6
files["bridge"].append(c("bridge.crank", out=crank(crank_steps), swift=False, steps=crank_steps))

def cp(hexs, flat=12, slope=2.0, minLevel=2, cadence=0, ergHandler=False):
    bs = bytes.fromhex(hexs)
    op, res, level, target = bs[0], 1, None, None
    if op == 0x04:
        if len(bs) >= 2: level = min(max(bs[1] // 10, 1), 32)
    elif op == 0x05:
        if len(bs) >= 3:
            w = int.from_bytes(bs[1:3], "little", signed=True)
            if ergHandler: target = w
            elif w <= 0: level = 1
            else: level = min(max(int(round_half_away(w / (max(cadence, 60) * 0.09))), 1), 32)
    elif op == 0x11:
        if len(bs) >= 5:
            g = int.from_bytes(bs[3:5], "little", signed=True) / 100
            level = min(max(int(round_half_away(flat + g * slope)), minLevel), 32)
    elif op not in (0x00, 0x01, 0x07, 0x08):
        res = 2
    return {"response": hx([0x80, op, res]), "level": level, "targetWatts": target}

cp_cases = [("00", {}), ("01", {}), ("0450", {}), ("0405", {}), ("04ff", {}), ("04", {}), ("05fa00", {}), ("05fa00", {"cadence": 90}),
            ("05fa00", {"ergHandler": True}), ("050000", {}), ("05c8", {}), ("07", {}), ("0801", {}), ("110000fa002833", {}),
            ("1100009cff2833", {}), ("110000e8fc2833", {}), ("110000f4012833", {"flat": 8, "slope": 1.5, "minLevel": 3}), ("11000000", {}), ("99", {})]
files["bridge"] += [c("bridge.controlPoint", out=cp(h, **kw), swift=False, hex=h, **{"flat": 12, "slope": 2.0, "minLevel": 2, "cadence": 0, "ergHandler": False, **kw})
                    for h, kw in cp_cases]

# ---------------------------------------------------------------- rides, export, zones
def samples(n, seed):
    out = []
    for t in range(1, n + 1):
        cad = 0 if (t + seed) % 7 == 0 else 70 + (t * 13 + seed) % 30
        w = 0 if cad == 0 else 100 + (t * 37 + seed) % 150
        spd = round(cad * 0.375, 3)
        hr = 0 if t < 3 else 110 + (t * 7 + seed) % 40
        out.append([t, w, cad, spd, hr, 10 + t % 5])
    return out

rides = [
    {"date": 1796119200, "name": "Morgenrunde", "distanceKm": 0.512, "samples": samples(40, 1)},
    {"date": 1796119200.5, "name": "Leer", "distanceKm": 0, "samples": []},
    {"date": 1796119200, "name": "Ohne Puls", "distanceKm": 0, "samples": [[1, 120, 80, 30, 0, 12], [2, 0, 0, 0, 0, 12], [3, 70000, 300, 36.04, 0, 12]]},
    {"date": 600000000, "name": "vor FIT-Epoche", "distanceKm": 2, "samples": [[1, 100, 60, 22.5, 255, 3], [5, 110, 61, 22.875, 100, 3]]},
]
files["ride"] = [
    *[c("ride.stats", **r) for r in rides],
    *[c("ride.distances", **r) for r in rides],
    *[c("export.tcx", **r) for r in rides],
    *[c("export.fit", **r) for r in rides],
    c("export.fitCRC", hex=""), c("export.fitCRC", hex="0e10540800000000"), c("export.fitCRC", hex="2e464954"),
    *[c("zones.limits", maxHR=m) for m in (190, 175, 201)],
    *[c("zones.zone", bpm=bpm, limits=[114, 133, 152, 171]) for bpm in (0, -1, 100, 114, 140, 171, 200)],
    *[c("zones.valid", limits=l) for l in ([114, 133, 152, 171], [40, 50, 60, 70], [41, 50, 60, 70], [100, 100, 120, 130], [100, 120, 130])],
]

# ---------------------------------------------------------------- 1.0.1 + Pro logic (UTC, weeks start Monday)
import random
def rsamples(n, seed, hr=True, gap_at=None, stop_every=None, drift=0):
    rnd = random.Random(seed)
    out, t = [], 0
    for i in range(n):
        t += 4 if gap_at and i == gap_at else 1
        stopped = stop_every and i % stop_every == stop_every - 1
        cad = 0 if stopped else 75 + rnd.randint(0, 20)
        w = 0 if stopped else 120 + rnd.randint(0, 60) + (drift * i // max(1, n))
        out.append([t, w, cad, round(cad * 0.375, 3), (115 + rnd.randint(0, 30) + (8 * i // max(1, n) if hr == "drift" else 0)) if hr else 0, 12])
    return out

def uid(n): return f"00000000-0000-0000-0000-{n:012d}"
DAY = 86400
T0 = 1796083200   # Mon 30 Nov 2026 00:00 UTC
def ride(n, day, hour, samples, km, program=None, completed=None, bridge=None, watch=None, name="R"):
    return {"id": uid(n), "date": T0 + day * DAY + hour * 3600, "name": name, "distanceKm": km, "samples": samples,
            "programId": program, "completedProgram": completed, "bridgeSeconds": bridge, "watchHeartRate": watch}

hist = [
    ride(1, -30, 6, rsamples(700, 1), 4.2, watch=True),
    ride(2, -23, 18, rsamples(1900, 2), 12.5, "first-ride", True),
    ride(3, -22, 23, rsamples(650, 3, hr=False), 3.9, bridge=120),
    ride(4, -16, 18, rsamples(1250, 4), 9.1, "intervals", True),
    ride(5, -15, 19, rsamples(400, 5, stop_every=50), 2.2, "intervals", False),
    ride(6, -14, 18, rsamples(1300, 6), 9.8, "ftp-test", True),
    ride(7, -9, 18, rsamples(1800, 7, gap_at=900), 14.0),
    ride(8, -8, 18, rsamples(1700, 8, drift=40), 13.3),
    ride(9, -2, 7, rsamples(1750, 9, hr="drift"), 13.6, name="Drift"),
    ride(10, 0, 18, rsamples(1800, 10, drift=-60), 15.2),
    ride(11, 15, 18, rsamples(320, 11), 2.0),
    ride(12, 16, 18, rsamples(330, 12), 2.1),
]
plan = {"aim": "fit", "perWeek": 3, "start": T0 - 21 * DAY, "days": [2, 4, 6]}
# Shared fixtures (core/testdata/fixtures.json): cases name them ("hist", a ride id) instead of repeating them.
fixtures = {"hist": hist, "plan": plan}
with open(os.path.join(OUT, "fixtures.json"), "w") as fx:
    json.dump(fixtures, fx, separators=(",", ":"))
ids = [h["id"] for h in hist]
files["pro"] = [
    *[c("ride.longestNonstop", ride=i) for i in ids[:8]],
    c("ride.longestNonstop", samples=[[1, 100, 80, 30, 0, 1], [2, 0, 0, 0, 0, 1], [3, 100, 80, 30, 0, 1], [7, 100, 80, 30, 0, 1], [8, 100, 80, 30, 0, 1]]),
    *[c("ride.zoneSeconds", ride=i, limits=[114, 133, 152, 171]) for i in ids[:4]],
    *[c("ride.splits", ride=i, unitKm=u) for i in ids[:4] for u in (1.0, 1.609344)],
    c("ride.minutesPerDay", rides="hist"),
    *[c("ach.evaluate", rides="hist", count=n, goal=g) for n, g in ((12, 1), (12, 2), (3, 3), (8, 1))],
    *[c("ach.week", rides="hist", goal=g, now=T0 + d * DAY) for g in (1, 2) for d in (0, 3, 9, 16, 30)],
    *[c("ach.winterPhase", now=T0 + d * DAY) for d in (-1, 0, 13, 14, 20, 37, 38, 60)],
    *[c("plan.sessions", aim=a, perWeek=p, week=w) for a in ("lose", "race", "fun", "fit", "x") for p in (0, 2, 5) for w in (0, 1, 4, 6)],
    *[c("plan.progress", aim="fit", perWeek=3, start=plan["start"], rides="hist", now=T0 + d * DAY) for d in (-25, -14, 0, 3, 8, 30)],
    *[c("plan.progress", aim=a, perWeek=4, start=plan["start"], rides="hist", now=T0 + 2 * DAY) for a in ("lose", "race", "fun")],
    *[c("insights.make", ride=i, rides="hist", limits=[114, 133, 152, 171]) for i in ids],
    *[c("insights.similar", ride=i, rides="hist") for i in ids[6:10]],
]


# ---------------------------------------------------------------- write, keeping recorded outputs
def canon(v):
    # Swift's JSONSerialization writes 1.0 as 1: compare numbers by value.
    if isinstance(v, float) and v.is_integer(): return int(v)
    if isinstance(v, list): return [canon(x) for x in v]
    if isinstance(v, dict): return {k: canon(x) for k, x in v.items()}
    return v

os.makedirs(OUT, exist_ok=True)
for name, cases in files.items():
    path = os.path.join(OUT, f"{name}.json")
    old = {}
    if os.path.exists(path):
        for k in json.load(open(path)):
            if "out" in k and k.get("swift", True):
                old[json.dumps(canon([k["fn"], k["args"]]), sort_keys=True)] = k["out"]
    for k in cases:
        key = json.dumps(canon([k["fn"], k["args"]]), sort_keys=True)
        if k.get("swift", True) and key in old:
            k["out"] = old[key]
    with open(path, "w") as f:
        json.dump(cases, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print(f"{name}.json: {len(cases)} cases")
