package io.github.qap1.yfme

import android.content.Context
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException

/** One line of the keyboard's list. */
class CopyLine(
    val id: String,
    /** What is shown. */
    val title: String,
    /** What is pasted. */
    val text: String,
    val by: String,
    val at: Long,
    val pinned: Boolean,
    /** The file holds only the beginning of a long text. */
    val cut: Boolean,
)

/**
 * What the keyboard shows, read from two small files. The core writes `copies.json` (`keyboard_file` in `rust/core/src/clip/mod.rs`)
 * and `lib/system/keyboard.dart` writes `reels.json`. Hidden things and secrets are in neither.
 */
object Copies {
    /** As in the core: a longer text is only begun there. */
    private const val CUT = 4000

    fun last(context: Context): List<CopyLine> = read(context, "copies.json") { j ->
        val text = j.optString("text")
        CopyLine(
            id = j.optString("id"),
            title = text.trim().replace(Regex("\\s+"), " ").take(120),
            text = text,
            by = j.optString("by"),
            at = j.optLong("at"),
            pinned = j.optBoolean("pinned"),
            cut = j.optBoolean("more") || text.codePointCount(0, text.length) >= CUT,
        )
    }

    fun reels(context: Context): List<CopyLine> = read(context, "reels.json") { j ->
        CopyLine(j.optString("id"), j.optString("title"), j.optString("url"), j.optString("by"), j.optLong("at"), pinned = false, cut = false)
    }

    private fun read(context: Context, name: String, of: (JSONObject) -> CopyLine): List<CopyLine> = try {
        val all = JSONArray(File(context.filesDir, "keyboard/$name").readText())
        (0 until all.length()).mapNotNull { all.optJSONObject(it) }.map(of).filter { it.text.isNotEmpty() }
    } catch (_: IOException) {
        // Nothing was copied yet.
        emptyList()
    } catch (_: JSONException) {
        emptyList()
    }
}
