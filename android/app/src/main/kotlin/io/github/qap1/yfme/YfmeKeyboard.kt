package io.github.qap1.yfme

import android.content.ClipboardManager
import android.content.res.Configuration
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Toast

/**
 * What was copied anywhere, one tap from any text field. It knows nothing of what is typed: letters go straight into the field and
 * are written down nowhere. While it is in use Android lets it read the clipboard, so what is copied then goes to the other devices.
 */
class YfmeKeyboard : InputMethodService(), KeysView.Does {
    private var keys: KeysView? = null
    private val board by lazy { getSystemService(ClipboardManager::class.java) }
    private val copied = ClipboardManager.OnPrimaryClipChangedListener { take() }
    private var shown = false
    private var seen: Long = 0

    override fun onCreateInputView(): View = KeysView(this, this).also { keys = it }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        if (!shown) {
            shown = true
            board.addPrimaryClipChangedListener(copied)
            take()
        }
        fresh()
    }

    override fun onFinishInputView(finishingInput: Boolean) {
        super.onFinishInputView(finishingInput)
        if (shown) board.removePrimaryClipChangedListener(copied)
        shown = false
        keys?.rest()
    }

    override fun onDestroy() {
        if (shown) board.removePrimaryClipChangedListener(copied)
        keys = null
        super.onDestroy()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Light or dark, or turned: Android keeps the old view otherwise.
        setInputView(onCreateInputView())
        fresh()
    }

    /** The whole screen is never needed for it, also when the phone lies on its side. */
    override fun onEvaluateFullscreenMode() = false

    private fun fresh() = Yfme.work.execute {
        val (copies, reels) = Copies.last(this) to Copies.reels(this)
        Yfme.main.post { keys?.fill(copies, reels) }
    }

    /** What lies on the clipboard goes into the chat, unless it did already. */
    private fun take() {
        // Off under Clipboard, or there is no chat yet.
        if (!Yfme.kept(this).getBoolean("watch", false)) return
        val about = try {
            board.primaryClipDescription ?: return
        } catch (e: SecurityException) {
            return Yfme.warn("the clipboard", e)
        }
        // The same copy each time the keyboard opens would start yfme for nothing.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (about.timestamp == seen) return
            seen = about.timestamp
        }
        Yfme.work.execute {
            val found = try {
                Clip.read(this)
            } catch (e: Exception) {
                return@execute Yfme.warn("the clipboard", e)
            }
            if (found is Clip.Found.Copy) Yfme.tell(this, "copied", found.about)
            // The core writes the list a moment later.
            Yfme.main.postDelayed({ if (shown) fresh() }, 900)
        }
    }

    override fun paste(line: CopyLine) {
        if (!line.cut) return put(line.text)
        // The list holds only its beginning. The rest is in yfme.
        Yfme.ask("whole", mapOf("id" to line.id)) { all ->
            val text = all as? String
            if (text.isNullOrEmpty()) Toast.makeText(this, R.string.keys_long, Toast.LENGTH_SHORT).show() else put(text)
        }
    }

    private fun put(text: String) {
        val to = currentInputConnection ?: return
        to.commitText(text, 1)
        // Several in order: the next one is put on the clipboard after this.
        if (Yfme.runs && Clip.own(this)) Yfme.tell(this, "pasted")
    }

    override fun type(text: String) {
        currentInputConnection?.commitText(text, 1)
    }

    override fun delete() {
        val to = currentInputConnection ?: return
        // As a key, so that what is marked goes, and a face goes whole.
        to.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_DEL))
        to.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_DEL))
    }

    private fun actionOf(info: EditorInfo?): Int {
        val o = info?.imeOptions ?: return 0
        if (o and EditorInfo.IME_FLAG_NO_ENTER_ACTION != 0) return 0
        return when (val a = o and EditorInfo.IME_MASK_ACTION) {
            EditorInfo.IME_ACTION_NONE, EditorInfo.IME_ACTION_UNSPECIFIED -> 0
            else -> a
        }
    }

    override fun enter() {
        val action = actionOf(currentInputEditorInfo)
        if (action != 0) currentInputConnection?.performEditorAction(action) else type("\n")
    }

    override fun usual() {
        val back = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            switchToPreviousInputMethod() || switchToNextInputMethod(false)
        } else {
            val token = window?.window?.attributes?.token
            val all = getSystemService(InputMethodManager::class.java)
            @Suppress("DEPRECATION")
            token != null && (all.switchToLastInputMethod(token) || all.switchToNextInputMethod(token, false))
        }
        if (!back) choose()
    }

    override fun choose() = getSystemService(InputMethodManager::class.java).showInputMethodPicker()
}
