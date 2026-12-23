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
        val allowed = setOf("LinearLayout", "FrameLayout", "TextView", "ImageView", "ProgressBar", "ListView", "include")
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
    fun theSessionsRingTakesTheRoomOfATallWidget() {
        assertEquals(153f, tallRing(197f, 267f, 1f))
        assertEquals(160f, tallRing(176f, 400f, 1f))
        assertEquals(0f, tallRing(327f, 143f, 1f)) // on its side: the two rings side by side
        assertEquals(0f, tallRing(197f, 215f, 1.3f)) // large text leaves it no room
    }

    @Test
    fun everyTextIsInBothLanguages() = assertEquals(names("values/strings.xml").keys, names("values-es/strings.xml").keys)
}
