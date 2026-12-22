package app.blink.stillup.platform

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import app.blink.stillup.engine.*
import org.json.JSONObject
import java.time.ZoneId
import java.util.concurrent.CopyOnWriteArraySet

class SystemClockSource(private val context: Context) : Clock {
    override val now get() = System.currentTimeMillis()
    override val elapsed get() = SystemClock.elapsedRealtime()
    override val boot get() = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, 0)
    override val zone: ZoneId get() = ZoneId.systemDefault()
}

/** Connects the engine to Android. Works with no activity and no Flutter engine alive. */
class NudgeRuntime private constructor(val context: Context) {
    // Device-protected storage, so alarms still ring after a reboot before the phone is unlocked.
    val store = Store(context.createDeviceProtectedStorageContext())
    val engine = Engine(store, SystemClockSource(context))
    val notifier = Notifier(context)
    val sounds = Sounds(context)
    private val scheduler = Scheduler(context)
    private val main = Handler(Looper.getMainLooper())
    val listeners = CopyOnWriteArraySet<() -> Unit>()

    /** Applies a change, then brings alarms, notifications and ringing in line with the stored state. */
    fun <T> change(block: Engine.() -> T): T {
        // Settle anything already due first, so an edit cannot swallow a trigger that is due now.
        sync()
        try { return engine.block() } finally { sync() }
    }

    /**
     * The single entry point for every wake-up. [onSoundsDone] runs once nudge sounds have finished, so
     * a receiver can keep the process alive until then.
     */
    @Synchronized
    fun sync(clockChanged: Boolean = false, restore: Boolean = false, onSoundsDone: () -> Unit = {}) {
        var fired = emptyList<Session>()
        try {
            val result = engine.tick(clockChanged)
            fired = result.fired
            result.skipped.forEach { notifier.missedAlarm(it, "Your phone was off or the app was stopped") }
        } catch (e: Exception) {
            Log.e(TAG, "tick failed", e)
        } finally {
            // Always re-arm, even after a failure: an unarmed app would stay silent forever.
            scheduler.arm(engine.nextWake())
        }
        val pending = store.pending()
        notifier.cancelResolvedNudges(pending.map { it.id })
        val new = fired.map { it.id }.toSet()
        pending.filter { restore || it.id in new }.forEach { notifier.nudge(it) }
        syncRinging()
        val nudges = fired.mapNotNull { store.nudge(it.nudgeId) }
        if (nudges.isEmpty()) onSoundsDone() else sounds.playNudges(nudges, prefs().optBoolean("nudgeOnSilent", true), onSoundsDone)
        main.post { listeners.forEach { it() } }
    }

    private fun syncRinging() {
        val ringing = store.occurrences(OccState.RINGING)
        if (ringing.isEmpty()) {
            RingService.stop()
            notifier.cancelFallbackAlarm()
        } else try {
            RingService.start(context)
        } catch (e: Exception) {
            // Android refused a background start. A full-screen alarm notification still makes noise.
            Log.e(TAG, "ring service refused", e)
            notifier.fallbackAlarm(ringing.first())
        }
    }

    fun accept(sessionId: Long): SessionState? {
        val before = store.session(sessionId)?.state
        val after = change { accept(sessionId) }
        if (before == SessionState.PENDING && after != null) {
            val next = store.occurrencesOf(sessionId).firstOrNull { it.state == OccState.SCHEDULED }
            notifier.outcome(after, next)
        }
        return after
    }

    fun prefs(): JSONObject = store.setting("prefs")?.let(::JSONObject) ?: JSONObject()

    companion object {
        const val TAG = "Blink"
        @Volatile private var instance: NudgeRuntime? = null
        fun get(context: Context): NudgeRuntime = instance ?: synchronized(this) {
            instance ?: NudgeRuntime(context.applicationContext).also { instance = it }
        }

        /** Lets tests start each case with a clean process state. */
        internal fun reset() { instance?.store?.close(); instance = null }
    }
}
