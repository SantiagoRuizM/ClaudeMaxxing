package com.claudemaxxing.claudemaxxing

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

// What breaks only on the home screen, where Android says no more than "Can't load widget".
class WidgetsTest {
    private val res = File("src/main/res")

    private fun elements(file: File): List<Element> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("*")
        return (0 until nodes.length).map { nodes.item(it) as Element }
    }

    private fun names(path: String) =
        elements(File(res, path)).filter { it.hasAttribute("name") }.associate { it.getAttribute("name") to it.textContent }

    @Test
    fun layoutsUseOnlyViewsAWidgetMayHave() {
        val allowed = setOf("LinearLayout", "FrameLayout", "TextView", "ImageView", "ProgressBar", "ListView", "ViewFlipper", "include")
        val layouts = File(res, "layout").listFiles { file -> file.name.startsWith("widget_") }!!
        assertTrue(layouts.size > 5)
        for (layout in layouts) for (view in elements(layout)) assertTrue("${layout.name}: ${view.tagName}", view.tagName in allowed)
    }

    @Test
    fun onAndroid12EveryColorIsThePhonesOwn() {
        val own = names("values-v31/widget_colors.xml")
        assertEquals(names("values/widget_colors.xml").keys, own.keys)
        for ((name, value) in own) assertTrue("$name: $value", value.startsWith("@android:color/system_"))
    }

    @Test
    fun theRingsTakeTheRoomOfTheWidget() {
        // Two cells wide: the week's goes under the session's. Three or four, beside it.
        assertEquals(153f, ringOver(197f, 267f, 1f))
        assertEquals(105f, ringBeside(197f, 267f, 1f), 1f)
        assertEquals(169f, ringBeside(303f, 267f, 1f), 1f)
        assertEquals(213f, ringBeside(410f, 267f, 1f))
        // At its smallest, on its side and with large text it still fits.
        for ((width, height, scale) in listOf(Triple(176f, 130f, 1f), Triple(327f, 143f, 1f), Triple(197f, 215f, 1.3f))) {
            val ring = ringBeside(width, height, scale)
            assertTrue(maxOf(96f, ring + 8) + 8 + maxOf(72f, ring * 0.65f + 8) <= width && ring + 54 * scale <= height)
        }
    }

    @Test
    fun everyTextIsInBothLanguages() = assertEquals(names("values/strings.xml").keys, names("values-es/strings.xml").keys)
}
