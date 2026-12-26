package com.clothpath.typeball.core

enum class KeyboardPerfEvent {
    TOUCH,
    KEY_DOWN_FIRST_FRAME,
    TEXT_COMMIT,
    CANDIDATES_SHOWN,
    KEYBOARD_FOCUS,
    KEYBOARD_READY,
}

enum class KeyboardPerfSpan(val traceName: String) {
    CANDIDATE_COMMIT("typeball.candidateCommit"),
    CANDIDATES_REFRESH("typeball.candidatesRefresh"),
    KEYBOARD_APPEAR("typeball.keyboardAppear"),
}

data class KeyboardPerfMetrics(
    val touchToKeyDownFirstFrame: List<Double> = emptyList(),
    val touchToTextCommit: List<Double> = emptyList(),
    val touchToCandidatesShown: List<Double> = emptyList(),
    val keyboardAppearToReady: List<Double> = emptyList(),
)

/**
 * 04a 性能阶段追踪：只记录阶段事件、耗时区间和单调时钟时间，绝不记录按键、正文或宿主名称。
 * 区间通过 [spanListener] 交给平台层（Android Trace），内存样本供自动化基准测试统计 P50/P95。
 */
object KeyboardPerfTrace {
    data class Sample(val event: KeyboardPerfEvent, val time: Double)

    @Volatile var clock: () -> Double = { System.nanoTime() / 1_000_000_000.0 }
    @Volatile var isEnabled = true
    @Volatile var spanListener: ((span: KeyboardPerfSpan, begin: Boolean) -> Unit)? = null

    private val lock = Any()
    private val samples = ArrayList<Sample>()
    private const val CAPACITY = 4096

    fun mark(event: KeyboardPerfEvent) {
        if (!isEnabled) return
        val time = clock()
        synchronized(lock) {
            samples.add(Sample(event, time))
            if (samples.size > CAPACITY) samples.subList(0, samples.size - CAPACITY).clear()
        }
    }

    fun <T> measure(span: KeyboardPerfSpan, block: () -> T): T {
        if (!isEnabled) return block()
        spanListener?.invoke(span, true)
        try {
            return block()
        } finally {
            spanListener?.invoke(span, false)
        }
    }

    fun snapshot(): List<Sample> = synchronized(lock) { samples.toList() }

    fun reset() = synchronized(lock) { samples.clear() }

    fun intervals(from: List<Sample> = snapshot()): KeyboardPerfMetrics {
        val frame = ArrayList<Double>()
        val commit = ArrayList<Double>()
        val shown = ArrayList<Double>()
        val ready = ArrayList<Double>()
        for ((index, sample) in from.withIndex()) {
            val rest = from.subList(index + 1, from.size)
            when (sample.event) {
                KeyboardPerfEvent.TOUCH -> {
                    rest.firstOrNull { it.event == KeyboardPerfEvent.KEY_DOWN_FIRST_FRAME }?.let {
                        frame.add(it.time - sample.time)
                    }
                    rest.firstOrNull { it.event == KeyboardPerfEvent.TEXT_COMMIT }?.let {
                        commit.add(it.time - sample.time)
                    }
                    rest.firstOrNull { it.event == KeyboardPerfEvent.CANDIDATES_SHOWN }?.let {
                        shown.add(it.time - sample.time)
                    }
                }
                KeyboardPerfEvent.KEYBOARD_FOCUS ->
                    rest.firstOrNull { it.event == KeyboardPerfEvent.KEYBOARD_READY }?.let {
                        ready.add(it.time - sample.time)
                    }
                else -> Unit
            }
        }
        return KeyboardPerfMetrics(frame, commit, shown, ready)
    }

    fun percentile(p: Double, values: List<Double>): Double {
        if (values.isEmpty()) return 0.0
        val sorted = values.sorted()
        val rank = (p * (sorted.size - 1)).toInt().coerceIn(0, sorted.size - 1)
        return sorted[rank]
    }
}
