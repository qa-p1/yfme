package io.github.qap1.yfme

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.widget.Toast

/**
 * In front for a moment and never to be seen: only so may an app read what was copied. The bubble, the tile and the quiet
 * notification open it.
 */
class ClipActivity : Activity() {
    private var begun = false
    private val late = Runnable { if (!begun) end(R.string.clip_failed) }

    override fun onResume() {
        super.onResume()
        Yfme.main.postDelayed(late, 3000)
    }

    /** Android gives the clipboard only from here on, not in `onResume` already. */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || begun) return
        begun = true
        Yfme.main.removeCallbacks(late)
        val app = applicationContext
        Yfme.work.execute {
            val say = try {
                when (val found = Clip.read(app)) {
                    Clip.Found.Nothing -> R.string.clip_empty
                    Clip.Found.Own -> R.string.clip_own
                    Clip.Found.Secret -> R.string.clip_secret
                    Clip.Found.Large -> R.string.clip_big
                    is Clip.Found.Copy -> {
                        Yfme.tell(app, "copied", found.about)
                        R.string.clip_sent
                    }
                }
            } catch (_: Full) {
                R.string.clip_full
            } catch (e: Exception) {
                Yfme.warn("the clipboard", e)
                R.string.clip_failed
            }
            Yfme.main.post { end(say) }
        }
    }

    private fun end(say: Int) {
        Toast.makeText(applicationContext, say, Toast.LENGTH_SHORT).show()
        finish()
    }

    override fun onDestroy() {
        Yfme.main.removeCallbacks(late)
        super.onDestroy()
    }

    companion object {
        fun intent(context: Context): Intent = Intent(context, ClipActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
    }
}
