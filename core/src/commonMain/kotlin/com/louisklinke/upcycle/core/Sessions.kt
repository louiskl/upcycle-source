// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.max

// What each driver does over a connection (iOS: the non-static parts of PitPatBridge/Bike/*Driver.swift),
// without Bluetooth: the platform's link layer discovers the GATT layout, subscribes, paces writes and
// calls in here; the session answers with commands and readings through `SessionLink`.

/** GATT layout a driver needs. `service` null = every service; `notify` empty = every notifying characteristic. */
data class GattSpec(
    val service: String?,
    val write: List<String>,
    val notify: List<String>,
    /** Read once after discovery (FTMS feature and range). */
    val read: List<String> = emptyList(),
)

/** What the platform's Bluetooth link provides to a session. UUIDs as in `uuid()`. */
interface SessionLink {
    /**
     * Queue a command: one in flight; the next after the bike answers (`isAnswer`) or after 300 ms;
     * longer than 20 bytes goes out in 20-byte pieces. `retries` > 0: re-send while unanswered.
     * `characteristic` null = the session's write characteristic.
     */
    fun send(bytes: ByteArray, retries: Int = 0, characteristic: String? = null, withResponse: Boolean = false)
    fun reading(r: BikeReading)
    fun log(message: String)
    /** Monotonic seconds. */
    fun now(): Double
}

abstract class DriverSession(protected val name: String, protected val link: SessionLink) {
    abstract val gatt: GattSpec
    abstract val capabilities: BikeCapabilities
    /** Seconds between polls (while nothing is queued). */
    open val pollInterval = 1.0
    /** How often each init command is re-sent while unanswered. */
    open val initRetries = 0
    open val initSequence: List<ByteArray> get() = emptyList()

    /** Set by the link: the write characteristic it found (first of `gatt.write` that exists). */
    var writeCharacteristic: String? = null
    /** Set by the link: the last command written (question/answer protocols). */
    var lastCommand: ByteArray? = null
    /** Rider's "resistance only on the console" switch (FTMS only, as iOS 14.12.2026): read, never set. */
    var riderReadOnly = false
    open val canBeReadOnly: Boolean get() = false

    /** Notifications are on: the default sends the init sequence. */
    open fun start() = initSequence.forEach { link.send(it, initRetries) }
    open fun poll(): ByteArray? = null
    /** Once a second; `targetLevel` is the app level the bike should be at. */
    open fun tick(targetLevel: Int) {}
    /** The target level changed. */
    open fun setLevel(level: Int) {}
    /** ERG on the bike; false if it can't. */
    open fun setTargetPower(watts: Int): Boolean = false
    /** Treadmill belt speed, only on the rider's tap. False if it can't. */
    open fun setSpeed(kmh: Double): Boolean = false
    /** Treadmill incline in percent. False if it can't. */
    open fun setIncline(percent: Double): Boolean = false
    /** Start/stop the belt (treadmills that need it). */
    open fun startStop(start: Boolean) {}
    /** Machine kind; FTMS learns it from the first data packet. */
    open val equipment: Equipment get() = Equipment.bike
    /** Whether a notification answers the command in flight. */
    open fun isAnswer(data: ByteArray) = true
    abstract fun received(data: ByteArray, from: String)

    companion object {
        /** The session for a matched driver (`BikeDrivers.driver(...).id`). */
        fun create(driverId: String, name: String, link: SessionLink): DriverSession = when (driverId) {
            "PitPatTreadmillDriver" -> PitPatTreadmillSession(name, link)
            "KingsmithDriver" -> KingsmithSession(name, link)
            "EslinkerDriver" -> EslinkerSession(name, link)
            "EchelonRowerDriver" -> EchelonRowerSession(name, link)
            "PitPatDriver" -> PitPatSession(name, link)
            "DomyosDriver" -> DomyosSession(name, link)
            "EchelonDriver" -> EchelonSession(name, link)
            "SportstechDriver" -> SportstechSession(name, link)
            "YesoulDriver" -> SimpleSession(name, link, GattSpec("FFF0", listOf("FFF1"), listOf("FFF4")), Yesoul.initSequence, BikeCapabilities(true, false), Yesoul::parse)
            "FitShowDriver" -> FitShowSession(name, link)
            "Schwinn170Driver" -> Schwinn170Session(name, link)
            "LifespanDriver" -> LifespanSession(name, link)
            "KeepDriver" -> KeepSession(name, link)
            "SoleDriver" -> SoleSession(name, link)
            "ToorxDriver" -> ToorxSession(name, link)
            "ToorxTreadmillDriver" -> ToorxSession(name, link, treadmill = true)
            "ToorxOriginalDriver" -> ToorxSession(name, link, original = true)
            "SportsplusDriver" -> SportsplusSession(name, link)
            "SkandikaDriver" -> SkandikaSession(name, link)
            "UltrasportDriver" -> SimpleSession(name, link, GattSpec("FFF0", listOf("FFF6"), listOf("FFF6")), Ultrasport.initSequence,
                BikeCapabilities(true, false), Ultrasport::parse, poll = Ultrasport.a)
            "PafersDriver" -> PafersSession(name, link)
            "NautilusDriver" -> NautilusSession(name, link)
            "FlywheelDriver" -> FlywheelSession(name, link)
            "MCFDriver" -> SimpleSession(name, link, NORDIC_UART, Mcf.initSequence, BikeCapabilities(true, false), Mcf::parse,
                poll = Mcf.i6, pollInterval = 0.3)
            "InspireDriver" -> SimpleSession(name, link, GattSpec("7EE7E1FA-6FD8-4CBD-B648-A2CDCFA4E7F4", emptyList(),
                listOf("7EE72AD1-6FD8-4CBD-B648-A2CDCFA4E7F4")), emptyList(), BikeCapabilities(false, false), Inspire::parse)
            "ChronoDriver" -> SimpleSession(name, link, GattSpec("A026EE07-0A7D-4AB3-97FA-F1500F9FEB8B", emptyList(),
                listOf("A026E01D-0A7D-4AB3-97FA-F1500F9FEB8B")), emptyList(), BikeCapabilities(true, false), Chrono::parse)
            "VolavaDriver" -> SimpleSession(name, link, GattSpec("00010203-0405-0607-0809-0A0B0C0D1910", listOf("00010203-0405-0607-0809-0A0B0C0D2B11"),
                listOf("00010203-0405-0607-0809-0A0B0C0D2B10")), Volava.initSequence, BikeCapabilities(true, false), Volava::parse)
            "XCXDriver" -> SimpleSession(name, link, GattSpec("FFF0", listOf("FFF5"), listOf("FFF6")), emptyList(), BikeCapabilities(true, false), Xcx::parse)
            "MePanelDriver" -> MePanelSession(name, link)
            "ApexDriver" -> ApexSession(name, link)
            "HorizonGR7Driver" -> HorizonSession(name, link)
            "TechnogymDriver" -> TechnogymSession(name, link)
            "CycleOpsDriver" -> CycleOpsSession(name, link)
            "BkoolDriver" -> BkoolSession(name, link)
            "KettlerC12Driver" -> KettlerSession(name, link)
            "NPECableDriver" -> NpeSession(name, link)
            "FTMSDriver" -> FtmsSession(name, link)
            "CyclingPowerDriver" -> SensorSession(name, link, BikeCapabilities(true, false))
            "CadenceSensorDriver" -> SensorSession(name, link, BikeCapabilities(false, false))
            else -> error("unknown driver $driverId")
        }

        val NORDIC_UART = GattSpec("6E400001-B5A3-F393-E0A9-E50E24DCCA9E", listOf("6E400002-B5A3-F393-E0A9-E50E24DCCA9E"),
            listOf("6E400003-B5A3-F393-E0A9-E50E24DCCA9E"))
        const val ISSC_SERVICE = "49535343-FE7D-4AE5-8FA9-9FAFD205E455"
        const val ISSC_WRITE = "49535343-8841-43F4-A8D4-ECBE34729BB3"
        const val ISSC_NOTIFY = "49535343-1E4D-4BD9-BA61-23C647249616"
    }
}

