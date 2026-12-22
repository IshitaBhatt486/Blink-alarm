package app.blink.stillup.platform

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.text.format.DateFormat
import app.blink.stillup.MainActivity
import app.blink.stillup.R
import app.blink.stillup.engine.*
import java.util.Date

/** Builds every notification. Channels are silent because the app plays sounds itself, at each item's volume. */
class Notifier(private val context: Context) {
    val manager: NotificationManager = context.getSystemService(NotificationManager::class.java)

    init {
        fun channel(id: String, name: String, about: String, importance: Int, build: NotificationChannel.() -> Unit = { setSound(null, null) }) =
            manager.createNotificationChannel(NotificationChannel(id, name, importance).apply {
                description = about
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                build()
            })
        channel(NUDGES, "Nudges", "Asks whether you're awake", NotificationManager.IMPORTANCE_HIGH)
        channel(ALARMS, "Ringing alarms", "Shown while an alarm rings", NotificationManager.IMPORTANCE_HIGH)
        channel(UPDATES, "Updates", "What happened after a nudge, and missed alarms", NotificationManager.IMPORTANCE_LOW)
        channel(FALLBACK, "Backup alarms", "Used only if Android blocks the normal alarm", NotificationManager.IMPORTANCE_HIGH) {
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
        }
    }

    private fun builder(channel: String) = Notification.Builder(context, channel)
        .setSmallIcon(R.drawable.ic_eyes).setVisibility(Notification.VISIBILITY_PUBLIC)

    private fun openApp() = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)

    private fun action(label: String, action: String, id: Long): Notification.Action {
        val intent = Intent(context, ActionReceiver::class.java).setAction(action).setData(Uri.parse("blink://item/$id"))
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        return Notification.Action.Builder(null, label, PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)).build()
    }

    private fun time(at: Long) = DateFormat.getTimeFormat(context).format(Date(at))

    fun nudge(s: Session) {
        val left = s.deadlineElapsed - android.os.SystemClock.elapsedRealtime()
        if (left <= 0) return
        manager.notify(NUDGE_TAG, s.id.toInt(), builder(NUDGES)
            .setContentTitle("Still awake?").setContentText("${s.name} · reply by ${time(System.currentTimeMillis() + left)}")
            .setCategory(Notification.CATEGORY_REMINDER).setContentIntent(openApp())
            .addAction(action("I'm awake", ActionReceiver.AWAKE, s.id)).setTimeoutAfter(left).build())
    }

    fun cancelResolvedNudges(pending: List<Long>) = manager.activeNotifications
        .filter { it.tag == NUDGE_TAG && it.id.toLong() !in pending }.forEach { manager.cancel(it.tag, it.id) }

    fun outcome(state: SessionState, next: Occurrence?) {
        val title = if (state == SessionState.ACCEPTED) "Got it, you're awake" else "That reply came too late"
        val text = next?.let { "Next alarm: ${time(it.fireAt)}" } ?: "No alarms are switched on for this"
        manager.notify("outcome", 1, builder(UPDATES).setContentTitle(title).setContentText(text)
            .setContentIntent(openApp()).setAutoCancel(true).setTimeoutAfter(8_000).build())
    }

    fun ringing(o: Occurrence): Notification {
        val screen = PendingIntent.getActivity(context, 1, Intent(context, RingActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
        return builder(ALARMS).setContentTitle(o.spec.label.ifBlank { "Alarm" }).setContentText(time(System.currentTimeMillis()))
            .setCategory(Notification.CATEGORY_ALARM).setOngoing(true).setContentIntent(screen).setFullScreenIntent(screen, true)
            .apply { if (o.spec.snooze) addAction(action("Snooze", ActionReceiver.SNOOZE, o.id)) }
            .addAction(action("Dismiss", ActionReceiver.DISMISS, o.id)).build()
    }

    /** Shown for an instant when the service starts after its alarm was already dismissed. */
    fun idle(): Notification = builder(UPDATES).setContentTitle("Alarm dismissed").build()

    fun fallbackAlarm(o: Occurrence) {
        val n = Notification.Builder.recoverBuilder(context, ringing(o)).setChannelId(FALLBACK).build()
        n.flags = n.flags or Notification.FLAG_INSISTENT
        manager.notify("fallback", 1, n)
    }
    fun cancelFallbackAlarm() = manager.cancel("fallback", 1)

    fun missedAlarm(o: Occurrence, why: String) = manager.notify("missed", o.id.toInt(), builder(UPDATES)
        .setContentTitle("Missed alarm: ${o.spec.label.ifBlank { "Alarm" }}, ${time(o.fireAt)}").setContentText(why)
        .setContentIntent(openApp()).setAutoCancel(true).build())

    companion object {
        const val NUDGES = "nudges"; const val ALARMS = "alarms"; const val UPDATES = "updates"; const val FALLBACK = "alarm_fallback"
        const val NUDGE_TAG = "nudge"; const val RING_ID = 1001
    }
}
