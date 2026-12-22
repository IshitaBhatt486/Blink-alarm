package app.blink.stillup.platform

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

private val worker = Executors.newSingleThreadExecutor()

/** Runs [work] off the main thread and holds the CPU until it calls `done` (or ten seconds pass). */
private fun BroadcastReceiver.async(context: Context, work: (NudgeRuntime, done: () -> Unit) -> Unit) {
    val pending = goAsync()
    val lock = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "blink:receiver").apply { setReferenceCounted(false); acquire(10_000) }
    val finished = AtomicBoolean()
    val done = {
        if (finished.compareAndSet(false, true)) {
            if (lock.isHeld) lock.release()
            pending?.finish()
        }
    }
    worker.execute {
        try { work(NudgeRuntime.get(context), done) } catch (e: Exception) {
            android.util.Log.e(NudgeRuntime.TAG, "receiver failed", e)
            done()
        }
    }
}

/** Fired by AlarmManager for due nudges, deadlines and alarms. */
class TickReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = async(context) { rt, done -> rt.sync(onSoundsDone = done) }
}

/** Reboots, app updates, clock changes and exact-alarm permission changes all clear or invalidate alarms. */
class SystemEventReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val clock = intent.action == Intent.ACTION_TIME_CHANGED || intent.action == Intent.ACTION_TIMEZONE_CHANGED
        val restore = intent.action == Intent.ACTION_LOCKED_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED
        async(context) { rt, done -> rt.sync(clockChanged = clock, restore = restore, onSoundsDone = done) }
    }
}

/** Notification buttons. */
class ActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.data?.lastPathSegment?.toLongOrNull() ?: return
        async(context) { rt, done ->
            when (intent.action) {
                AWAKE -> rt.accept(id)
                DISMISS -> rt.change { dismiss(id) }
                SNOOZE -> rt.change { snooze(id) }
            }
            done()
        }
    }
    companion object {
        const val AWAKE = "app.blink.AWAKE"
        const val DISMISS = "app.blink.DISMISS"
        const val SNOOZE = "app.blink.SNOOZE"
    }
}
