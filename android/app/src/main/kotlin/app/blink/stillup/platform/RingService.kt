package app.blink.stillup.platform

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.VibrationEffect
import app.blink.stillup.engine.OccState
import app.blink.stillup.engine.Occurrence

/** Plays the oldest ringing alarm until it is dismissed, snoozed or times out, then moves to the next one. */
class RingService : Service() {
    private val rt by lazy { NudgeRuntime.get(this) }
    private val handler = Handler(Looper.getMainLooper())
    private val timers = Handler(Looper.getMainLooper()) // Separate, so clearing them never drops a queued refresh.
    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null
    private var current: Long? = null

    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() { super.onCreate(); instance = this }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        refresh(startId)
        return START_STICKY // If the process is killed mid-ring, Android restarts us and state says what to ring.
    }

    private fun refresh(startId: Int = -1) {
        val o = rt.store.occurrences(OccState.RINGING).minByOrNull { it.changedAt }
        if (o == null) {
            // startForegroundService() demands a foreground call even if the alarm was dismissed meanwhile.
            if (startId != -1 && current == null) foreground(rt.notifier.idle())
            silence()
            instance = null // This instance is ending; the next alarm must start a new one.
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return
        }
        foreground(rt.notifier.ringing(o))
        if (o.id != current) ring(o)
    }

    private fun foreground(n: android.app.Notification) {
        when {
            Build.VERSION.SDK_INT >= 34 && Scheduler(this).canBeExact() ->
                startForeground(Notifier.RING_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED)
            Build.VERSION.SDK_INT >= 29 -> startForeground(Notifier.RING_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            else -> startForeground(Notifier.RING_ID, n)
        }
    }

    private fun ring(o: Occurrence) {
        silence()
        current = o.id
        val usage = AudioAttributes.USAGE_ALARM
        focus = rt.sounds.focus(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT, usage)
        player = rt.sounds.open(o.spec.sound, usage, loop = true)?.also { p ->
            // Quieter during a call, and otherwise rises to full volume over five seconds.
            val limit = if (rt.sounds.audio.mode == AudioManager.MODE_NORMAL) 1f else 0.2f
            for (step in 0..10) timers.postDelayed({
                if (player === p) Sounds.setVolume(p, o.spec.volume, limit * (0.3f + 0.07f * step))
            }, step * 500L)
            Sounds.setVolume(p, o.spec.volume, limit * 0.3f)
            p.start()
        }
        if (o.spec.vibrate) rt.sounds.vibrator().vibrate(
            VibrationEffect.createWaveform(longArrayOf(0, 500, 700), 0), rt.sounds.attributes(usage))
        timers.postDelayed({
            if (current == o.id) {
                rt.change { ringTimedOut(o.id) }
                rt.notifier.missedAlarm(o, "It rang for 10 minutes without an answer")
            }
        }, RING_LIMIT_MS)
    }

    private fun silence() {
        timers.removeCallbacksAndMessages(null)
        player?.release(); player = null
        focus?.let { rt.sounds.audio.abandonAudioFocusRequest(it) }; focus = null
        rt.sounds.vibrator().cancel()
        current = null
    }

    override fun onDestroy() { silence(); instance = null; super.onDestroy() }

    companion object {
        const val RING_LIMIT_MS = 10 * 60_000L
        @Volatile private var instance: RingService? = null

        /** An alarm already ringing only needs a refresh; Android may refuse a second background start. */
        fun start(context: Context) {
            val running = instance
            if (running != null) running.handler.post { running.refresh() }
            else context.startForegroundService(Intent(context, RingService::class.java))
        }
        fun stop() { instance?.let { s -> s.handler.post { s.refresh() } } }
    }
}
