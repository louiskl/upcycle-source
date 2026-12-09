package com.louisklinke.upcycle.core

import platform.Foundation.NSString
import platform.Foundation.stringWithFormat

actual fun formatFixed(x: Double, digits: Int): String = NSString.stringWithFormat("%.${digits}f", x)
