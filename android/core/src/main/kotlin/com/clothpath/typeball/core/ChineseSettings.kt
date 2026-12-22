package com.clothpath.typeball.core

// 中文输入的状态与设置规则。

/** 中文词库的加载状态；[message] 在中文模式下替代候选。 */
enum class DictionaryStatus(val message: String?) {
    PREPARING("正在准备中文词库…"),
    FAILED("中文暂不可用，点此重试"),
    READY(null),
}

/**
 * Loads the engines once. Callbacks run after every attempt and are kept until one succeeds,
 * so a retry from anywhere reaches everyone still waiting. Main thread only.
 */
class EngineLoader(private val install: (done: (Boolean) -> Unit) -> Unit) {
    var status = DictionaryStatus.PREPARING
        private set
    private var running = false
    private val waiting = LinkedHashSet<() -> Unit>()

    /** Starts an attempt unless one is running or one has succeeded. */
    fun load(completion: () -> Unit) {
        if (status == DictionaryStatus.READY) return completion()
        waiting.add(completion)
        if (running) return
        running = true
        status = DictionaryStatus.PREPARING
        install { succeeded ->
            running = false
            status = if (succeeded) DictionaryStatus.READY else DictionaryStatus.FAILED
            val callbacks = waiting.toList()
            if (succeeded) waiting.clear()
            callbacks.forEach { it() }
        }
    }

    fun forget(completion: () -> Unit) {
        waiting.remove(completion)
    }
}

/** “清除已学词语”的二次确认。[show] 收到按钮应显示的标题。 */
class ClearConfirmation(
    private val scheduler: Scheduler,
    private val clear: () -> Boolean,
    private val show: (String) -> Unit,
) {
    private var armed = false
    private var revert: Cancellable? = null

    fun tap() {
        revert?.cancel()
        if (!armed) {
            armed = true
            show(CONFIRM)
            revert = scheduler.schedule(3.0, ::cancel)
            return
        }
        armed = false
        show(if (clear()) CLEARED else FAILED)
        revert = scheduler.schedule(2.0, ::cancel)
    }

    /** 离开页面：复原。 */
    fun cancel() {
        revert?.cancel()
        revert = null
        armed = false
        show(TITLE)
    }

    companion object {
        const val TITLE = "清除已学词语"
        const val CONFIRM = "再点一次确认清除"
        const val CLEARED = "已清除"
        const val FAILED = "清除失败，请重试"
    }
}
