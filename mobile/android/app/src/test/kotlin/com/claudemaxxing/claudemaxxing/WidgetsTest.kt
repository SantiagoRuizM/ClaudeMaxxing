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
        assertTrue(layouts.size > 7)
        for (layout in layouts) for (view in elements(layout)) assertTrue("${layout.name}: ${view.tagName}", view.tagName in allowed)
    }

    @Test
    fun onAndroid12EveryColorIsThePhonesOwn() {
        val colors = names("values/widget_colors.xml").keys
        assertEquals(colors, names("values-night/widget_colors.xml").keys)
        for (theme in listOf("values-v31", "values-night-v31")) {
            val own = names("$theme/widget_colors.xml")
            assertEquals(colors, own.keys)
            for ((name, value) in own) assertTrue("$theme $name: $value", value.startsWith("@android:color/system_"))
        }
    }

    @Test
    fun everyTextIsInBothLanguages() = assertEquals(names("values/strings.xml").keys, names("values-es/strings.xml").keys)
}
