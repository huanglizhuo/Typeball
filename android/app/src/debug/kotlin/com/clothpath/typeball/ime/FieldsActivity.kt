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
        field("plain", text or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_MULTI_LINE)
        field("search", text, EditorInfo.IME_ACTION_SEARCH)
        field("password", text or InputType.TYPE_TEXT_VARIATION_PASSWORD)
        field("number", InputType.TYPE_CLASS_NUMBER)
        field("private", text, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING)
        val terminal = Terminal(this, status).apply { tag = "terminal" }
        column.addView(terminal, LinearLayout.LayoutParams.MATCH_PARENT, 100)
        setContentView(column)
        column.findViewWithTag<View>(intent.getStringExtra("focus") ?: "plain").let { target ->
            target.requestFocus()
            target.postDelayed({
                getSystemService(InputMethodManager::class.java).showSoftInput(target, 0)
            }, 500)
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