/** Fixed packets in, optional fixed poll out, read-only. */
private class SimpleSession(
    name: String, link: SessionLink,
    override val gatt: GattSpec,
    private val init: List<ByteArray>,
    override val capabilities: BikeCapabilities,
    private val parse: (ByteArray) -> BikeReading?,
    private val poll: ByteArray? = null,
    override val pollInterval: Double = 1.0,
) : DriverSession(name, link) {
    override val initSequence get() = init
    override fun poll() = poll
    override fun received(data: ByteArray, from: String) { parse(data)?.let(link::reading) }
}

/** PitPat: the first command must be the poll; afterwards every tick re-sends the level (fresh cadence only then). */
private class PitPatSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FBB0", listOf("FBB1"), listOf("FBB2"))
    override val capabilities = BikeCapabilities(false, true)
    private var polled = false
    override fun tick(targetLevel: Int) {
        if (!polled) { polled = true; link.send(PitPat.poll) } else link.send(PitPat.resistanceCommand(targetLevel))
    }
    override fun received(data: ByteArray, from: String) { PitPat.parse(data)?.let(link::reading) }
}

private class DomyosSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec(ISSC_SERVICE, listOf(ISSC_WRITE), listOf(ISSC_NOTIFY))
    override val capabilities = BikeCapabilities(false, true)
    override val pollInterval = 0.3
    override val initRetries = 10
    override val initSequence get() = Domyos.initCommands(false)
    private var reportedLevel: Int? = null
    private val pending = Buffer()
    override fun isAnswer(data: ByteArray) = data.size != 20
    override fun poll() = if (pending.bytes.isEmpty()) Domyos.poll else null
    override fun tick(targetLevel: Int) = setLevel(targetLevel)
    override fun setLevel(level: Int) {
        val device = BikeLevels.device(level, 1, Domyos.MAX_LEVEL)
        if (device != reportedLevel && pending.bytes.isEmpty()) link.send(Domyos.resistanceCommand(device))
    }
    override fun received(data: ByteArray, from: String) {
        val packet = Domyos.reassemble(pending, data) ?: return
        if (Domyos.isStartPressed(packet)) Domyos.initCommands(true).forEach { link.send(it, initRetries) }
        val r = Domyos.parse(packet) ?: return
        reportedLevel = max(packet.u(14), 1)
        link.reading(r)
    }
}

private class EchelonSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("0BF669F1-45F2-11E7-9598-0800200C9A66", listOf("0BF669F2-45F2-11E7-9598-0800200C9A66"),
        listOf("0BF669F3-45F2-11E7-9598-0800200C9A66", "0BF669F4-45F2-11E7-9598-0800200C9A66"))
    override val capabilities = BikeCapabilities(false, true)
    override val pollInterval = 2.0
    override val initSequence get() = Echelon.initSequence
    private var counter = 0
    private var reportedLevel: Int? = null
    private var sentLevel: Int? = null
    override fun poll(): ByteArray { counter = if (counter == 255) 1 else counter + 1; return Echelon.pollCommand(counter) }
    override fun tick(targetLevel: Int) { if (sentLevel != targetLevel) setLevel(targetLevel) }
    /** The bike's own range from its A3 answer; null = 1...32 as before (iOS `EchelonDriver`). */
    private var range: Pair<Int, Int>? = null
    override fun setLevel(level: Int) {
        sentLevel = level
        val r = range ?: return link.send(Echelon.resistanceCommand(level))
        link.send(Echelon.resistanceCommandDevice(BikeLevels.device(level, r.first, r.second)))
    }
    override fun received(data: ByteArray, from: String) {
        when (val p = Echelon.parse(data)) {
            is Echelon.Packet.Level -> reportedLevel = range?.let { BikeLevels.app(p.level, it.first, it.second) } ?: p.level
            is Echelon.Packet.Range -> if ((p.min to p.max) != (1 to 32) && range == null) {
                range = p.min to p.max; sentLevel = null; link.log("Echelon: Stufenbereich ${p.min}–${p.max}")
            }
            is Echelon.Packet.Metrics -> link.reading(BikeReading(p.cadence, Echelon.watts(reportedLevel ?: sentLevel ?: 1, p.cadence),
                BikeLevels.speed(p.cadence), reportedLevel))
            Echelon.Packet.Locked -> link.log("Echelon locked: unlock once with the Echelon app")
            Echelon.Packet.Unlocked -> link.log("Echelon unlocked")
            null -> {}
        }
    }
}

