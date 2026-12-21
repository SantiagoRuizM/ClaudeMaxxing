package com.claudemaxxing.claudemaxxing

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

// Run: cd mobile/android; ./gradlew :app:testDebugUnitTest
// One byte is one ms of sound, and its value the tenth of a second it belongs to.
class LiveEdgeTest {
    private val edge = LiveEdge(1)

    private fun sound(from: Int, ms: Int) = ByteArray(ms) { ((from + it) / 100).toByte() }

    /** Sound arriving as it plays, in [every] ms batches, from [from] on: when it starts and what with. */
    private fun live(from: Int, every: Int = 20, until: Int = from + 5000): Pair<Int, ByteArray>? {
        for (now in from + every..until step every) edge.add(sound(now - every, every), now.toLong())?.let { return now to it }
        return null
    }

    @Test
    fun startsSoonWithNothingLate() {
        val (now, first) = live(0)!!
        assertTrue("started at $now", now in 300..500)
        assertTrue(first.size >= LiveEdge.LEAST)
    }

    @Test
    fun soundHeldBackByAGapIsSkipped() {
        // Four seconds arrive within 60 ms, then the sound goes on live.
        for (i in 0 until 40) assertNull(edge.add(sound(i * 100, 100), 4000L + i * 3 / 2))
        val (now, first) = live(4060)!!
        assertTrue("back at $now", now <= 4600)
        assertTrue("starts ${now - first.first() * 100} ms late", now - first.first() * 100 <= 800)
    }

    @Test
    fun aSecondGapWhileWaitingStartsOver() {
        assertNull(edge.add(sound(0, 20), 0))
        for (i in 0 until 30) assertNull(edge.add(sound(i * 100, 100), 3000L + i))
        assertTrue(live(3030)!!.second.first() >= 25)
    }

    @Test
    fun soundInBatchesStillStarts() {
        assertTrue(live(0, every = 300)!!.first <= 900)
        edge.clear()
        assertTrue(live(0, every = 500)!!.first <= 4000)
    }

    @Test
    fun keepAliveFramesOfASilentPcStartNothing() {
        for (s in 0 until 60) assertNull(edge.add(ByteArray(1), s * 1000L))
        val (now, _) = live(60_000)!!
        assertEquals(60_300.0, now.toDouble(), 200.0)
    }
}
