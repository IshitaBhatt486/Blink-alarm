package app.blink.stillup.platform

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import app.blink.stillup.MainActivity
import app.blink.stillup.engine.Wake

/**
 * Keeps at most two system alarms: the next wall-clock event and the next response deadline.
 * Each wake-up processes everything due and arms again, so no stale system alarm can outlive an edit.
 */
class Scheduler(private val context: Context) {
    private val alarms = context.getSystemService(AlarmManager::class.java)

    fun canBeExact() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()

    fun arm(wake: Wake) {
        val wall = tick("wall")
        val deadline = tick("deadline")
        val exact = canBeExact()
        if (wake.wallAt == null) alarms.cancel(wall)
        else if (exact) {
            val show = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
            // The one alarm type that is exempt from Doze throttling.
            alarms.setAlarmClock(AlarmManager.AlarmClockInfo(wake.wallAt, show), wall)
        } else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, wake.wallAt, wall)

        if (wake.deadlineElapsed == null) alarms.cancel(deadline)
        else if (exact) alarms.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, wake.deadlineElapsed, deadline)
        else alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, wake.deadlineElapsed, deadline)
    }

    private fun tick(kind: String) = PendingIntent.getBroadcast(
        context, 0, Intent(context, TickReceiver::class.java).setAction("app.blink.TICK.$kind"),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )
}