private class SportstechSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = BikeCapabilities(true, true)
    override val pollInterval = 0.2
    override val initSequence get() = Sportstech.initSequence
    private var target = 1
    override fun poll() = Sportstech.resistanceCommand(BikeLevels.device(target, 0, Sportstech.MAX_LEVEL))
    override fun tick(targetLevel: Int) { target = targetLevel }
    override fun setLevel(level: Int) { target = level }
    override fun received(data: ByteArray, from: String) { Sportstech.parse(data)?.let { link.reading(it.copy(level = target)) } }
}

/** Generic FS- is probed first so a FitShow treadmill never gets "start". */
private class FitShowSession(name: String, link: SessionLink) : DriverSession(name, link) {
    private val variant = FitShow.variant(name) ?: FitShow.Variant.merach
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = FitShow.capabilities(variant)
    override val pollInterval = 0.2
    override val initSequence get() = if (variant == FitShow.Variant.generic) listOf(FitShow.statusProbe) else FitShow.initCommands(variant)
    private var pollStatus = true
    private var sentLevel: Int? = null
    private var confirmedBike = false
    private var loggedNotABike = false
    override fun poll(): ByteArray {
        if (variant == FitShow.Variant.generic && !confirmedBike) return FitShow.statusProbe
        pollStatus = !pollStatus
        return FitShow.polls[if (pollStatus) 0 else 1]
    }
    override fun tick(targetLevel: Int) { if (sentLevel != targetLevel) setLevel(targetLevel) }
    override fun setLevel(level: Int) {
        if (variant == FitShow.Variant.generic) return
        sentLevel = level
        link.send(FitShow.resistanceCommand(BikeLevels.device(level, 1, FitShow.maxLevel(variant))))
    }
    override fun received(data: ByteArray, from: String) {
        if (variant == FitShow.Variant.generic && !confirmedBike) {
            if (FitShow.looksLikeBikeAnswer(data)) {
                confirmedBike = true
                link.log("FitShow: bike recognised")
                FitShow.initCommands(FitShow.Variant.generic).forEach { link.send(it) }
            } else if (!loggedNotABike) {
                loggedNotABike = true
                link.log("FitShow: answer doesn't look like a bike (treadmill?), not starting")
            }
            return
        }
        FitShow.parse(data, variant)?.let(link::reading)
    }
}

private class Schwinn170Session(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec(null, listOf("1717B3C0-9803-11E3-90E1-0002A5D5C51B", "5EC4E520-9804-11E3-B4B9-0002A5D5C51B"), emptyList())
    override val capabilities = BikeCapabilities(false, false)
    override val initSequence get() = Schwinn170.initSequence
    private val state = Schwinn170.State()
    override fun received(data: ByteArray, from: String) { Schwinn170.apply(data, state, link.now())?.let(link::reading) }
    override fun tick(targetLevel: Int) { Schwinn170.idle(state, link.now())?.let(link::reading) }
}

private class LifespanSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = BikeCapabilities(true, false)
    override val pollInterval = 0.5
    override val initSequence get() = Lifespan.initSequence
    private var next = 0
    private var awaitingAnswer = false
    private val state = Lifespan.State()
    override fun poll(): ByteArray {
        val q = Lifespan.query(Lifespan.queries[next])
        next = (next + 1) % Lifespan.queries.size
        awaitingAnswer = true
        return q
    }
    override fun received(data: ByteArray, from: String) {
        val q = lastCommand ?: return
        if (!awaitingAnswer || q.size != 5 || q.u(0) != 0xA1) return
        awaitingAnswer = false
        Lifespan.apply(data, q.u(1), state)?.let(link::reading)
    }
}

private class KeepSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("00FF", listOf("FF02"), listOf("FF01"))
    override var capabilities = BikeCapabilities(true, false)
    private var newProtocol = false
    private val buffer = Buffer()
    private var seq = 0x00A0
    private val session = link.now().times(1000).toLong() and 0xFFFFFFFF
    private var sentLevel: Int? = null
    private var reportedLevel: Int? = null
    private fun nextFrame(payload: ByteArray) = Keep.frame(payload, seq, session).also { seq = (seq + 0x0100) and 0xFFFF }
    override val initSequence get() = Keep.oldInit + Keep.newInitPayloads.map(::nextFrame)
    override fun poll() = if (newProtocol) nextFrame(Keep.metricsQuery) else Keep.oldPoll
    override fun tick(targetLevel: Int) { if (newProtocol && sentLevel != targetLevel) setLevel(targetLevel) }
    override fun setLevel(level: Int) {
        if (!newProtocol) return
        sentLevel = level
        link.send(nextFrame(Keep.resistancePayload(BikeLevels.device(level, 1, Keep.MAX_LEVEL))))
    }
    override fun received(data: ByteArray, from: String) {
        if (!newProtocol && buffer.bytes.isEmpty() && !data.startsWith(bytesOf(0xA5, 0xA5))) {
            Keep.parseOld(data)?.let(link::reading)
            return
        }
        buffer.bytes += data
        val bodies = Keep.extractFrames(buffer)
        if (!newProtocol && bodies.isNotEmpty()) {
            newProtocol = true
            capabilities = capabilities.copy(canSetResistance = true)
            link.log("Keep: new protocol generation")
        }
        for (body in bodies) when (val p = Keep.parseNew(body)) {
            is Keep.NewPacket.Metrics -> link.reading(p.reading.copy(level = p.reading.level ?: reportedLevel))
            is Keep.NewPacket.Level -> reportedLevel = p.level
            null -> {}
        }
    }
}

private class SoleSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec(ISSC_SERVICE, listOf(ISSC_WRITE), listOf(ISSC_NOTIFY))
    override val capabilities = BikeCapabilities(true, true)
    override val pollInterval = 0.3
    private val r92 = name.hasAnyPrefix("R92")
    override val initSequence get() = if (r92) Sole.initR92 else Sole.initLCB
    private var pollTick = 0
    private var ackIndex = 0
    private var reportedLevel: Int? = null
    override fun poll(): ByteArray? {
        val t = pollTick++
        if (t % 3 == 2) return null   // every third tick stays empty
        val x = listOf(0x10, 0x06, if (r92) 0x14 else 0x13)[ackIndex]
        ackIndex = (ackIndex + 1) % 3
        return Sole.ack(x)
    }
    override fun tick(targetLevel: Int) {
        val reported = reportedLevel ?: return
        Sole.step(reported, BikeLevels.device(targetLevel, 1, Sole.MAX_LEVEL))?.let { link.send(it) }
    }
    override fun received(data: ByteArray, from: String) {
        Sole.parseLevel(data)?.let { reportedLevel = it; return }
        Sole.parse(data)?.let { link.reading(it.copy(level = reportedLevel?.let { l -> BikeLevels.app(l, 1, Sole.MAX_LEVEL) })) }
    }
}

