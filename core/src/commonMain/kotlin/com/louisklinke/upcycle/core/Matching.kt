// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

/**
 * Which driver handles an advertised device, in the iOS matching order (`BikeDrivers.all`): specific
 * protocols first (some proprietary bikes also advertise FTMS but speak it badly), then generic FTMS,
 * then bare power meters and cadence sensors. `id` is the Swift class name.
 * Display names are the German source strings of the app's String Catalog.
 */
class DriverInfo(val id: String, val displayName: String, val isBeta: Boolean,
                 /** Known kind before connecting; null = FTMS, learned from the first data packet. */
                 val equipment: Equipment? = Equipment.bike,
                 val matches: (name: String, services: List<String>) -> Boolean) {
    constructor(id: String, displayName: String, isBeta: Boolean, matches: (name: String, services: List<String>) -> Boolean) :
        this(id, displayName, isBeta, Equipment.bike, matches)
}

/** Normalised 16-bit or 128-bit UUID string (the Bluetooth base UUID collapses to 16 bit, like CBUUID). */
fun uuid(s: String): String {
    val u = s.uppercase()
    val base = "-0000-1000-8000-00805F9B34FB"
    return if (u.length == 36 && u.startsWith("0000") && u.endsWith(base)) u.substring(4, 8) else u
}

private fun List<String>.has(u: String) = any { uuid(it) == u }

object BikeDrivers {
    private val notEchelon = listOf("ECH-ROW", "ROWSPORT", "ROW-7S-", "ROW-S", "ECH-STRIDE", "ECH-UK-", "ECH-FR-", "STRIDE",
        "ECH-SD-SPT", "ECH-EC-SPT", "ECHO")
    private const val FTMS = FtmsUuid.SERVICE

    val all: List<DriverInfo> = listOf(
        // Treadmills first: a PitPat treadmill also advertises FBA0 like the PitPat bike.
        DriverInfo("PitPatTreadmillDriver", "PitPat / DeerRun Laufband", true, Equipment.treadmill) { n, _ -> n.uppercase().startsWith("PITPAT-T") },
        DriverInfo("KingsmithDriver", "Kingsmith WalkingPad", true, Equipment.treadmill) { n, s -> Kingsmith.matches(n) && (!s.has(FTMS) || s.has("FE00")) },
        // Advertises FTMS too, but its FTMS data stays all zero.
        DriverInfo("EslinkerDriver", "SuperFit (ESANGLINKER)", true, Equipment.treadmill) { n, _ -> Eslinker.matches(n) },
        DriverInfo("EchelonRowerDriver", "Echelon Rudergerät", true, Equipment.rower) { n, _ -> EchelonRower.matches(n) },
        DriverInfo("PitPatDriver", "PitPat / DeerRun", false) { n, s -> n.uppercase().contains("PITPAT") || s.has("FBA0") || s.has("FBB0") },
        DriverInfo("DomyosDriver", "Domyos (älteres Modell)", true) { n, s ->
            // "Domyos-Bik": shortened advertising name of the same bike (Michael G, 21.12.).
            n.uppercase().let { it.startsWith("DOMYOS-BIKE") || it == "DOMYOS-BIK" } && !s.has(FTMS) },
        DriverInfo("EchelonDriver", "Echelon", true) { n, _ -> n.uppercase().let { u -> u.startsWith("ECH") && notEchelon.none { u.startsWith(it) } } },
        DriverInfo("SportstechDriver", "Sportstech", true) { n, _ -> n.uppercase().let { it.startsWith("EW-BK") || (it.length == 7 && it.startsWith("AF")) } },
        DriverInfo("YesoulDriver", "Yesoul (älteres Modell)", true) { n, s ->
            val u = n.uppercase()
            !(u == "YESOUL" && s.has(FTMS)) && (u.startsWith("YESOUL") || u.startsWith("YS_G1M_"))
        },
        DriverInfo("FitShowDriver", "FitShow (Merach, VirtuFit, Toorx)", true) { n, s ->
            !(s.has(FTMS) && !s.has("FFF0")) && FitShow.variant(n) != null
        },
        DriverInfo("Schwinn170Driver", "Schwinn 170/270", false) { n, _ -> n.uppercase().startsWith("SCHWINN 170/270") },
        DriverInfo("LifespanDriver", "Lifespan", true) { n, _ -> n.uppercase().startsWith("LIFESPAN") },
        DriverInfo("KeepDriver", "Keep", true) { n, _ -> n.hasAnyPrefix("KEEP_BIKE_", "KEEP_CC_") },
        DriverInfo("SoleDriver", "Sole", true) { n, _ -> n.hasAnyPrefix("LCB", "LCR", "R92") },
        DriverInfo("ToorxDriver", "Toorx / iConsole", true) { n, s -> !s.has(FTMS) && Toorx.variant(n) != null },
        DriverInfo("SportsplusDriver", "Sportsplus / Carefitness", true) { n, s -> !s.has(FTMS) && Sportsplus.variant(n) != null },
        DriverInfo("SkandikaDriver", "Skandika", true) { n, s ->
            val u = n.uppercase()
            !s.has(FTMS) && (u.startsWith("BFCP") || (u.startsWith("HT") && (u.length == 11 || u.length == 12)))
        },
        DriverInfo("UltrasportDriver", "Ultrasport X-Bike", true) { n, _ -> n.hasAnyPrefix("X-BIKE") },
        DriverInfo("PafersDriver", "Pafers", true) { n, _ -> n.hasAnyPrefix("PAFERS_") },
        DriverInfo("NautilusDriver", "Nautilus", true) { n, _ -> n.hasAnyPrefix("NAUTILUS B") },
        DriverInfo("FlywheelDriver", "Flywheel / ICG", true) { n, _ -> n.hasAnyPrefix("FLYWHEEL") },
        DriverInfo("MCFDriver", "MCF", true) { n, _ -> n.hasAnyPrefix("MCF-") },
        DriverInfo("InspireDriver", "Inspire", true) { n, s ->
            val u = n.uppercase()
            u.length == 8 && u.startsWith("IC") && !u.startsWith("IC BIKE") && !s.has(FTMS)
        },
        DriverInfo("ChronoDriver", "Chrono", true) { n, _ -> n.hasAnyPrefix("CHRONO ") },
        DriverInfo("VolavaDriver", "Volava", true) { n, _ -> n.uppercase().let { it.length == 12 && it.startsWith("XQ") } },
        DriverInfo("XCXDriver", "XCX", true) { n, _ -> n.hasAnyPrefix("XCX-") },
        DriverInfo("MePanelDriver", "MePanel", true) { n, _ -> n.hasAnyPrefix("MEPANEL") },
        DriverInfo("ApexDriver", "Apex", true) { n, _ -> n.hasAnyPrefix("WLT8266BM") },
        DriverInfo("HorizonGR7Driver", "Horizon GR7", true) { n, _ -> n.hasAnyPrefix("JFIC") },
        DriverInfo("TechnogymDriver", "Technogym", true) { n, _ -> n.hasAnyPrefix("MYCYCLING") },
        DriverInfo("CycleOpsDriver", "CycleOps / Saris", true) { n, s ->
            val u = n.uppercase()
            u.startsWith("INDOORCYCLE") || (u.startsWith("MAGNUS ") && !s.has(FTMS))
        },
        DriverInfo("BkoolDriver", "BKOOL", true) { n, _ -> n.hasAnyPrefix("BKOOLSMARTPRO", "BKOOLFBIKE", "BKOOLFITNESSBIKE") },
        DriverInfo("KettlerC12Driver", "Kettler Ergo C12", true) { n, _ -> n.hasAnyPrefix("ERGO C12", "KETTLER C12") },
        DriverInfo("NPECableDriver", "NPE CABLE", true) { n, _ ->
            val u = n.uppercase()
            u.startsWith(">CABLE") || (u.length == 7 && u.startsWith("MD")) || (u.length == 6 && u.startsWith("BIKE"))
        },
        DriverInfo("FTMSDriver", "FTMS (Standard)", false, null) { _, s -> s.has(FTMS) },
        DriverInfo("CyclingPowerDriver", "Leistungsmesser (CPS)", true) { _, s -> s.has("1818") },
        DriverInfo("CadenceSensorDriver", "Trittfrequenz-Sensor (CSC)", true) { _, s -> s.has("1816") },
    )

