package com.clothpath.typeball.keyboard

import android.graphics.Bitmap
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.clothpath.typeball.core.TypeWheel
import com.clothpath.typeball.typeball.SelectricElement
import kotlin.math.round
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class LoupeRasterTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private inline fun <reified T : View> ViewGroup.child() =
        (0 until childCount).map(::getChildAt).filterIsInstance<T>().single()

    @Test
    fun stationaryCarriageKeepsTheTextureOnWholeScreenPixels() = KeyboardHost().use { host ->
        host.idle(550)
        val directory = File(instrumentation.targetContext.filesDir, "lens").apply { mkdirs() }
        val density = host.activity.resources.displayMetrics.density
        val container = host.container(host.root.width / density * 324f / 390f)
        val keyboard = container.keyboardView
        val element = keyboard.child<SelectricKeybedView>().child<SelectricElement>()
        val texture = element.child<TextureView>()
        val at = IntArray(2)
        // Include fractional stops on both sides of the track. Save paired
        // captures for comparing the GL pass and the Android compositor.
        for ((key, fraction) in listOf("w" to 0.25f, "d" to 0.53f, "h" to 0.81f, "O" to 0.08f)) {
            host.run {
                keyboard.followCaret(fraction, false)
                element.setWheel(if (key == "O") TypeWheel.LETTERS else TypeWheel.LOWERCASE, false)
                element.select(key, mediaTime(), 0.0)
            }
            host.idle(425)
            lateinit var gpu: Bitmap
            host.run {
                texture.getLocationOnScreen(at)
                gpu = texture.bitmap!!
                assertEquals(0, element.renderer.errors)
                val x = keyboard.x + element.x
                val y = keyboard.y + element.y
                assertEquals("horizontal alignment at $fraction", round(x), x, 0.001f)
                assertEquals("vertical alignment at $fraction", round(y), y, 0.001f)
            }
            val screen = instrumentation.uiAutomation.takeScreenshot()
            val image = Bitmap.createBitmap(screen, at[0], at[1], gpu.width, gpu.height)
            for ((tag, bitmap) in listOf("gl" to gpu, "view" to image)) {
                File(directory, "$key-$tag.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            }
        }
    }
}