/** `original`: an iConsole+ whose FTMS stayed silent gets the official app's flow (iOS `ToorxDriver.originalFlow`). */
private class ToorxSession(name: String, link: SessionLink, treadmill: Boolean = false, private val original: Boolean = false) : DriverSession(name, link) {
    /** `treadmill`: the rider said this iConsole+ is a treadmill (iOS `ToorxDriver.treadmillKey`). */
    private val variant = if (treadmill && Toorx.isIConsolePlus(name)) Toorx.iConsoleTreadmill else Toorx.variant(name) ?: Toorx.variant("TC123")!!
    // + FTMS bike data: an iConsole+ took commands on FFF2 but never answered on FFF1 (cardiostrong BX70i, 11.12.2026).
    override val gatt = GattSpec(null, listOf(ISSC_WRITE, "FFF2"),
        listOf(ISSC_NOTIFY, "FFF1", "49535343-4C8A-39B3-2F49-511CFF073B7E", FtmsUuid.INDOOR_BIKE_DATA))
    override val capabilities = BikeCapabilities(!variant.treadmill, !variant.treadmill, original && !variant.treadmill)
    override val equipment get() = if (variant.treadmill) Equipment.treadmill else Equipment.bike
    override val pollInterval = 0.2
    override val initSequence get() = if (original) listOf(Toorx.helloCommand(bytesOf(0x00, 0x00))) else variant.initSequence
    private var sentLevel: Int? = null
    private var ids: ByteArray? = null
    private var lastPoll = Double.NEGATIVE_INFINITY
    private var helloAt = 0.0
    private var hellos = 0
    override fun poll(): ByteArray? {
        if (!original) return Toorx.pollCommand(variant)
        val i = ids ?: return null
        if (link.now() - lastPoll < 0.5) return null   // the official app asks every 0.5 s
        lastPoll = link.now()
        return (bytesOf(0xF0, 0xA2) + i).withSum8()
    }
    override fun tick(targetLevel: Int) {
        if (original && ids == null) {
            // No answer yet: alternate QZ's 01 01 and the app's raw 00 00, then give up.
            if (helloAt == 0.0) helloAt = link.now()
            if (link.now() - helloAt > 2 && hellos < 6) {
                hellos++; helloAt = link.now()
                link.send(Toorx.helloCommand(if (hellos % 2 == 1) bytesOf(0x01, 0x01) else bytesOf(0x00, 0x00)))
                if (hellos == 6) link.log("iConsole+ Original-Ablauf: keine Antwort auf Hallo")
            }
            return
        }
        if (!variant.treadmill && sentLevel != targetLevel) setLevel(targetLevel)
    }
    /** ERG on the console itself, original flow only. */
    override fun setTargetPower(watts: Int): Boolean {
        val i = ids ?: return false
        if (!original) return false
        link.send(Toorx.originalWattCommand(watts, i)); return true
    }
    override fun setLevel(level: Int) {
        if (original) { val i = ids ?: return; sentLevel = level; return link.send(Toorx.originalLevelCommand(level, i)) }
        sentLevel = level; link.send(Toorx.resistanceCommand(level, variant))
    }
    private var lastFtms: IndoorBikeData? = null
    override fun received(data: ByteArray, from: String) {
        if (original && ids == null) Toorx.helloAnswerIds(data)?.let { answer ->
            ids = Toorx.commandIds
            link.log("iConsole+ Original-Ablauf: Konsole antwortet (${answer.toHex()})")
            Toorx.originalSetup(Toorx.commandIds).forEach { link.send(it, retries = 2) }
            return
        }
        if (from != FtmsUuid.INDOOR_BIKE_DATA) return Toorx.parse(data, variant)?.let(link::reading) ?: Unit
        val d = FtmsParser.indoorBikeData(data)?.heldFrom(lastFtms) ?: return
        lastFtms = d
        link.reading(HorizonGR7.fromFtms(d).copy(level = null))  // the console's FTMS level scale is unknown
    }
}

private class SportsplusSession(name: String, link: SessionLink) : DriverSession(name, link) {
    private val variant = Sportsplus.variant(name) ?: Sportsplus.Variant.cardiofit
    override val gatt = GattSpec("FFF0", listOf(if (variant == Sportsplus.Variant.care) "FFF2" else "FFF1"), listOf("FFF1", "FFF2", "FFF3"))
    override val capabilities = BikeCapabilities(variant != Sportsplus.Variant.care, true)
    override val pollInterval = 0.2
    override val initSequence get() = Sportsplus.initSequence(variant)
    private var target = 1
    private val state = Sportsplus.State()
    override fun poll() = Sportsplus.pollCommand(BikeLevels.device(target, 0, Sportsplus.MAX_LEVEL))
    override fun tick(targetLevel: Int) { target = targetLevel }
    override fun setLevel(level: Int) { target = level }
    override fun received(data: ByteArray, from: String) {
        if (!Sportsplus.apply(data, variant, state)) return
        link.reading(BikeReading(state.cadence, if (variant == Sportsplus.Variant.care) null else (if (state.cadence == 0) 0 else state.watts),
            state.speedKmh, target))
    }
}

private class SkandikaSession(name: String, link: SessionLink) : DriverSession(name, link) {
    private var x2000 = Skandika.isX2000(name)
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = BikeCapabilities(true, true)
    override val pollInterval = 0.3
    override val initSequence get() = Skandika.initSequence(x2000)
    private var target = 1
    private var pollTick = 0
    private val state = Skandika.State()
    override fun poll(): ByteArray? = if (pollTick++ % 3 == 2) null else Skandika.pollCommand(target)
    override fun tick(targetLevel: Int) { target = targetLevel }
    override fun setLevel(level: Int) { target = level }
    override fun received(data: ByteArray, from: String) {
        Skandika.variantIsX2000(data)?.let { x2000 = it }
        if (!Skandika.apply(data, state, x2000)) return
        // The bike takes the level over slowly; like QZ, show the requested one.
        link.reading(BikeReading(state.cadence, if (state.cadence == 0) 0 else state.watts, state.speedKmh, target))
    }
}

