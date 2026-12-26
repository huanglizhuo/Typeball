package com.clothpath.typeball.core

// 中文输入的状态与设置规则。

/** 中文词库的加载状态；未就绪时，中文模式下以提示替代候选。 */
enum class DictionaryStatus { PREPARING, FAILED, READY }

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

/** “清除已学词语”的二次确认。[show] 收到按钮应显示哪一句。 */
class ClearConfirmation(
    private val scheduler: Scheduler,
    private val clear: (done: (Boolean) -> Unit) -> Unit,
    private val show: (Prompt) -> Unit,
) {
    private var armed = false
    private var revert: Cancellable? = null

    fun tap() {
        revert?.cancel()
        if (!armed) {
            armed = true
            show(Prompt.CONFIRM)
            revert = scheduler.schedule(3.0, ::cancel)
            return
        }
        armed = false
        clear { cleared ->
            show(if (cleared) Prompt.CLEARED else Prompt.FAILED)
            revert = scheduler.schedule(2.0, ::cancel)
        }
    }

    /** 离开页面：复原。 */
    fun cancel() {
        revert?.cancel()
        revert = null
        armed = false
        show(Prompt.TITLE)
    }

    enum class Prompt { TITLE, CONFIRM, CLEARED, FAILED }
}
