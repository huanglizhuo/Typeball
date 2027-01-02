package com.clothpath.typeball.host

import android.content.Intent
import android.os.Bundle
import com.clothpath.typeball.R

/** Paper-card overview of the keyboard's built-in gestures, with a direct link to the trial desk. */
class GestureGuideActivity : WorkbenchActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val muted = getColor(R.color.workbench_muted)
        val intro = label(getString(R.string.gestures_intro), 15f, muted)
        val cards = listOf(
            R.string.gesture_cursor_title to R.string.gesture_cursor_body,
            R.string.gesture_erase_title to R.string.gesture_erase_body,
            R.string.gesture_word_delete_title to R.string.gesture_word_delete_body,
            R.string.gesture_symbols_title to R.string.gesture_symbols_body,
        ).map { (titleRes, bodyRes) ->
            val heading = label(getString(titleRes), 16f, bold = true).apply { heading() }
            val body = label(getString(bodyRes), 15f, muted).apply {
                setLineSpacing(dp(3f), 1f)
            }
            paperCard(column(heading, body, gap = 6))
        }
        val fromTrial = intent.getBooleanExtra(EXTRA_FROM_TRIAL, false)
        val tryButton = keyButton(getString(R.string.gestures_try), R.drawable.ic_arrow_right).apply {
            tag = "gestures.try"
            setOnClickListener {
                if (fromTrial) finish() else startActivity(Intent(this@GestureGuideActivity, TrialActivity::class.java))
            }
        }
        val content = column(intro, *cards.toTypedArray(), tryButton, gap = 14)
        showPage(backBar(getString(R.string.gestures_title)), content)
    }

    companion object {
        const val EXTRA_FROM_TRIAL = "from_trial"
    }
}