private class PafersSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("72D70001-501F-46F7-95F9-23846EE1ABA3", listOf("72D70002-501F-46F7-95F9-23846EE1ABA3"),
        listOf("72D70003-501F-46F7-95F9-23846EE1ABA3"))
    override val capabilities = BikeCapabilities(true, true)
    override val pollInterval = 2.0
    override val initSequence get() = Pafers.initSequence
    private var reportedLevel: Int? = null
    override fun poll() = Pafers.poll
    override fun tick(targetLevel: Int) = setLevel(targetLevel)
    override fun setLevel(level: Int) {
        val device = BikeLevels.device(level, 1, Pafers.MAX_LEVEL)
        if (reportedLevel != null && device != reportedLevel) link.send(Pafers.resistanceCommand(device))
    }
    override fun received(data: ByteArray, from: String) {
        val r = Pafers.parse(data) ?: return
        reportedLevel = data.u(5)
        link.reading(r)
    }
}

private class NautilusSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec(null, listOf("1717B3C0-9803-11E3-90E1-0002A5D5C51B"),
        listOf("A46A4A80-9803-11E3-8F3C-0002A5D5C51B", "6BE8F580-9803-11E3-AB03-0002A5D5C51B"))
    override val capabilities = BikeCapabilities(true, false)
    override val initSequence get() = Nautilus.initSequence
    private val mph = Nautilus.milesPerHour(name)
    private var level: Int? = null
    override fun received(data: ByteArray, from: String) {
        if (data.size == 20) { level = BikeLevels.app(max(data.u(18), 1), 1, Nautilus.MAX_LEVEL); return }
        Nautilus.parse(data, mph)?.let { link.reading(it.copy(level = level)) }
    }
}

private class FlywheelSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = NORDIC_UART
    override val capabilities = BikeCapabilities(true, false)
    override val initSequence get() = Flywheel.initSequence
    private val buffer = Buffer()
    override fun received(data: ByteArray, from: String) {
        buffer.bytes += data
        for (f in Flywheel.extractFrames(buffer)) if (f.id == 0x0C) Flywheel.parseLive(f.data)?.let(link::reading)
    }
}

private class MePanelSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FFF0", listOf("FFF1"), listOf("FFF2"))
    override val capabilities = BikeCapabilities(true, false)
    override val initSequence get() = MePanel.initSequence
    private val state = MePanel.State()
    override fun received(data: ByteArray, from: String) {
        if (MePanel.apply(data, state)) link.reading(BikeReading(state.cadence, if (state.cadence == 0) 0 else state.watts, state.speedKmh))
    }
}

/** The init needs pauses of seconds, so it runs from the 1 s tick. */
private class ApexSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = BikeCapabilities(false, false)
    private var seconds = 0
    override fun tick(targetLevel: Int) { Apex.command(seconds++)?.let { link.send(it) } }
    override fun received(data: ByteArray, from: String) { Apex.parse(data)?.let(link::reading) }
}

private class HorizonSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec(null, listOf(FtmsUuid.CONTROL_POINT, "FFF3"), listOf(FtmsUuid.INDOOR_BIKE_DATA, "FFF4"))
    override val capabilities = BikeCapabilities(false, false)  // level only from its lever (Dietmar, 11.12.2026)
    private var vendorInitSent = false
    private var sentLevel: Int? = null
    private var lastData: IndoorBikeData? = null
    override fun tick(targetLevel: Int) {
        // The vendor init only exists without FTMS; decided once the write channel is known.
        if (!vendorInitSent && writeCharacteristic == "FFF3") { vendorInitSent = true; link.send(HorizonGR7.vendorInit) }
        if (writeCharacteristic != null && sentLevel != targetLevel) setLevel(targetLevel)
    }
    override fun setLevel(level: Int) {
        sentLevel = level
        link.send(HorizonGR7.resistanceCommand(BikeLevels.device(level, 1, HorizonGR7.MAX_LEVEL)))
    }
    override fun received(data: ByteArray, from: String) {
        if (from == FtmsUuid.INDOOR_BIKE_DATA) FtmsParser.indoorBikeData(data)?.let {
            val d = it.heldFrom(lastData)
            lastData = d
            link.reading(HorizonGR7.fromFtms(d))
        }
        else if (from == "FFF4") HorizonGR7.parseVendor(data)?.let(link::reading)
    }
}

// ---------------------------------------------------------------- CPS / CSC / FTMS data, any characteristic

/** Power from CPS counts for 3 s; cadence prefers a dedicated CSC crank sensor. Subclasses add a vendor channel. */
private open class SensorSession(name: String, link: SessionLink, override val capabilities: BikeCapabilities) : DriverSession(name, link) {
    override val gatt = GattSpec(null, emptyList(), emptyList())
    private val powerCadence = CadenceTracker()
    private val cscCadence = CadenceTracker()
    private var cscHasCrank = false
    private var power: Pair<Int, Double>? = null
    private var ftms: IndoorBikeData? = null
    var level: Int? = null
    var vendorCadence: Int? = null
    var vendorPower: Int? = null
    var vendorSpeedKmh: Double? = null
    var vendorDistanceKm: Double? = null

    val cadence: Int get() = ftms?.cadence?.roundedInt() ?: if (cscHasCrank) cscCadence.rpm else vendorCadence ?: powerCadence.rpm

    override fun tick(targetLevel: Int) {
        val now = link.now()
        powerCadence.expire(now)
        cscCadence.expire(now)
    }

    override fun received(data: ByteArray, from: String) {
        val now = link.now()
        when (from) {
            "2A63" -> {
                val m = CyclingParser.power(data) ?: return
                power = m.power to now
                // Crank all zero next to wheel data (BKOOL) → ignore; wheel-only (Technogym) → wheel is the crank at 1/2048 s.
                val crank = m.crank
                if (crank != null && !(m.wheel != null && crank == RevolutionData(0, 0))) powerCadence.update(crank, 1024.0, now)
                else m.wheel?.let { powerCadence.update(it, 2048.0, now) }
            }
            "2A5B" -> {
                val m = CyclingParser.speedCadence(data) ?: return
                (m.crank ?: m.wheel)?.let { cscHasCrank = true; cscCadence.update(it, 1024.0, now) }
            }
            FtmsUuid.INDOOR_BIKE_DATA -> {
                val d = FtmsParser.indoorBikeData(data) ?: return
                ftms = d
                d.power?.let { power = it to now }
            }
            else -> return receivedVendor(data, from)
        }
        emit()
    }

