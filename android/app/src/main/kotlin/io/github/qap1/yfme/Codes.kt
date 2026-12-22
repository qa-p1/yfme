package io.github.qap1.yfme

/**
 * Finds a one-time code in a text message: 4 to 8 digits near a word like "code". Prices, dates and telephone numbers are not. The
 * same as `code` in `rust/core/src/facts.rs`, which cannot be asked before yfme runs. `test/system/codes_test.dart` sees to it
 * that both know the same words.
 */
object Codes {
    private val CODE = listOf(
        "code", "otp", "passcode", "verification", "pin", "one-time", "password", "bestätigungscode", "sicherheitscode",
        "prüfcode", "einmalcode", "tan", "código", "codigo", "clave", "verificación", "vérification", "verificação", "codice",
        "verifica", "kod", "kodu", "код", "пароль", "कोड", "ओटीपी", "验证码", "驗證碼", "認証コード", "確認コード", "인증번호", "코드", "رمز", "كود",
    )
    private val NOT_CODE = listOf(
        "€", "\$", "£", "₹", "rs", "inr", "eur", "usd", "gbp", "km", "kg", "am", "pm", "uhr", "%",
    )

    private const val MOST = 1000

    fun find(text: String): String? {
        if (text.toByteArray().size > MOST) return null
        val low = text.lowercase()
        // Distances count in bytes, as in Rust, where a letter of Hindi is three.
        val at = IntArray(low.length + 1)
        for (i in low.indices) {
            val c = low[i]
            at[i + 1] = at[i] + if (c.code < 0x80) 1 else if (c.code < 0x800 || c.isSurrogate()) 2 else 3
        }
        val spots = CODE.flatMap { word -> places(low, word) }.map { at[it] }
        if (spots.isEmpty()) return null
        val found = mutableListOf<Pair<Int, String>>()
        var i = 0
        while (i < low.length) {
            if (!digit(low, i)) {
                i++
                continue
            }
            val from = i
            // `G-123456`, `123 456` and `123-456` are one code.
            while (i < low.length && (digit(low, i) || joins(low, from, i))) i++
            val digits = low.substring(from, i).filter { it in '0'..'9' }
            if (bad(low.substring(maxOf(0, from - 4), from), digits, low.substring(i, minOf(low.length, i + 5)))) continue
            val far = spots.minOf { kotlin.math.abs(it - at[from]) }
            // A year is a code only right behind the word.
            val year = digits.length == 4 && (digits.startsWith("19") || digits.startsWith("20"))
            if (far <= if (year) 14 else 80) found.add(far to digits)
        }
        return found.minWithOrNull(compareBy({ it.first }, { it.second }))?.second
    }

    private fun digit(s: String, i: Int) = i in s.indices && s[i] in '0'..'9'

    private fun joins(s: String, from: Int, i: Int) =
        (s[i] == ' ' || s[i] == '-') && i - from == 3 && (1..3).all { digit(s, i + it) } && !digit(s, i + 4)

    /** Where a word stands. Words of Latin letters must stand alone; other scripts put no spaces. */
    private fun places(s: String, word: String): List<Int> {
        val ascii = word.all { it.code < 0x80 }
        val out = mutableListOf<Int>()
        var i = s.indexOf(word)
        while (i >= 0) {
            val before = s.getOrNull(i - 1)
            val after = s.getOrNull(i + word.length)
            if (!ascii || before?.isLetterOrDigit() != true && after?.isLetterOrDigit() != true) out.add(i)
            i = s.indexOf(word, i + word.length)
        }
        return out
    }

    private fun bad(before: String, digits: String, after: String): Boolean {
        fun glued(c: Char?) = c != null && (c.isLetterOrDigit() || c in "/:*+#@_")
        fun part(c: Char) = after.firstOrNull() == c && digit(after, 1)
        val left = before.trimEnd()
        val next = after.trimStart().split(Regex("[\\s.]")).first()
        return digits.length !in 4..8 ||
            glued(before.lastOrNull()) && !before.endsWith(": ") ||
            glued(after.firstOrNull()) ||
            part('.') || part(',') || part('-') ||
            before.endsWith(".") && digit(before, before.length - 2) ||
            before.endsWith("+") ||
            left.endsWith("**") ||
            NOT_CODE.any { n ->
                val ascii = n.all { it.code < 0x80 }
                next == n || left.endsWith(n) && (!ascii || n.length < 2 || left.length == n.length)
            }
    }
}
