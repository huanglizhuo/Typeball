package com.clothpath.typeball.host

import android.app.AlertDialog
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.method.LinkMovementMethod
import android.text.style.ClickableSpan
import android.view.View
import com.clothpath.typeball.R

class PrivacyActivity : WorkbenchActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val body = label(getString(R.string.privacy), 16f, getColor(R.color.workbench_ink)).apply {
            setLineSpacing(dp(4f), 1f)
        }
        showPage(backBar(getString(R.string.privacy_title)), paperCard(body))
    }
}

class AboutActivity : WorkbenchActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val ink = getColor(R.color.workbench_ink)
        val version = packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()
        // The licences link opens the full licence texts (moved from the settings footer).
        val licenceLink = label(getString(R.string.licences), 16f, getColor(R.color.workbench_action), bold = true).apply {
            tag = "about.licences"
            val span = SpannableString(text)
            span.setSpan(object : ClickableSpan() {
                override fun onClick(widget: View) = showLicences()
            }, 0, span.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            text = span
            highlightColor = 0
            movementMethod = LinkMovementMethod.getInstance()
        }
        val copy = column(
            label(getString(R.string.version_format, version), 16f, ink, bold = true),
            label(getString(R.string.about_engine), 15f, ink),
            label(getString(R.string.about_fonts), 15f, ink),
            licenceLink,
            gap = 10,
        )
        showPage(backBar(getString(R.string.about)), paperCard(copy))
    }

    private fun showLicences() {
        val text = listOf("NOTICES", "licenses").flatMap { folder ->
            assets.list(folder).orEmpty().map { "$folder/$it" }
        }.joinToString("\n\n————\n\n") { path ->
            path.substringAfter('/') + "\n\n" + assets.open(path).bufferedReader().use { it.readText() }
        }
        AlertDialog.Builder(this).setTitle(R.string.licences).setMessage(text).setPositiveButton(R.string.done, null).show()
    }
}