    open fun receivedVendor(data: ByteArray, from: String) {}

    fun emit() {
        val watts = power?.let { (w, at) -> if (link.now() - at < 3) w else null } ?: vendorPower
        val c = cadence
        link.reading(BikeReading(c, if (c == 0) watts?.let { 0 } else watts, ftms?.speedKmh ?: vendorSpeedKmh,
            level ?: ftms?.resistance?.let { BikeLevels.app(it.toInt(), 1, 32) },
            ftms?.distanceMeters?.let { it / 1000.0 } ?: vendorDistanceKm))
    }
}

private class TechnogymSession(name: String, link: SessionLink) : SensorSession(name, link, BikeCapabilities(true, true, true)) {
    override val gatt = GattSpec(null, listOf("58094966-498C-470D-8051-37E617A13895"), emptyList())
    private var sentLevel: Int? = null
    override fun tick(targetLevel: Int) { super.tick(targetLevel); if (sentLevel != targetLevel) setLevel(targetLevel) }
    /** Also takes the bike out of ERG. */
    override fun setLevel(level: Int) { sentLevel = level; link.send(Technogym.resistanceCommand(BikeLevels.device(level, 1, 100))) }
    override fun setTargetPower(watts: Int): Boolean { link.send(Technogym.powerCommand(watts)); return true }
}

/** The brake needs ~3 s between targets. */
private class CycleOpsSession(name: String, link: SessionLink) : SensorSession(name, link, BikeCapabilities(true, true, true)) {
    override val gatt = GattSpec(null, listOf("CA31A533-A858-4DC7-A650-FDEB6DAD4C14"), emptyList())
    private var pendingWatts: Int? = null
    private var lastSent = Double.NEGATIVE_INFINITY
    private var sentLevel: Int? = null
    override fun tick(targetLevel: Int) {
        super.tick(targetLevel)
        if (sentLevel != targetLevel) setLevel(targetLevel)
        val w = pendingWatts ?: return
        if (link.now() - lastSent >= 3) { link.send(CycleOps.ergCommand(w)); pendingWatts = null; lastSent = link.now() }
    }
    override fun setLevel(level: Int) { sentLevel = level; pendingWatts = CycleOps.watts(BikeLevels.device(level, 0, 100)) }
    override fun setTargetPower(watts: Int): Boolean { pendingWatts = watts; return true }
}

private class BkoolSession(name: String, link: SessionLink) : SensorSession(name, link, BikeCapabilities(true, true, true)) {
    override val gatt = GattSpec(null, listOf("F03EE002-4910-473C-BE46-960948C2F59C"), emptyList())
    override val initSequence get() = Bkool.initPages(name.hasAnyPrefix("BKOOLFITNESSBIKE"))
    private var sentLevel: Int? = null
    override fun tick(targetLevel: Int) { super.tick(targetLevel); if (sentLevel != targetLevel) setLevel(targetLevel) }
    override fun setLevel(level: Int) { sentLevel = level; link.send(Bkool.gradePage(BikeLevels.device(level, 0, 100) / 10.0)) }
    override fun setTargetPower(watts: Int): Boolean { link.send(Bkool.powerPage(watts)); return true }
    override fun receivedVendor(data: ByteArray, from: String) {
        if (from != "F03EE006-4910-473C-BE46-960948C2F59C") return
        vendorCadence = Bkool.vendorCadence(data) ?: return
        emit()
    }
}

/** An ergometer: holds watts, has no levels to set. */
private class KettlerSession(name: String, link: SessionLink) : SensorSession(name, link, BikeCapabilities(true, false, true)) {
    private fun char(xx: String) = "638A$xx-7BDE-3E25-FFC5-9DE9B2A0197A"
    override val gatt = GattSpec(null, listOf(char("100E")), emptyList())
    override val initSequence get() = KettlerC12.initSequence
    private var seq = 4
    override fun setTargetPower(watts: Int): Boolean { link.send(KettlerC12.powerCommand(watts, seq)); seq = (seq + 1) and 0xFF; return true }
    override fun receivedVendor(data: ByteArray, from: String) {
        if (data.size < 2) return
        when (from) {
            char("1001") -> level = BikeLevels.app(data.u16le(0), 1, 32)
            char("1005"), char("100A") -> if (data.u16le(0) <= 250) level = BikeLevels.app(data.u16le(0), 1, 32)
            char("1003") -> vendorPower = data.u16le(0)
            char("1004") -> vendorSpeedKmh = data.u16le(0) / 10.0
            char("1008") -> if (data.size >= 4) vendorDistanceKm = data.u32le(0) / 1000.0
            else -> return
        }
        emit()
    }
}

/** NPE CABLE, and "BIKE n" (NPE or Life Fitness IC5/IC8): standard sensors plus ICG live frames on the Nordic UART. */
private class NpeSession(name: String, link: SessionLink) : SensorSession(name, link, BikeCapabilities(true, false)) {
    private val icg = NpeCable.isIcgName(name)
    // "BIKE n" may be an IC5, which only streams after its wake-up on the UART write characteristic.
    override val gatt = if (icg) GattSpec(null, listOf(NORDIC_UART.write.first()), emptyList()) else super.gatt
    override val initSequence get() = if (icg) NpeCable.ic5Init else emptyList()
    private val buffer = Buffer()
    override fun receivedVendor(data: ByteArray, from: String) {
        if (from != "6E400003-B5A3-F393-E0A9-E50E24DCCA9E") return
        NpeCable.level(data)?.let { level = it }
        buffer.bytes += data
        for (f in Flywheel.extractFrames(buffer)) if (f.id == 0x0C) Flywheel.parseLive(f.data)?.let {
            vendorCadence = it.cadence; vendorPower = it.watts; vendorSpeedKmh = it.speedKmh; level = it.level
        }
        emit()
    }
}

// ---------------------------------------------------------------- FTMS

