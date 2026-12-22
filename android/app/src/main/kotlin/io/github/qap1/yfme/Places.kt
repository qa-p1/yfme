package io.github.qap1.yfme

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Reminders at a place, watched by Android itself, so that they ring while yfme sleeps. Only where the places are is written down, for
 * after a restart of the phone, and that goes with the reminder.
 */
object Places {
    private const val KEPT = "places"

    /** All places that are to be watched. The ones from before go. False when Android does not watch them. */
    fun set(context: Context, all: List<Map<*, *>>): Boolean {
        clear(context)
        val list = JSONArray()
        for (p in all) {
            list.put(
                JSONObject()
                    .put("thing", p["thing"] as? String ?: continue)
                    .put("lat", (p["lat"] as? Number ?: continue).toDouble())
                    .put("lon", (p["lon"] as? Number ?: continue).toDouble())
                    .put("metres", (p["metres"] as? Number ?: 150).toInt()),
            )
        }
        val kept = Yfme.kept(context).edit()
        if (list.length() == 0) kept.remove(KEPT) else kept.putString(KEPT, "$list")
        kept.apply()
        return watch(context, list)
    }

    fun again(context: Context) {
        watch(context, read(context))
    }

    private fun read(context: Context): JSONArray = try {
        JSONArray(Yfme.kept(context).getString(KEPT, null) ?: "[]")
    } catch (_: JSONException) {
        JSONArray()
    }

    private fun clear(context: Context) {
        val old = read(context)
        val m = context.getSystemService(LocationManager::class.java)
        for (i in 0 until old.length()) {
            val told = told(context, old.optJSONObject(i)?.optString("thing").orEmpty())
            try {
                m.removeProximityAlert(told)
            } catch (e: SecurityException) {
                Yfme.warn("a place", e)
            }
            told.cancel()
        }
    }

    @SuppressLint("MissingPermission") // It is looked at first, and may be taken away at any moment.
    private fun watch(context: Context, all: JSONArray): Boolean {
        if (all.length() == 0) return true
        if (!Asking.may(context, Manifest.permission.ACCESS_FINE_LOCATION)) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !Asking.may(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION)) return false
        val m = context.getSystemService(LocationManager::class.java)
        return try {
            for (i in 0 until all.length()) {
                val p = all.optJSONObject(i) ?: continue
                m.addProximityAlert(
                    p.optDouble("lat"),
                    p.optDouble("lon"),
                    p.optInt("metres").coerceAtLeast(50).toFloat(),
                    -1,
                    told(context, p.optString("thing")),
                )
            }
            true
        } catch (e: Exception) {
            Yfme.warn("places", e)
            false
        }
    }

    private fun told(context: Context, thing: String): PendingIntent = PendingIntent.getBroadcast(
        context,
        0,
        // The address makes each place one of its own.
        Intent(context, PlacesReceiver::class.java).setData(Uri.fromParts("place", thing, null)),
        // Android writes into it whether somebody came or went.
        PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0,
    )
}

class PlacesReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val thing = intent.data?.schemeSpecificPart ?: return
        if (!intent.hasExtra(LocationManager.KEY_PROXIMITY_ENTERING)) return
        val inside = intent.getBooleanExtra(LocationManager.KEY_PROXIMITY_ENTERING, false)
        Yfme.tell(context, "place", mapOf("thing" to thing, "inside" to inside))
        val wait = goAsync()
        Yfme.main.postDelayed(wait::finish, 9000)
    }
}
