package io.github.qap1.yfme

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.File
import java.util.concurrent.TimeUnit

/** Hands a file on the clipboard to the app that pastes it. */
class ClipFiles : FileProvider(R.xml.files)

/** The phone's clipboard. */
object Clip {
    /** The name of what yfme put there itself, so that it never takes it in again. */
    private const val OWN = "yfme"
    private const val MOST = 50L * 1024 * 1024

    sealed interface Found {
        data object Nothing : Found
        data object Own : Found
        data object Secret : Found
        data object Large : Found
        class Copy(val about: Map<String, Any?>) : Found
    }

    private fun board(context: Context) = context.getSystemService(ClipboardManager::class.java)

    /** Android lets any app write there, also from behind. False when the phone did not take it. */
    fun put(context: Context, copy: Map<*, *>): Boolean {
        val text = copy["text"] as? String ?: ""
        val html = copy["html"] as? String ?: ""
        val picture = copy["picture"] as? String
        val files = (copy["files"] as? List<*>)?.filterIsInstance<String>().orEmpty()
        val clip = try {
            when {
                picture != null || files.isNotEmpty() -> of(context, picture?.let(::listOf) ?: files) ?: return false
                html.isNotEmpty() && text.isNotEmpty() -> ClipData.newHtmlText(OWN, text, html)
                text.isNotEmpty() -> ClipData.newPlainText(OWN, text)
                else -> return false
            }
        } catch (e: IllegalArgumentException) {
            Yfme.warn("a file that cannot be handed on", e)
            return false
        }
        return try {
            board(context).setPrimaryClip(clip)
            true
        } catch (e: Exception) {
            // More than a megabyte of text does not go through.
            Yfme.warn("the clipboard did not take it", e)
            false
        }
    }

    /** The files as something another app can be handed. Null when none of them is there. */
    fun of(context: Context, paths: List<String>): ClipData? {
        val there = paths.map(::File).filter { it.isFile }
        if (there.isEmpty()) return null
        val uris = there.map { FileProvider.getUriForFile(context, "${context.packageName}.files", it) }
        val kinds = there.map { mimeOf(it.name) }.distinct().toTypedArray()
        val out = ClipData(ClipDescription(OWN, kinds), ClipData.Item(uris.first()))
        for (u in uris.drop(1)) out.addItem(ClipData.Item(u))
        return out
    }

    /** Opens a file in the app that the person has for it: `done`, `gone` or `no_app`. */
    fun view(context: Context, path: String): String {
        val f = File(path)
        if (!f.isFile) return "gone"
        return try {
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", f)
            context.startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, mimeOf(f.name))
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            "done"
        } catch (e: Exception) {
            Yfme.warn("no app for a file", e)
            "no_app"
        }
    }

    private fun mimeOf(name: String) =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"

    /** Whether yfme put there what is there now. */
    fun own(context: Context): Boolean = try {
        board(context).primaryClipDescription?.label == OWN
    } catch (_: Exception) {
        false
    }

    /**
     * What is on it. Android gives it only to the app in front and to the keyboard in use, and nothing to all others. Files are
     * copied, so not on the main thread. Throws what copying throws. With [own] also what yfme put there itself: for "Paste".
     */
    fun read(context: Context, own: Boolean = false): Found {
        val clip = board(context).primaryClip ?: return Found.Nothing
        val about = clip.description
        if (about.label == OWN && !own) return Found.Own
        // `EXTRA_IS_SENSITIVE`, which password apps also set before Android 13 knew it.
        if (about.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) return Found.Secret
        val items = (0 until clip.itemCount).map(clip::getItemAt)
        val text = items.mapNotNull { it.text?.toString() }.filter { it.isNotEmpty() }.joinToString("\n")
        val html = items.firstNotNullOfOrNull { it.htmlText }.orEmpty()
        val uris = items.mapNotNull { it.uri }.filter { Incoming.foreign(context, it) || own && it.authority == "${context.packageName}.files" }
        if (uris.isEmpty()) {
            // A copied address is a link.
            val link = items.firstNotNullOfOrNull { i -> i.uri?.takeIf { it.scheme == "http" || it.scheme == "https" }?.toString() }
            val words = text.ifEmpty { link.orEmpty() }
            return if (words.isBlank()) Found.Nothing else Found.Copy(mapOf("text" to words, "html" to html))
        }
        return files(context, uris, own)
    }

    private fun files(context: Context, uris: List<Uri>, own: Boolean): Found {
        val box = File(context.filesDir, "Inbox")
        // The core has taken what lies there longer than this.
        val old = System.currentTimeMillis() - TimeUnit.HOURS.toMillis(2)
        box.listFiles { f -> f.name.startsWith("clip-") && f.lastModified() < old }?.forEach { it.deleteRecursively() }
        val paths = mutableListOf<String>()
        for (uri in uris) {
            if ((Incoming.about(context, uri).second ?: 0) > MOST) return Found.Large
            val from = File(Incoming.copy(context, uri, own)["path"] as String)
            // Kept under a name of its own kind, because the core copies these and does not move them.
            val dir = File(box, "clip-${from.parentFile?.name}")
            from.parentFile?.renameTo(dir)
            val at = File(dir, from.name)
            if (at.length() > MOST) {
                dir.deleteRecursively()
                return Found.Large
            }
            paths.add(at.path)
        }
        val one = paths.singleOrNull()
        if (one != null && one.endsWith(".png", ignoreCase = true)) return Found.Copy(mapOf("picture" to one))
        return Found.Copy(mapOf("files" to paths))
    }
}
