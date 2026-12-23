package app.blink.stillup.platform

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import org.json.JSONObject

/** Reports what Android currently allows, and opens the screen that changes each item. */
class Diagnostics(private val context: Context) {
    fun read(): JSONObject {
        val nm = context.getSystemService(NotificationManager::class.java)
        val audio = context.getSystemService(AudioManager::class.java)
        fun channelOn(id: String) = nm.getNotificationChannel(id)?.importance != NotificationManager.IMPORTANCE_NONE
        return JSONObject()
            .put("platform", "android")
            .put("notifications", nm.areNotificationsEnabled())
            .put("channels", channelOn(Notifier.NUDGES) && channelOn(Notifier.ALARMS))
            .put("exactAlarms", Scheduler(context).canBeExact())
            .put("fullScreen", Build.VERSION.SDK_INT < 34 || nm.canUseFullScreenIntent())
            .put("battery", context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName))
            .put("backgroundRestricted", Build.VERSION.SDK_INT >= 28 &&
                context.getSystemService(ActivityManager::class.java).isBackgroundRestricted)
            .put("alarmVolume", 100 * audio.getStreamVolume(AudioManager.STREAM_ALARM) / audio.getStreamMaxVolume(AudioManager.STREAM_ALARM))
            .put("dnd", when (nm.currentInterruptionFilter) {
                NotificationManager.INTERRUPTION_FILTER_NONE -> "none"
                NotificationManager.INTERRUPTION_FILTER_ALARMS -> "alarms"
                NotificationManager.INTERRUPTION_FILTER_PRIORITY -> "priority"
                else -> "off"
            })
            .put("maker", Build.MANUFACTURER)
    }

    @SuppressLint("BatteryLife") // Alarm apps are an accepted use of this request.
    fun open(activity: Activity, what: String) {
        val pkg = Uri.parse("package:${context.packageName}")
        if (what == "notifications" && Build.VERSION.SDK_INT >= 33 && !NudgeRuntime.get(context).notifier.manager.areNotificationsEnabled()) {
            val asked = NudgeRuntime.get(context).store.setting("askedNotifications") != null
            if (!asked || activity.shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) {
                NudgeRuntime.get(context).store.setSetting("askedNotifications", "1")
                activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
                return
            }
        }
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg)
        val intent = when (what) {
            "notifications", "channels" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            "exactAlarms" -> if (Build.VERSION.SDK_INT >= 31) Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg) else details
            "fullScreen" -> if (Build.VERSION.SDK_INT >= 34) Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pkg) else details
            "battery" -> Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg)
            "dnd" -> Intent("android.settings.ZEN_MODE_SETTINGS")
            "alarmVolume" -> Intent(Settings.ACTION_SOUND_SETTINGS)
            else -> details
        }
        try { activity.startActivity(intent) } catch (_: Exception) { activity.startActivity(details) }
    }
}
