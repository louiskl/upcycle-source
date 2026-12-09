// SPDX-License-Identifier: GPL-3.0-only
import com.louisklinke.upcycle.core.*
import kotlin.test.*

/** Same cases as the Swift WatchRideRules tests. */
class WatchTest {
    @Test fun endAndAbandon() {
        assertFalse(WatchRules.acceptsEnd(100.0, null))
        assertTrue(WatchRules.acceptsEnd(101.0, 100.0))
        assertFalse(WatchRules.acceptsEnd(99.0, 100.0))
        assertFalse(WatchRules.isAbandoned(50.0, 100.0, 2000.0))          // phone never talked during this ride
        assertTrue(WatchRules.isAbandoned(200.0, 100.0, 200.0 + 601))
        assertFalse(WatchRules.isAbandoned(200.0, 100.0, 200.0 + 599))
    }
    @Test fun warmupAndHeartbeat() {
        assertTrue(WatchRules.endsWarmup(0.0, true, 0.0, 15 * 60.0 + 1))
        assertTrue(WatchRules.endsWarmup(0.0, false, 0.0, 1.0))
        assertFalse(WatchRules.endsWarmup(0.0, true, 20.0, 40.0))
        assertTrue(WatchRules.endsWarmup(0.0, true, 0.0, 31.0))
        val idle = WatchRules.heartbeat("idle", 5.0, true, false)
        assertEquals("idle", idle.desired); assertEquals(5.0, idle.at)
        assertNull(WatchRules.heartbeat("running", 5.0, true, false).desired)
        assertTrue(WatchRules.isRideContact(WatchRules.heartbeat("running", 5.0, true, false)))
        assertFalse(WatchRules.isRideContact(idle))
        val s = WatchPaths.json.encodeToString(WatchLive.serializer(), WatchLive(1, false, 150, 80, 30.0, 1.0, 10, false, listOf(1, 2)))
        assertEquals(150, WatchPaths.json.decodeFromString(WatchLive.serializer(), s).watts)
    }
}
