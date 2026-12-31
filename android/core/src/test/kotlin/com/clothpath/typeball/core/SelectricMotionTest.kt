package com.clothpath.typeball.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs

/** R55 and R58, with values worked out from the plan's formulas. */
class SelectricMotionTest {
    private fun near(expected: Double, actual: Double) = assertEquals(expected, actual, 1e-9)

    @Test
    fun turnDuration() {
        near(0.040, SelectricMotion.turnDuration(0.0))
        near(0.055, SelectricMotion.turnDuration(PI / 2))
        near(0.070, SelectricMotion.turnDuration(PI))
        near(0.070, SelectricMotion.turnDuration(4.0))
    }

    @Test
    fun strikeTimeline() {
        near(0.5, SelectricMotion.strike(0.010))
        near(1.0, SelectricMotion.strike(0.020))
        near(-0.125, SelectricMotion.strike(0.072))
        near(0.030, SelectricMotion.strike(0.116))
        near(0.0, SelectricMotion.strike(0.150))
        near(0.5, SelectricMotion.ink(0.014))
        near(0.5, SelectricMotion.ribbon(0.008))
        near(1.0, SelectricMotion.ribbon(0.039))
        near(0.5, SelectricMotion.ribbon(0.0725))
    }

    @Test
    fun carriedTurn() {
        // u = 0.4: turn = 1.016 * 0.5, and the velocity term is 0.4 * 0.36.
        near(0.508 * 2 + 0.144, SelectricMotion.carriedTurn(0.0, 2.0, 1.0, 0.4))
        near(0.508 * 2 + 0.144, SelectricMotion.carriedTurn(0.0, 2.0, 7.0, 0.4)) // limited to 1
        near(0.508 * 2 - 0.072, SelectricMotion.carriedTurn(0.0, 2.0, -0.5, 0.4))
        near(2.0, SelectricMotion.carriedTurn(0.0, 2.0, 1.0, 1.0))
        near(0.6, SelectricMotion.carriedTurnRate(0.0, 2.0, 0.6, 0.0))
        for (i in 1 until 100) {
            val u = i / 100.0
            val numeric = (SelectricMotion.carriedTurn(0.3, 2.0, -0.7, u + 1e-6) -
                SelectricMotion.carriedTurn(0.3, 2.0, -0.7, u - 1e-6)) / 2e-6
            assertEquals("$u", numeric, SelectricMotion.carriedTurnRate(0.3, 2.0, -0.7, u), 1e-4)
        }
    }

    @Test
    fun exchange() {
        near(0.0, SelectricMotion.exchange(0.0))
        near(0.515, SelectricMotion.exchange(0.41))
        near(1.03, SelectricMotion.exchange(0.82))
        near(1.015, SelectricMotion.exchange(0.91))
        near(1.0, SelectricMotion.exchange(1.0))
        // One of the two centres is always within 1.1 radii of the window's.
        for (i in 0..1000) {
            val moved = SelectricMotion.exchange(i / 1000.0) * SelectricMotion.exchangeSpacing
            assertTrue("$i", minOf(abs(moved), abs(moved - SelectricMotion.exchangeSpacing)) <= 1.1)
        }
    }
}
