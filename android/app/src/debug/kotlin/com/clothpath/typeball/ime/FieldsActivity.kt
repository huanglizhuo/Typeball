package com.clothpath.typeball.ime

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.text.InputType
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView

/** One field of each kind. `--es focus <tag>` picks the one that opens the keyboard. */
class FieldsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            isFocusableInTouchMode = true
        }
        val status = TextView(this).apply { tag = "status"; text = "-" }
        val dark = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        androidx.core.view.WindowInsetsControllerCompat(window, window.decorView).isAppearanceLightStatusBars = !dark
        column.addView(status)
        val text = InputType.TYPE_CLASS_TEXT
        fun field(name: String, type: Int, options: Int = 0) = EditText(this).apply {
            tag = name
            id = View.generateViewId()
            hint = name
            inputType = type
            imeOptions = options
            setOnEditorActionListener { _, action, _ -> status.text = "action=$action"; true }
            column.addView(this)
        }
        field("plain", text or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES)
        field("multiline", text or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_MULTI_LINE)
        field("url", text or InputType.TYPE_TEXT_VARIATION_URI)
        field("email", text or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS)
        field("search", text, EditorInfo.IME_ACTION_SEARCH)
        field("password", text or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        field("number", InputType.TYPE_CLASS_NUMBER)
        field("number_password", InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        field("private", text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING)
        PartialField(this).also { partial ->
            partial.tag = "partial"
            partial.id = View.generateViewId()
            partial.hint = "partial"
            partial.inputType = text
            partial.imeOptions = EditorInfo.IME_ACTION_DONE
            partial.setOnEditorActionListener { _, action, _ -> status.text = "action=$action"; true }
            column.addView(partial)
        }
        val landscape = resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
        val terminal = Terminal(this, status).apply { tag = "terminal" }
        val terminalH = if (landscape) (56 * resources.displayMetrics.density).toInt() else 100
        column.addView(terminal, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, terminalH))
        if (landscape) setContentView(android.widget.ScrollView(this).apply { addView(column) })
        else setContentView(column)
        savedInstanceState?.getCharSequence("status")?.let { status.text = it }
        column.findViewWithTag<View>(intent.getStringExtra("focus") ?: "plain").let { target ->
            target.requestFocus()
            target.postDelayed({
                getSystemService(InputMethodManager::class.java).showSoftInput(target, 0)
            }, 500)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putCharSequence("status", window.decorView.findViewWithTag<TextView>("status")?.text)
    }

    /** Returns only a short tail of context before the caret, like hosts that withhold full text. */
    class PartialField(context: Context) : EditText(context) {
        override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? {
            val base = super.onCreateInputConnection(outAttrs) ?: return null
            return object : android.view.inputmethod.InputConnectionWrapper(base, false) {
                override fun getTextBeforeCursor(n: Int, flags: Int): CharSequence? {
                    val text = super.getTextBeforeCursor(minOf(n, 12), flags) ?: return null
                    return text.takeLast(12)
                }

                override fun getTextAfterCursor(n: Int, flags: Int): CharSequence? =
                    super.getTextAfterCursor(minOf(n, 8), flags)?.take(8)
            }
        }
    }

    /** A TYPE_NULL target: shows the key codes it receives. */
    private class Terminal(context: Context, private val status: TextView) : View(context) {
        private val keys = StringBuilder()

        init {
            isFocusable = true
            isFocusableInTouchMode = true
        }

        override fun onCheckIsTextEditor() = true
        override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection {
            outAttrs.inputType = InputType.TYPE_NULL
            return BaseInputConnection(this, false)
        }

        override fun onKeyDown(keyCode: Int, event: android.view.KeyEvent): Boolean {
            keys.append(keyCode).append(' ')
            status.text = "keys=$keys"
            return true
        }
    }
}