    fun driver(name: String, services: List<String>): DriverInfo? = all.firstOrNull { it.matches(name, services) }

    private val fitnessServices = listOf("1826", "1818", "1816", "FFF0")
    /** Name starts of bike makers (docs/protocols/README.md), for the diagnostics "unknown device" list. */
    private val fitnessNamePrefixes = listOf(
        "DOMYOS", "ECH", "EW-", "YS_", "YESOUL", "KEEP_", "SCHWINN", "MRK-", "MERACH", "FS-", "TF-", "LIFESPAN",
        "RQ", "R-Q", "IC BIKE", "LCB", "LCR", "R92", "CARDIOFIT", "BFCP", "X-BIKE", "WLT", "MEPANEL", "PAFERS_",
        "TOORX", "I-CONSOLE", "ICONSOLE", "FITHIWAY", "VIRTUFIT", "IBIKING", "I_EB", "I_SB", "NAUTILUS", "FLYWHEEL",
        "MCF-", "CHRONO", "MYCYCLING", "JFIC", "ERGO C12", "KETTLER", "SMART CONTROL", "INDOORCYCLE", "XCX-",
        "BKOOL", "KICKR", "TACX", "WATTBIKE", "STAGES", "ZWIFT", ">CABLE", "BH-", "BH DUALKIT", "SPORTSTECH",
        // Treadmills, walking pads, rowers, cross trainers
        "PITPAT-T", "KS-", "WALKINGPAD", "KINGSMITH", "URBOGYM", "SPERAX", "UREVO", "MOBVOI", "DOMYOS-TC", "DOMYOS-ROW",
        "ECH-ROW", "ROW", "SMARTROW", "PM5", "FS-T", "MERACH", "TREADMILL", "ELLIPTICAL", "CROSS",
    )

    /** Looks like fitness equipment: FTMS, CPS, CSC or FFF0, or a known bike-maker name. */
    fun looksLikeFitnessEquipment(name: String, services: List<String>): Boolean {
        val n = name.uppercase()
        return fitnessServices.any { services.has(it) } || fitnessNamePrefixes.any { n.startsWith(it) } || n.contains("BIKE") || n.contains("CYCL") || n.contains("TREAD") || n.contains("ROW") || n.contains("WALK")
    }
}
