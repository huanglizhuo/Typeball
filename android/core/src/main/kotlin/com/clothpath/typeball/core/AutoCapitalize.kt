package com.clothpath.typeball.core

/** 依据光标前上下文与自动大写类型，判断下一个字母是否应大写。 */
object AutoCapitalize {
    /** [contextBefore]: null = 宿主未提供上下文（不做自动大写）；"" = 文档开头。 */
    fun shouldCapitalize(contextBefore: String?, type: AutocapitalizationType): Boolean = when (type) {
        AutocapitalizationType.NONE -> false
        AutocapitalizationType.ALL_CHARACTERS -> true
        AutocapitalizationType.WORDS ->
            contextBefore != null && (contextBefore.isEmpty() || contextBefore.lastGrapheme()!!.isWhitespace)
        AutocapitalizationType.SENTENCES -> contextBefore != null && startsSentence(contextBefore)
    }

    /** 句末标点或换行之后（只跳过空格/制表，不跳过换行）→ 新句首。 */
    private fun startsSentence(context: String): Boolean {
        var rest = context
        while (true) {
            val ch = rest.lastGrapheme() ?: return true
            if (ch.isNewline) return true
            if (!ch.isWhitespace) return ch == "." || ch == "!" || ch == "?"
            rest = rest.substring(0, rest.length - ch.length)
        }
    }
}
