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
class KeyboardInputEngine {
    var page = KeyboardPage.LETTERS
        private set
    var shift = ShiftState.OFF
        private set
    private var lastShiftTap = -1.0
    private var shiftHeld = false
    private var typedWhileHeld = false
    /** 当前的一次性状态是自动大写点亮的。 */
    private var autoShift = false
    /** 宿主最近报告的位置；用户取消或已用掉大写的位置不再自动点亮。 */
    private var position: String? = null
    private var spentPosition: String? = null
    private var cancelledAutoShift = false

    /** Shift as it stands, and whether auto-capitalisation lit it; for [restoreShift]. */
    fun shiftSnapshot(): Pair<ShiftState, Boolean> = shift to autoShift

    /** R28: a one-shot Shift a letter used up comes back when a symbol takes the letter's place. */
    fun restoreShift(saved: Pair<ShiftState, Boolean>): Boolean {
        if (shift != ShiftState.OFF || saved.first != ShiftState.ONE_SHOT) return false
        shift = ShiftState.ONE_SHOT
        autoShift = saved.second
        spentPosition = null
        return true
    }

    fun rows(): List<KeyRow> = KeyboardLayout.rows(page, shiftLocked = shift == ShiftState.LOCKED)

    /**
     * 控制器在上下文可能变化时调用。[position] 由宿主报告的内容组成（null = 未提供），
     * 只有它变了才算换了位置，重复或迟到的回调不会重新点亮。返回 shift 状态是否变化。
     */
    fun setAutoCapitalize(wanted: Boolean, position: String?): Boolean {
        if (position != null) {
            this.position = position
            if (position != spentPosition) spentPosition = null
        }
        if (wanted && shift == ShiftState.OFF && page == KeyboardPage.LETTERS && position != null && spentPosition == null) {
            shift = ShiftState.ONE_SHOT
            autoShift = true
            return true
        }
        if (!wanted && autoShift && shift == ShiftState.ONE_SHOT) {
            shift = ShiftState.OFF
            autoShift = false
            return true
        }
        return false
    }

    fun handleKey(keyID: String, at: Double = currentTime()): InputEvent {
        val event = InputEvent()
        if (keyID != FunctionKeyID.shift) cancelledAutoShift = false
        when (keyID) {
            FunctionKeyID.shift -> if (page == KeyboardPage.LETTERS) {
                val old = shift
                val isDoubleTap = at - lastShiftTap <= DOUBLE_TAP_SHIFT_INTERVAL
                shift = when (old) {
                    // 刚取消了自动大写又快速按一次，仍是双击锁定。
                    ShiftState.OFF -> if (cancelledAutoShift && isDoubleTap) ShiftState.LOCKED else ShiftState.ONE_SHOT
                    ShiftState.ONE_SHOT -> when {
                        autoShift -> ShiftState.OFF
                        // 与上一次按下 shift 的间隔在阈值内 → 锁定，否则仍为一次性。
                        isDoubleTap -> ShiftState.LOCKED
                        else -> ShiftState.ONE_SHOT
                    }
                    ShiftState.LOCKED -> ShiftState.OFF
                }
                cancelledAutoShift = autoShift && old == ShiftState.ONE_SHOT
                if (cancelledAutoShift) spentPosition = position
                autoShift = false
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
                    val upper = shift != ShiftState.OFF || shiftHeld
                    spentPosition = position
                    event.insertedText = if (upper) keyID.uppercase() else keyID
                    if (shiftHeld) {
                        // 按住期间保持大写，一次性状态到松开时才复位。
                        typedWhileHeld = true
                    } else if (shift == ShiftState.ONE_SHOT) {
                        shift = ShiftState.OFF
                        autoShift = false
                        event.shiftChanged = true
                    }
                } else {
                    event.insertedText = keyID
                }
            }
        }
        // 字母以外的键改了正文：之后的位置重新判断。
        if (event.deleteCount > 0 || event.insertedText?.firstOrNull()?.isLetter() == false) spentPosition = null
        return event
    }

    /**
     * Shift 键按住 / 松开（按下本身仍走 [handleKey]）。返回 shift 状态是否变化。
     * 按住时打过字母，松开后一次性状态复位，锁定保持；没打过则状态不变，
     * 除非手指滑到了字母键上（[slidToLetter]），那个字母仍要大写。
     */
    fun holdShift(held: Boolean, slidToLetter: Boolean = false): Boolean {
        if (held) {
            shiftHeld = true
            return false
        }
        if (!shiftHeld) return false
        val old = shift
        if (typedWhileHeld) {
            if (shift == ShiftState.ONE_SHOT && !autoShift) shift = ShiftState.OFF
        } else if (slidToLetter && shift == ShiftState.OFF) {
            shift = ShiftState.ONE_SHOT
        }
        endShiftHold()
        return shift != old
    }

    private fun endShiftHold() {
        shiftHeld = false
        typedWhileHeld = false
    }

    /** 长按退格的一次连删脉冲。返回需要删除的字符数。 */
    fun handleDeleteRepeat(at: Double = currentTime()): Int = 1

    fun reset() {
        page = KeyboardPage.LETTERS
        shift = ShiftState.OFF
        lastShiftTap = -1.0
        autoShift = false
        cancelledAutoShift = false
        position = null
        spentPosition = null
        endShiftHold()
    }

    private fun setPage(newPage: KeyboardPage, event: InputEvent) {
        if (newPage == page) return
        page = newPage
        event.pageChanged = true
        endShiftHold()
        if (shift != ShiftState.OFF) {
            shift = ShiftState.OFF
            autoShift = false
            event.shiftChanged = true
        }
    }

    companion object {
        private const val DOUBLE_TAP_SHIFT_INTERVAL = 0.3
        /** 单调时钟（秒）。 */
        fun currentTime(): Double = System.nanoTime() / 1e9
    }
}
