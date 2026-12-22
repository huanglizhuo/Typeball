package com.clothpath.typeball.core

/** 处理一次按键后，宿主需要执行的动作与状态变化。 */
data class InputEvent(
    var insertedText: String? = null,
    var deleteCount: Int = 0,
    var pageChanged: Boolean = false,
    var shiftChanged: Boolean = false,
    var openSettings: Boolean = false,
)

/** 纯输入状态机：页面、大小写。时间单位为秒。 */
class KeyboardInputEngine(val doubleTapShiftInterval: Double = 0.3) {
    var page = KeyboardPage.LETTERS
        private set
    var shift = ShiftState.OFF
        private set
    private var lastShiftTap = -1.0

    fun rows(): List<KeyRow> = KeyboardLayout.rows(page, shiftLocked = shift == ShiftState.LOCKED)

    fun handleKey(keyID: String, at: Double = currentTime(), autoCapitalize: Boolean = false): InputEvent {
        val event = InputEvent()
        when (keyID) {
            FunctionKeyID.shift -> if (page == KeyboardPage.LETTERS) {
                val old = shift
                shift = when (old) {
                    ShiftState.OFF -> ShiftState.ONE_SHOT
                    // 与上一次按下 shift 的间隔在阈值内 → 锁定，否则仍为一次性。
                    ShiftState.ONE_SHOT ->
                        if (at - lastShiftTap <= doubleTapShiftInterval) ShiftState.LOCKED else ShiftState.ONE_SHOT
                    ShiftState.LOCKED -> ShiftState.OFF
                }
                lastShiftTap = at
                if (shift != old) event.shiftChanged = true
            }
            FunctionKeyID.delete -> event.deleteCount = 1
            FunctionKeyID.space -> event.insertedText = " "
            FunctionKeyID.`return` -> event.insertedText = "\n"
            FunctionKeyID.numbers -> setPage(KeyboardPage.NUMBERS, event)
            FunctionKeyID.letters -> setPage(KeyboardPage.LETTERS, event)
            FunctionKeyID.symbols -> setPage(KeyboardPage.SYMBOLS, event)
            FunctionKeyID.nextKeyboard -> {} // The hosting input service handles this UI event.
            FunctionKeyID.settings -> event.openSettings = true
            else -> if (keyID in KeyboardLayout.printableIDs) {
                if (page == KeyboardPage.LETTERS && keyID.isLetter && keyID.isLowercase) {
                    val upper = shift != ShiftState.OFF || autoCapitalize
                    event.insertedText = if (upper) keyID.uppercase() else keyID
                    if (shift == ShiftState.ONE_SHOT) {
                        shift = ShiftState.OFF
                        event.shiftChanged = true
                    }
                } else {
                    event.insertedText = keyID
                }
            }
        }
        return event
    }

    /** 长按退格的一次连删脉冲。返回需要删除的字符数。 */
    fun handleDeleteRepeat(at: Double = currentTime()): Int = 1

    fun reset() {
        page = KeyboardPage.LETTERS
        shift = ShiftState.OFF
        lastShiftTap = -1.0
    }

    private fun setPage(newPage: KeyboardPage, event: InputEvent) {
        if (newPage == page) return
        page = newPage
        event.pageChanged = true
        if (shift != ShiftState.OFF) {
            shift = ShiftState.OFF
            event.shiftChanged = true
        }
    }

    companion object {
        /** 单调时钟（秒）。 */
        fun currentTime(): Double = System.nanoTime() / 1e9
    }
}
