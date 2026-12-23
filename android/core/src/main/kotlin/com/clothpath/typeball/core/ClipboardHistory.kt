package com.clothpath.typeball.core

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException

/**
 * R32.2: the kept clipboard texts, in one private file. Every call reads the file, drops what
 * has expired and writes it again, so expired text is gone from storage and not only hidden.
 * Never log anything held here.
 */
class ClipboardHistory(private val file: File, private val now: () -> Long = System::currentTimeMillis) {
    data class Item(val text: String, val at: Long, val pinned: Boolean)

    /** Pinned first, then newest first. */
    fun items(): List<Item> = edit { it }

    /** [at] is when the text was copied. The same text is kept once. */
    fun add(text: String, at: Long) {
        if (text.isBlank() || text.length > MAX_LENGTH) return
        edit { items ->
            val old = items.firstOrNull { it.text == text }
            items.filter { it.text != text } + Item(text, maxOf(at, old?.at ?: at), old?.pinned == true)
        }
    }

    /** An unpinned item's hour starts again, so that unpinning does not delete it. */
    fun setPinned(text: String, pinned: Boolean) {
        edit { items -> items.map { if (it.text == text) Item(text, now(), pinned) else it } }
    }

    fun delete(text: String) {
        edit { items -> items.filter { it.text != text } }
    }

    fun clear() {
        edit { emptyList() }
    }

    fun clearUnpinned() {
        edit { items -> items.filter { it.pinned } }
    }

    private fun edit(change: (List<Item>) -> List<Item>): List<Item> {
        val stored = read()
        val time = now()
        val sorted = change(stored).filter { it.pinned || time - it.at < KEPT_MILLIS }
            .sortedWith(compareByDescending<Item> { it.pinned }.thenByDescending { it.at })
        var unpinned = 0
        val result = sorted.filter { it.pinned || ++unpinned <= MAX_ITEMS }
        if (result != stored) write(result)
        return result
    }

    private fun read(): List<Item> {
        if (!file.exists()) return emptyList()
        return try {
            DataInputStream(file.inputStream().buffered()).use { input ->
                List(input.readInt().also { if (it !in 0..MAX_STORED) throw IOException() }) {
                    val at = input.readLong()
                    val pinned = input.readBoolean()
                    val length = input.readInt()
                    if (length !in 0..MAX_LENGTH * 4) throw IOException()
                    Item(String(ByteArray(length).also(input::readFully), Charsets.UTF_8), at, pinned)
                }
            }
        } catch (e: IOException) {
            file.delete() // A file that cannot be read is not kept.
            emptyList()
        }
    }

    private fun write(items: List<Item>) {
        if (items.isEmpty()) {
            file.delete()
            return
        }
        val next = File(file.path + ".new")
        try {
            DataOutputStream(next.outputStream().buffered()).use { output ->
                output.writeInt(items.size)
                for (item in items) {
                    output.writeLong(item.at)
                    output.writeBoolean(item.pinned)
                    val bytes = item.text.toByteArray(Charsets.UTF_8)
                    output.writeInt(bytes.size)
                    output.write(bytes)
                }
            }
            if (!next.renameTo(file)) next.delete()
        } catch (e: IOException) {
            next.delete()
        }
    }

    companion object {
        const val MAX_ITEMS = 20
        const val MAX_LENGTH = 10_000
        const val KEPT_MILLIS = 60 * 60 * 1000L
        const val OFFERED_MILLIS = 3 * 60 * 1000L
        private const val MAX_STORED = 10_000

        /** Sensitive clips and what is seen in password or no-learning fields are never kept. */
        fun keeps(sensitive: Boolean, field: FieldTraits) =
            !sensitive && !field.isPassword && !field.noPersonalizedLearning

        /** Whether a clip copied [age] ms ago gets a paste button in [field]. */
        fun offers(age: Long, dealtWith: Boolean, sensitive: Boolean, field: FieldTraits) =
            !dealtWith && age < OFFERED_MILLIS && !field.isPassword &&
                !(field.noPersonalizedLearning && sensitive)
    }
}
