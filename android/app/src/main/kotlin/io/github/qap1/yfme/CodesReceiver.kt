package io.github.qap1.yfme

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/**
 * Text messages, while "One-time codes to my PC" is on. Only a code goes on from here, and nothing of a message is kept or written
 * down anywhere.
 */
class CodesReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        // A long message comes in several parts.
        val text = Telephony.Sms.Intents.getMessagesFromIntent(intent)?.joinToString("") { it?.messageBody.orEmpty() }.orEmpty()
        val code = Codes.find(text) ?: return
        Yfme.tell(context, "code", mapOf("code" to code))
        // When yfme does not run it needs a moment to start and to reach the computer.
        val wait = goAsync()
        Yfme.main.postDelayed(wait::finish, 9000)
    }
}
