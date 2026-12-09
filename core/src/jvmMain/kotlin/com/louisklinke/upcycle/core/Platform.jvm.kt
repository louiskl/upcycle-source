package com.louisklinke.upcycle.core

import java.math.BigDecimal
import java.math.RoundingMode

actual fun formatFixed(x: Double, digits: Int): String = BigDecimal(x).setScale(digits, RoundingMode.HALF_EVEN).toPlainString()