/** Standard FTMS bike. Capabilities come from the bike's Feature characteristic; quirks by name. */
private class FtmsSession(name: String, link: SessionLink) : DriverSession(name, link) {
    private val quirks = FtmsQuirks.forName(name)
    private val readOnly get() = quirks.readOnly || riderReadOnly
    override val canBeReadOnly get() = true
    override val gatt = GattSpec(FtmsUuid.SERVICE, listOf(FtmsUuid.CONTROL_POINT),
        listOf(FtmsUuid.INDOOR_BIKE_DATA, FtmsUuid.TREADMILL_DATA, FtmsUuid.ROWER_DATA, FtmsUuid.CROSS_TRAINER_DATA, FtmsUuid.CONTROL_POINT),
        read = listOf(FtmsUuid.FEATURE, FtmsUuid.RESISTANCE_RANGE, FtmsUuid.SPEED_RANGE, FtmsUuid.INCLINE_RANGE))
    private var features = FtmsFeatures()
    private var range = quirks.deviceRange ?: ResistanceRange(1.0, 32.0, 1.0)
    private var speedRange = ResistanceRange(1.0, 16.0, 0.1)
    private var inclineRange = ResistanceRange(0.0, 15.0, 0.5)
    private var hasControl = false
    private var lastSentLevel: Int? = null
    private val levelProbe = FtmsLevelProbe.forName(name)
    private var reportedDevice: Double? = null
    private var sawLevel = false
    private var lastResistanceWrite = Double.NEGATIVE_INFINITY
    private var controlBackoffUntil = Double.NEGATIVE_INFINITY
    // Some consoles never answer "request control" but take commands (iOS FTMSDriver, Michael TC174, 17.12.2026).
    private var unansweredControl = 0
    private var controlAnswered = false
    /** Grade mapping for bikes that only do simulation (same meaning as the bridge); treadmills: level → incline. */
    var settings = RideSettings()
    private var kind: Equipment? = null
    override val equipment get() = kind ?: Equipment.bike

    override val capabilities: BikeCapabilities get() {
        val writable = !readOnly
        return BikeCapabilities(features.powerMeasurement,
            writable && (features.resistanceTarget || features.simulation || quirks.forceResistanceLevel) && equipment != Equipment.treadmill,
            writable && (features.powerTarget || quirks.forcePowerTarget),
            canSetSpeed = writable && features.speedTarget, canSetIncline = writable && features.inclineTarget,
            speedRange = speedRange.min..speedRange.max, inclineRange = inclineRange.min..inclineRange.max)
    }

    private fun write(bytes: ByteArray) {
        if (writeCharacteristic != null) link.send(bytes, characteristic = FtmsUuid.CONTROL_POINT, withResponse = true)
    }

    private fun requestControl() {
        if (!controlAnswered) unansweredControl++
        write(FtmsCommand.requestControl)
        controlBackoffUntil = link.now() + 3   // time to answer before the next tick asks again
    }

    override fun start() { if (!readOnly) requestControl() }

    override fun tick(targetLevel: Int) {
        if (readOnly) return
        if (!hasControl && writeCharacteristic != null && link.now() >= controlBackoffUntil) {
            if (unansweredControl >= 2 && !controlAnswered) { link.log("FTMS: keine Antwort auf Steuerung, sende trotzdem"); gotControl() }
            else requestControl()
        }
        // A bike that only sends data once started: start it after 5 s of silence, unless it takes speed targets (treadmill).
        if (pendingStart && kind == null && link.now() - controlAt > 5 && !features.speedTarget) {
            pendingStart = false; write(FtmsCommand.startOrResume)
        }
        if (lastSentLevel != targetLevel || quirks.resendEveryTick) setLevel(targetLevel)
    }

    override fun setLevel(level: Int) {
        if (!hasControl || readOnly) return
        if (link.now() - lastResistanceWrite < quirks.minResistanceInterval) return
        if (equipment == Equipment.treadmill) {
            // A treadmill has no resistance: a program's level becomes a hill (same grade mapping as the bridge).
            if (!features.inclineTarget) return
            setIncline((level - settings.flatResistance) / settings.gradeSlope)
        } else if (features.resistanceTarget || quirks.forceResistanceLevel) {
            val device = range.deviceValue(level, MAX_RESISTANCE)
            if (levelProbe != null) {
                levelProbe.sent(device, reportedDevice, link.now())
                write(levelProbe.command(device))
            } else write(if (quirks.twoByteResistance) FtmsCommand.setResistance16(device)
                else FtmsCommand.setResistance(device * (if (quirks.sendLevelTimes10) 10.0 else quirks.levelScale)))
            lastResistanceWrite = link.now()
        } else if (features.simulation) {
            write(FtmsCommand.simulation((level - settings.flatResistance) / settings.gradeSlope))
        } else {
            return
        }
        lastSentLevel = level
    }

    override fun setTargetPower(watts: Int): Boolean {
        if (!hasControl || readOnly || !(features.powerTarget || quirks.forcePowerTarget)) return false
        levelProbe?.pause()
        write(FtmsCommand.setTargetPower(watts))
        return true
    }

    override fun setSpeed(kmh: Double): Boolean {
        if (!hasControl || readOnly || !features.speedTarget) return false
        write(FtmsCommand.setTargetSpeed(kmh.coerceIn(speedRange.min, speedRange.max)))
        return true
    }

    override fun setIncline(percent: Double): Boolean {
        if (!hasControl || readOnly || !features.inclineTarget) return false
        val step = inclineRange.step.takeIf { it > 0 } ?: 0.5
        write(FtmsCommand.setTargetIncline((swiftRound(percent / step) * step).coerceIn(inclineRange.min, inclineRange.max)))
        lastResistanceWrite = link.now()
        return true
    }

    override fun startStop(start: Boolean) { if (hasControl) write(if (start) FtmsCommand.startOrResume else FtmsCommand.stop) }

