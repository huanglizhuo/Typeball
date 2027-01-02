package com.clothpath.typeball.core

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element

/** R27: the app's two languages hold the same texts, and code holds none of its own. */
class InterfaceTextTest {
    private val android = generateSequence(File("").absoluteFile) { it.parentFile }
        .first { File(it, "app/src/main/res").isDirectory }
    private val res = File(android, "app/src/main/res")

    private fun strings(folder: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(res, "$folder/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).map { nodes.item(it) as Element }
            .filter { it.getAttribute("translatable") != "false" }
            .associate { it.getAttribute("name") to it.textContent }
    }

    private fun arguments(text: String) = Regex("""%(\d+\$)?[-#+ 0,(]*\d*(\.\d+)?[a-zA-Z]""")
        .findAll(text).map { it.value }.sorted().toList()

    @Test
    fun englishAndChineseHoldTheSameTexts() {
        val english = strings("values")
        val chinese = strings("values-zh")
        assertEquals(english.keys, chinese.keys)
        for (key in english.keys) {
            assertTrue(key, english.getValue(key).isNotBlank() && chinese.getValue(key).isNotBlank())
            assertEquals(key, arguments(english.getValue(key)), arguments(chinese.getValue(key)))
        }
        // Traditional Chinese systems get the Simplified texts, from a copy.
        assertEquals(
            File(res, "values-zh/strings.xml").readText(),
            File(res, "values-b+zh+Hant/strings.xml").readText(),
        )
    }

    /** Chinese that is allowed in code, by file and literal, with the reason. */
    private val allowed = mapOf(
        // What is typed in Chinese, not interface: punctuation.
        "PinyinEngine.kt" to Regex("""[，。？！：；（）《》【】、]"""),
        "TrialPage.kt" to Regex("""[，。？！：；（）《》【】、“”‘’]"""),
        // The legends of the comma and full stop keys in Chinese typing (R26).
        "MechanicalKeyboardView.kt" to Regex("""[，。]"""),
        // The nine-key (R69): its column's marks, what '1' types, and a wheel of its ball.
        "ReadingStripView.kt" to Regex("""[，。？！：；]"""),
        "TypingSession.kt" to Regex("、"),
        "TypeWheel.kt" to Regex("ghi40jkl5mno6、"),
        // The sample sheet and the practice word follow the typing language (R27.3).
        "RootActivity.kt" to Regex("""你好，世界。.*"""),
        "GuideActivity.kt" to Regex("""你好"""),
        // A model value that is never shown or spoken; shared layout vectors compare it.
        "KeyboardLayout.kt" to listOf(
            "切换键盘", "分词", "重输", "符", "返回", "，", "。", "、", "“", "”", "：", "；", "！", "？", "‘", "’", "［", "］", "「", "」", "《", "》", "【", "】",
            "@#\\${'$'}_&-+（）", "@#\\${'$'}_&-+（）/", "£¢€¥^°=「」\\\\", "%‘’™✓［］", "、“”：；！？",
        ).joinToString("|") { java.util.regex.Pattern.quote(it) }.toRegex(),
        // Measured once to load the CJK font.
        "Art.kt" to Regex("""中"""),
    )

    @Test
    fun noChineseTextIsLeftInTheCode() {
        val literal = Regex(""""((?:[^"\\\n]|\\.)*)"""")
        val chinese = Regex("""[\u3000-\u303f\u4e00-\u9fff\uff00-\uffef]""")
        val comment = Regex("""(?m)/\*[\s\S]*?\*/|^\s*//.*|\s//\s.*""")
        val left = listOf("app/src/main/kotlin", "core/src/main/kotlin").flatMap { root ->
            File(android, root).walk().filter { it.extension == "kt" }.flatMap { file ->
                literal.findAll(file.readText().replace(comment, ""))
                    .map { it.groupValues[1] }
                    .filter { chinese.containsMatchIn(it) && allowed[file.name]?.matches(it) != true }
                    .map { "${file.name}: $it" }
            }
        }
        assertEquals(emptyList<String>(), left)
    }
}
