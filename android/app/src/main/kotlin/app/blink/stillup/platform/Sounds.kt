package app.blink.stillup.platform

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import app.blink.stillup.engine.Nudge

/**
 * Sound ids are "builtin:<file>" for bundled sounds or "uri:<title>|<uri>" for ones picked on the phone.
 * Volume is a percentage of the phone's own alarm (or notification) volume.
 */
class Sounds(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    val audio: AudioManager = context.getSystemService(AudioManager::class.java)
    private var preview: MediaPlayer? = null

    fun open(sound: String, usage: Int, loop: Boolean): MediaPlayer? {
        // A picked sound can be deleted, or unreadable before the first unlock; never let that silence an alarm.
        for (candidate in listOf(sound, "builtin:sunrise")) {
            val player = MediaPlayer()
            try {
                player.setAudioAttributes(AudioAttributes.Builder().setUsage(usage).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                if (candidate.startsWith("uri:")) player.setDataSource(context, Uri.parse(candidate.substringAfter('|')))
                else context.assets.openFd("flutter_assets/assets/sounds/${candidate.substringAfter(':')}.wav")
                    .use { player.setDataSource(it.fileDescriptor, it.startOffset, it.length) }
                player.isLooping = loop
                player.setWakeMode(context, PowerManager.PARTIAL_WAKE_LOCK)
                player.prepare()
                return player
            } catch (e: Exception) {
                Log.w(NudgeRuntime.TAG, "cannot play $candidate", e)
                player.release()
            }
        }
        return null
    }

    /** Plays each nudge's sound once, one after another, then calls [done]. */
    fun playNudges(nudges: List<Nudge>, onSilent: Boolean, done: () -> Unit) {
        main.post { playNext(ArrayDeque(nudges), if (onSilent) AudioAttributes.USAGE_ALARM else AudioAttributes.USAGE_NOTIFICATION, done) }
    }

    private fun playNext(queue: ArrayDeque<Nudge>, usage: Int, done: () -> Unit) {
        val n = queue.removeFirstOrNull() ?: return done()
        if (n.vibrate) vibrator().vibrate(VibrationEffect.createOneShot(180, 90), attributes(usage))
        val player = open(n.sound, usage, loop = false) ?: return playNext(queue, usage, done)
        val focus = focus(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK, usage)
        var over = false
        val finish = {
            if (!over) {
                over = true
                player.release()
                audio.abandonAudioFocusRequest(focus)
                playNext(queue, usage, done)
            }
        }
        player.setOnCompletionListener { finish() }
        player.setOnErrorListener { _, _, _ -> finish(); true }
        setVolume(player, n.volume)
        player.start()
        main.postDelayed(finish, MAX_NUDGE_MS) // A long picked sound is cut rather than nagging.
    }

    fun preview(sound: String, volume: Int) = main.post {
        stopPreviewNow()
        preview = open(sound, AudioAttributes.USAGE_ALARM, loop = false)?.also { p ->
            setVolume(p, volume)
            p.setOnCompletionListener { if (preview === it) stopPreviewNow() }
            p.start()
            main.postDelayed({ if (preview === p) stopPreviewNow() }, 6_000)
        }
    }
    fun stopPreview() = main.post { stopPreviewNow() }
    private fun stopPreviewNow() { preview?.release(); preview = null }

    fun focus(gain: Int, usage: Int): AudioFocusRequest = AudioFocusRequest.Builder(gain)
        .setAudioAttributes(attributes(usage)).build().also { audio.requestAudioFocus(it) }
    fun attributes(usage: Int): AudioAttributes = AudioAttributes.Builder().setUsage(usage).build()
    @Suppress("DEPRECATION") fun vibrator(): Vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator

    companion object {
        const val MAX_NUDGE_MS = 5_000L
        /** Squared, because loudness is not heard linearly. */
        fun setVolume(p: MediaPlayer, percent: Int, scale: Float = 1f) {
            val v = percent / 100f
            (v * v * scale).let { p.setVolume(it, it) }
        }
    }
}
