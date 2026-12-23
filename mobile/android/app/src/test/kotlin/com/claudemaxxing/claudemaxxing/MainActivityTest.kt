package com.claudemaxxing.claudemaxxing

import org.junit.Assert.assertEquals
import org.junit.Test
import java.net.InetAddress

class MainActivityTest {
    @Test
    fun tailscaleIsKnownByItsAddresses() {
        val known = listOf("100.64.0.1", "100.101.102.103", "100.127.255.254", "100.63.0.1", "100.128.0.1", "10.64.0.1", "192.168.1.20", "fd7a:115c:a1e0::1")
        assertEquals(listOf(true, true, true, false, false, false, false, false), known.map { isTailscale(InetAddress.getByName(it).address) })
    }
}
