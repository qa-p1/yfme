package io.github.qap1.yfme

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.res.AssetFileDescriptor
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/**
 * Files from other apps. Android lets yfme read them only as long as the page that got them is open, so they are opened at once and
 * stay open until they are copied. The copy is made in small pieces into `Inbox` in yfme's folder, and the core then moves it.
 */
object Incoming {
    private const val PIECE = 1 shl 20
    private val streams = setOf(Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE)
    private val open = ConcurrentHashMap<String, AssetFileDescriptor>()

    private fun inbox(context: Context) = File(context.filesDir, "Inbox")

    /** What an app shares, as `came` tells it. Null when there is nothing in it. */
    fun read(context: Context, intent: Intent): Map<String, Any?>? {
        val items = mutableListOf<Map<String, Any?>>()
        if (intent.action in streams) {
            for (uri in addresses(intent)) items.add(look(context, uri, intent.type) ?: continue)
        }
        val words = if (intent.action == Intent.ACTION_PROCESS_TEXT) {
            intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
        } else {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)
        }
        if (!words.isNullOrBlank()) items.add(mapOf("text" to words.toString()))
        if (items.isEmpty()) return null
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT) ?: intent.getStringExtra(Intent.EXTRA_TITLE)
        return mapOf("items" to items, "subject" to subject)
    }

    /** What was dropped into yfme's window. Its files are opened before this returns. */
    fun dropped(context: Context, clip: ClipData): Map<String, Any?>? {
        val items = mutableListOf<Map<String, Any?>>()
        for (i in 0 until clip.itemCount) {
            val item = clip.getItemAt(i)
            val uri = item.uri
            // Some apps write the name of a file beside it, and the file is what counts.
            val file = uri?.takeIf { it.scheme == "content" || it.scheme == "file" }?.let { look(context, it, null) }
            val words = item.text ?: uri?.takeIf { it.scheme == "http" || it.scheme == "https" }?.toString()
            if (file != null) items.add(file) else if (!words.isNullOrBlank()) items.add(mapOf("text" to words.toString()))
        }
        return if (items.isEmpty()) null else mapOf("items" to items)
    }

    private fun addresses(intent: Intent): List<Uri> {
        val out = LinkedHashSet<Uri>()
        val name = Intent.EXTRA_STREAM
        if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            val all = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(name, Uri::class.java)
            } else {
                @Suppress("DEPRECATION") intent.getParcelableArrayListExtra(name)
            }
            all?.filterNotNullTo(out)
        } else {
            val one = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(name, Uri::class.java)
            } else {
                @Suppress("DEPRECATION") intent.getParcelableExtra(name)
            }
            one?.let(out::add)
        }
        // Some apps put them only here.
        val clip = intent.clipData
        if (out.isEmpty() && clip != null) for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let(out::add)
        return out.toList()
    }

    /** Another app must not make yfme send its own files, so those are nothing that can be shared with it. */
    fun foreign(context: Context, uri: Uri): Boolean = when (uri.scheme) {
        "content" -> uri.authority?.substringAfter('@')?.startsWith(context.packageName) == false
        "file" -> outside(context, File(uri.path ?: ""))
        else -> false
    }

    private fun outside(context: Context, f: File): Boolean {
        val at = f.canonicalPath
        return !at.startsWith("/proc/") &&
            listOfNotNull(context.dataDirectory(), context.externalCacheDir?.parentFile).none { at.startsWith(it.canonicalPath) }
    }

    private fun Context.dataDirectory(): File = filesDir.parentFile ?: filesDir

    private fun look(context: Context, uri: Uri, type: String?): Map<String, Any?>? {
        if (!foreign(context, uri)) return null
        try {
            open.put("$uri", descriptor(context, uri))?.close()
        } catch (e: Exception) {
            // Then it is tried once more when the person keeps it, and says so there.
            Yfme.warn("a shared file cannot be opened", e)
        }
        val (name, size) = about(context, uri)
        val mime = context.contentResolver.getType(uri) ?: type.orEmpty()
        return mapOf(
            "uri" to "$uri",
            "name" to named(name, mime),
            "mime" to mime,
            "size" to (size ?: open["$uri"]?.length?.takeIf { it >= 0 }),
        )
    }

    private fun descriptor(context: Context, uri: Uri): AssetFileDescriptor {
        val r = context.contentResolver
        val out = try {
            r.openAssetFileDescriptor(uri, "r")
        } catch (e: IOException) {
            // A document that is made only when somebody reads it, as in Google's Docs.
            r.openTypedAssetFileDescriptor(uri, "*/*", null)
        } ?: throw Gone("no stream")
        // A path is a name that may lead somewhere else by now, as into yfme's own folder. What was opened tells the truth.
        if (uri.scheme == "file" && !outside(context, File("/proc/self/fd/${out.parcelFileDescriptor.fd}"))) {
            out.close()
            throw Gone("not from another app")
        }
        return out
    }

    /** Its name, and its size when the other app knows it. */
    fun about(context: Context, uri: Uri): Pair<String, Long?> {
        var name = uri.lastPathSegment.orEmpty().substringAfterLast('/')
        var size: Long? = null
        if (uri.scheme != "content") return name to File(uri.path ?: "").length().takeIf { it > 0 }
        try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use {
                if (it.moveToFirst()) {
                    val n = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val s = it.getColumnIndex(OpenableColumns.SIZE)
                    if (n >= 0 && !it.isNull(n)) name = it.getString(n)
                    if (s >= 0 && !it.isNull(s)) size = it.getLong(s)
                }
            }
        } catch (e: Exception) {
            Yfme.warn("a shared file has no name", e)
        }
        return name to size
    }

    /** One name, never a way to another folder, and with an ending that says what it is. */
    fun named(name: String, mime: String): String {
        val plain = name.map { if (it == '/' || it == '\\' || it.isISOControl()) '_' else it }.joinToString("").trim().trimStart('.').takeLast(120)
        val good = plain.ifEmpty { "file" }
        if (good.substringAfterLast('.', "").length in 1..8) return good
        val ending = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: return good
        return "$good.$ending"
    }

    /** Copies a file or a picked folder into the Inbox. Throws [Full]. [own] allows what yfme put on the clipboard itself. */
    fun copy(context: Context, uri: Uri, own: Boolean = false): Map<String, Any?> {
        if (!own && !foreign(context, uri)) throw Gone("not from another app")
        val dir = File(inbox(context), UUID.randomUUID().toString())
        try {
            if (!dir.mkdirs()) throw Full()
            if (DocumentsContract.isTreeUri(uri)) return folder(context, uri, dir)
            val from = open["$uri"] ?: descriptor(context, uri)
            val (name, size) = about(context, uri)
            val mime = context.contentResolver.getType(uri).orEmpty()
            val to = File(dir, named(name, mime))
            Busy.during(context, size ?: from.length) { pour(from, to) }
            open.remove("$uri")
            from.close()
            return mapOf("path" to to.path, "take" to true, "name" to to.name, "size" to to.length(), "mime" to mime)
        } catch (e: Exception) {
            dir.deleteRecursively()
            throw if (full(e)) Full() else e
        }
    }

    private fun full(e: Throwable): Boolean =
        generateSequence(e) { it.cause }.take(5).any { it is Full || it is ErrnoException && it.errno == OsConstants.ENOSPC }

    /** Never more than one piece in memory, whatever the size. */
    private fun pour(from: AssetFileDescriptor, to: File) {
        // It does not own the descriptor, so a second try can read it again.
        val read = FileInputStream(from.fileDescriptor)
        try {
            read.channel.position(from.startOffset)
        } catch (_: IOException) {
            // A stream from an app that makes it while it is read. It can be read only once.
        }
        var left = if (from.declaredLength >= 0) from.declaredLength else Long.MAX_VALUE
        if (left != Long.MAX_VALUE && left > (to.parentFile?.usableSpace ?: 0L)) throw Full()
        val piece = ByteArray(PIECE)
        FileOutputStream(to).use { out ->
            while (left > 0) {
                val n = read.read(piece, 0, minOf(left, PIECE.toLong()).toInt())
                if (n < 0) break
                out.write(piece, 0, n)
                left -= n
            }
            out.fd.sync()
        }
        if (left in 1 until Long.MAX_VALUE) throw IOException("it ended early")
    }

    private class Entry(val id: String, val name: String, val folder: Boolean)

    private fun inside(context: Context, tree: Uri, id: String): List<Entry> {
        val out = mutableListOf<Entry>()
        val what = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        context.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, id), what, null, null, null)?.use {
            while (it.moveToNext()) {
                val mime = it.getString(2).orEmpty()
                out.add(Entry(it.getString(0), it.getString(1).orEmpty(), mime == DocumentsContract.Document.MIME_TYPE_DIR))
            }
        }
        return out
    }

    /** All of a picked folder, as it is. */
    private fun folder(context: Context, tree: Uri, dir: File): Map<String, Any?> {
        val top = DocumentsContract.getTreeDocumentId(tree)
        val name = plain(about(context, DocumentsContract.buildDocumentUriUsingTree(tree, top)).first.substringAfterLast(':'))
        val root = File(dir, name)
        val todo = ArrayDeque(listOf(top to root))
        var bytes = 0L
        // Some providers list a folder inside itself.
        val seen = hashSetOf(top)
        Busy.during(context, Long.MAX_VALUE) {
            while (todo.isNotEmpty()) {
                val (id, to) = todo.removeFirst()
                if (!to.isDirectory && !to.mkdirs()) throw Full()
                for (e in inside(context, tree, id)) {
                    val at = free(File(to, plain(e.name)))
                    if (e.folder) {
                        if (seen.add(e.id)) todo.add(e.id to at)
                    } else {
                        descriptor(context, DocumentsContract.buildDocumentUriUsingTree(tree, e.id)).use { pour(it, at) }
                        bytes += at.length()
                    }
                }
            }
        }
        return mapOf("path" to root.path, "take" to true, "folder" to true, "name" to name, "size" to bytes)
    }

    /** Inside a folder names stay as they are, also those that begin with a dot. */
    private fun plain(name: String): String {
        val s = name.map { if (it == '/' || it == '\u0000') '_' else it }.joinToString("").takeLast(200)
        return if (s.isEmpty() || s == "." || s == "..") "folder" else s
    }

    private fun free(f: File): File {
        if (!f.exists()) return f
        val (name, ending) = f.nameWithoutExtension to f.extension.let { if (it.isEmpty()) "" else ".$it" }
        return generateSequence(2) { it + 1 }.map { File(f.parentFile, "$name ($it)$ending") }.first { !it.exists() }
    }

    /** The core is done with it. Only what [copy] made can go this way. */
    fun remove(context: Context, f: File) {
        val box = inbox(context).canonicalFile
        val at = f.canonicalFile
        val dir = generateSequence(at) { it.parentFile }.firstOrNull { it.parentFile == box } ?: return
        dir.deleteRecursively()
    }

    /** Nothing was kept, so nothing stays open. */
    fun forget() {
        for (k in open.keys.toList()) {
            try {
                open.remove(k)?.close()
            } catch (_: IOException) {
                // It is gone already, which is what was wanted.
            }
        }
    }

    /** What a yfme that was ended in the middle left behind. A week, because the core may still have to take it. */
    fun tidy(context: Context) {
        val old = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(7)
        inbox(context).listFiles()?.filter { it.lastModified() < old }?.forEach { it.deleteRecursively() }
    }
}