    override fun received(data: ByteArray, from: String) {
        when (from) {
            FtmsUuid.INDOOR_BIKE_DATA -> {
                if (kind != null && kind != Equipment.bike) return   // a few cross trainers also send bike data
                val d = (FtmsParser.indoorBikeData(data) ?: return).heldFrom(lastBikeData)
                lastBikeData = d
                learned(Equipment.bike)
                val device = d.resistance?.let { it / quirks.levelScale }?.let { if (it > range.max * 1.5) it / 10 else it }
                if (levelProbe != null && device != null) {
                    reportedDevice = device
                    when (levelProbe.reported(device, (d.cadence ?: 0.0) > 0, link.now())) {
                        FtmsLevelProbe.Outcome.SWITCHED -> {
                            link.log("FTMS Widerstand: Rad folgt nicht, versuche ${levelProbe.format}")
                            lastSentLevel = null
                        }
                        FtmsLevelProbe.Outcome.FOLLOWED -> link.log("FTMS Widerstand: Rad folgt (${levelProbe.format})")
                        FtmsLevelProbe.Outcome.ADJUST -> if (hasControl && !readOnly) write(levelProbe.command(device))
                        FtmsLevelProbe.Outcome.NONE -> {}
                    }
                }
                // MRK-S15 (Ivan, 22.12.2026): level field always 0. Below the bike's own minimum that says nothing (iOS reportsNoLevel).
                if ((d.resistance ?: 0.0) != 0.0) sawLevel = true
                val noLevel = d.resistance == 0.0 && !sawLevel && range.min > 0 && ((d.power ?: 0) > 0 || (lastSentLevel ?: 1) > 1)
                link.reading(BikeReading(
                    (d.cadence ?: 0.0).roundedInt(),
                    // Some budget bikes send the power field but always 0: estimate those instead.
                    if (features.powerMeasurement || (d.power ?: 0) > 0) d.power else null,
                    d.speedKmh,
                    d.resistance?.takeUnless { noLevel || quirks.ignoresReportedLevel || levelProbe?.waiting == true }?.let { range.appLevel(it / quirks.levelScale, MAX_RESISTANCE) },
                    d.distanceMeters?.let { it / 1000.0 }))
            }
            FtmsUuid.TREADMILL_DATA -> {
                val d = FtmsParser.treadmillData(data) ?: return
                learned(Equipment.treadmill)
                val speed = d.speedKmh ?: 0.0
                link.reading(BikeReading(TreadmillModel.cadence(speed), d.power?.takeIf { it > 0 }, speed, null,
                    d.distanceMeters?.let { it / 1000.0 }, Equipment.treadmill, d.inclinePercent))
            }
            FtmsUuid.ROWER_DATA -> {
                val d = FtmsParser.rowerData(data) ?: return
                learned(Equipment.rower)
                // Rowers send stroke rate and count in one packet, split and power in the next ("More Data"): merge them.
                link.reading(BikeReading((d.cadence ?: lastRate).roundedInt().also { if (d.cadence != null) lastRate = d.cadence },
                    d.power?.takeIf { it > 0 } ?: d.splitSeconds?.let { RowerModel.watts(it.toDouble()) },
                    d.speedKmh, d.resistance?.let { range.appLevel(it / quirks.levelScale, MAX_RESISTANCE) },
                    d.distanceMeters?.let { it / 1000.0 }, Equipment.rower, null, d.strokes))
            }
            FtmsUuid.CROSS_TRAINER_DATA -> {
                val d = FtmsParser.crossTrainerData(data) ?: return
                learned(Equipment.elliptical)
                link.reading(BikeReading((d.cadence ?: 0.0).roundedInt(), d.power?.takeIf { it > 0 }, d.speedKmh,
                    d.resistance?.let { range.appLevel(it / 10.0 / quirks.levelScale, MAX_RESISTANCE) },
                    d.distanceMeters?.let { it / 1000.0 }, Equipment.elliptical, d.inclinePercent))
            }
            FtmsUuid.FEATURE -> {
                features = FtmsParser.features(data) ?: features
                // "Report a problem" shows what the bike says it can (iOS FTMSDriver, Michael TC174).
                fun yn(b: Boolean) = if (b) "ja" else "nein"
                link.log("FTMS kann: Widerstand ${yn(features.resistanceTarget)}, Watt-Ziel ${yn(features.powerTarget)}, Steigung ${yn(features.simulation)}, misst Watt ${yn(features.powerMeasurement)}")
            }
            FtmsUuid.RESISTANCE_RANGE -> if (quirks.deviceRange == null) range = FtmsParser.resistanceRange(data) ?: range
            FtmsUuid.SPEED_RANGE -> speedRange = FtmsParser.range(data, false, 0.01) ?: speedRange
            FtmsUuid.INCLINE_RANGE -> inclineRange = FtmsParser.range(data, true, 0.1) ?: inclineRange
            FtmsUuid.CONTROL_POINT -> FtmsParser.controlPointResponse(data)?.let(::handle)
        }
    }
    private var lastRate = 0.0
    private var lastBikeData: IndoorBikeData? = null
    private var pendingStart = false
    private var controlAt = 0.0

    /** First data packet after control: now we know the kind and may send the deferred start (never to a treadmill). */
    private fun learned(k: Equipment) {
        val first = kind == null
        kind = k
        if (first && pendingStart) { pendingStart = false; if (k != Equipment.treadmill) write(FtmsCommand.startOrResume) }
    }

    private var loggedDenied = false

    private fun handle(r: ControlPointResponse) {
        controlAnswered = true
        when {
            r.opcode == 0x00 && r.result == ControlPointResponse.SUCCESS -> {
                if (hasControl) return   // duplicate answer
                link.log("FTMS: Steuerung erlaubt")
                gotControl()
            }
            r.result == ControlPointResponse.CONTROL_NOT_PERMITTED -> {
                if (!loggedDenied) { loggedDenied = true; link.log("FTMS: Steuerung abgelehnt (op ${r.opcode.toString(16).padStart(2, '0')})") }
                hasControl = false
                controlBackoffUntil = link.now() + quirks.controlRetryDelay
            }
            r.result == ControlPointResponse.SUCCESS -> {}
            else -> link.log("FTMS op ${r.opcode} → ${r.result}")
        }
    }

    private fun gotControl() {
        hasControl = true
        controlAt = link.now()
        if (quirks.stopBeforeStart) write(FtmsCommand.stop)
        // A treadmill's belt starts only when the rider asks for it (safety): no automatic start, and none
        // before the first data packet says what the machine is.
        if (kind == null) pendingStart = true else if (kind != Equipment.treadmill) write(FtmsCommand.startOrResume)
        // Renpho only wakes up after a simulation command (2.43 %).
        if (quirks.wakeWithSimulation) write(FtmsCommand.simulation(2.43))
        lastSentLevel = null
    }
}
