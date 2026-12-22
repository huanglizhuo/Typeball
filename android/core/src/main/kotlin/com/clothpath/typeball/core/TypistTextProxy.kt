package com.clothpath.typeball.core

import java.util.UUID

/**
 * 输入目标的最小接口。[TypingSession] compares contexts right after its own edits, so on a
 * remote InputConnection the implementation must keep a local cache that already reflects
 * [insertText] and [deleteBackward] when they return.
 */
interface TypistTextProxy {
    /**
     * Text before the caret; null when unknown or when there is a selection. Must not be a
     * fixed-length window that shifts when nothing changed: a different string means the
     * caret or the document moved.
     */
    val contextBefore: String?
    val contextAfter: String? get() = null
    val documentID: UUID? get() = null
    val traits: FieldTraits get() = FieldTraits()

    fun moveCursor(steps: Int)
    fun insertText(text: String)

    /** Deletes one grapheme cluster (not one UTF-16 unit), or the selection. */
    fun deleteBackward()
}
