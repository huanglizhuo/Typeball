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
    val fieldIdentity: FieldIdentity get() = FieldIdentity(null, 0, 0)
    /** 回车键面显示的作用，与实际执行的动作一致；只换行时为“⏎”。 */
    val returnFace: String get() = "⏎"

    fun moveCursor(steps: Int)
    fun insertText(text: String)

    /** Deletes one grapheme cluster (not one UTF-16 unit), or the selection. */
    fun deleteBackward()

    /** Deletes up to [count] grapheme clusters. */
    fun deleteBackward(count: Int) {
        repeat(count) { deleteBackward() }
    }

    /** Pairs a host batch edit on one connection. Implementations must end on the instance that began. */
    fun beginBatchEdit() {}

    fun endBatchEdit() {}

    /** 是否支持进程内连续二维浮点光标拖动（仅主 App 试打台）。 */
    val supportsFloatingCursor: Boolean get() = false
    fun beginFloatingCursor() {}
    fun updateFloatingCursor(dxDp: Float, dyDp: Float) {}
    fun endFloatingCursor() {}
}
