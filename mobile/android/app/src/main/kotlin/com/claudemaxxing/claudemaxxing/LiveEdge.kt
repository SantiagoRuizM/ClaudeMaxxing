package com.claudemaxxing.claudemaxxing

/**
 * Where PcSpeaker comes back in after a gap. What the network held back then arrives all at once; played, it would be
 * late and in pieces, as if sped up. So the sound waits here until it arrives as fast as it plays (that is the PC's
 * now), and [add] gives the last of it to start with. Times in ms, sizes in bytes.
 */
class LiveEdge(private val bytesPerMs: Int) {
    private val chunks = ArrayDeque<Pair<Long, ByteArray>>()
    private var since = 0L
    private var last: Long? = null

    /** Takes [data], arrived at [now]: the sound to start playing with, or null while it still catches up. */
    fun add(data: ByteArray, now: Long): ByteArray? {
        if (now - (last ?: Long.MIN_VALUE / 2) > GAP) since = now
        last = now
        chunks.addLast(now to data)
        while (now - chunks.first().first > WINDOW) chunks.removeFirst()
        val waiting = chunks.sumOf { it.second.size } / bytesPerMs
        val live = now - since >= WINDOW && waiting <= MOST
        if (waiting < LEAST || !(live || now - since >= GIVE_UP)) return null
        val all = chunks.fold(ByteArray(0)) { sound, chunk -> sound + chunk.second }
        clear()
        return all.copyOfRange(maxOf(0, all.size - MOST * bytesPerMs), all.size)
    }

    fun clear() {
        chunks.clear()
        last = null
    }

    companion object {
        const val LEAST = 300 // of sound, to start with
        private const val WINDOW = 400 // of arrivals looked at
        private const val MOST = 700 // of sound in a window: Wi-Fi with the screen off hands it over in 0.3 s batches
        private const val GAP = 1000 // without arrivals: another gap, so what comes next may be old again
        private const val GIVE_UP = 3000 // a network this uneven never looks live: play anyway
    }
}
