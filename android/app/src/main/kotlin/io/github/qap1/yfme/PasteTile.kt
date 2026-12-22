package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/** "Paste to all devices" in the top panel: sends what was copied. */
class PasteTile : TileService() {
    override fun onTileAdded() = keep(true)

    override fun onTileRemoved() = keep(false)

    private fun keep(here: Boolean) = Yfme.kept(this).edit().putBoolean(IN, here).apply()

    override fun onStartListening() {
        val t = qsTile ?: return
        // It has no "on". This is the look of a tile that can be tapped.
        t.state = Tile.STATE_INACTIVE
        t.label = getString(R.string.tile_name)
        t.icon = Icon.createWithResource(this, R.drawable.ph_clipboard)
        t.updateTile()
        // It was there before yfme was asked.
        keep(true)
    }

    override fun onClick() {
        // What was copied is nobody's business on a locked phone.
        if (isLocked) unlockAndRun(::read) else read()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated") // The other one is new in Android 14.
    private fun read() {
        val i = ClipActivity.intent(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 2, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        } else {
            @Suppress("DEPRECATION") startActivityAndCollapse(i)
        }
    }

    companion object {
        /** Whether it lies in the panel, as far as Android told. */
        const val IN = "tile_in"
    }
}
