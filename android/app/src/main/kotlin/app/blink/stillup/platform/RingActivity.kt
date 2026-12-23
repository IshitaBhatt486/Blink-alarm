package app.blink.stillup.platform

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextClock
import android.widget.TextView
import app.blink.stillup.engine.OccState
import app.blink.stillup.engine.Occurrence
import kotlin.concurrent.thread

/** Lock-screen alarm. Native, so it appears immediately and works before the phone is first unlocked. */
class RingActivity : Activity() {
    private val rt by lazy { NudgeRuntime.get(this) }
    private val update: () -> Unit = { render() }
    private lateinit var label: TextView
    private lateinit var waiting: TextView
    private lateinit var snooze: Button
    private lateinit var dismiss: Button
    private var shown: Occurrence? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(true); setTurnScreenOn(true) }
        else @Suppress("DEPRECATION") window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setContentView(layout())
        render()
    }

    override fun onStart() { super.onStart(); rt.listeners += update; render() }
    override fun onStop() { rt.listeners -= update; super.onStop() }

    private fun render() {
        val ringing = rt.store.occurrences(OccState.RINGING).sortedBy { it.changedAt }
        val o = ringing.firstOrNull() ?: return finish()
        shown = o
        label.text = o.spec.label.ifBlank { "Alarm" }
        waiting.visibility = if (ringing.size > 1) View.VISIBLE else View.GONE
        waiting.text = "${ringing.size - 1} more after this"
        snooze.visibility = if (o.spec.snooze) View.VISIBLE else View.GONE
        snooze.text = "Snooze ${o.spec.snoozeMinutes} min"
    }

    private fun act(block: app.blink.stillup.engine.Engine.(Long) -> Unit) {
        val id = shown?.id ?: return
        thread { rt.change { block(id) } }
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun layout(): View {
        val face = try { Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/Figtree.ttf") } catch (_: Exception) { Typeface.DEFAULT }
        fun text(size: Float, color: Int) = TextView(this).apply { textSize = size; setTextColor(color); typeface = face; gravity = Gravity.CENTER }
        fun pill(title: String, fill: Int, ink: Int, onTap: () -> Unit) = Button(this).apply {
            text = title; textSize = 19f; setTextColor(ink); typeface = face; isAllCaps = false; stateListAnimator = null
            val shape = GradientDrawable().apply { cornerRadius = dp(20).toFloat(); setColor(fill) }
            background = RippleDrawable(ColorStateList.valueOf(0x33000000), shape, null)
            setOnClickListener { onTap() }
        }
        label = text(24f, INK)
        waiting = text(16f, MUTED)
        dismiss = pill("Dismiss", AMBER, BG) { act { dismiss(it) } }
        snooze = pill("Snooze", 0xFF292A3D.toInt(), INK) { act { snooze(it) } }
        val clock = TextClock(this).apply { textSize = 76f; setTextColor(INK); typeface = face; gravity = Gravity.CENTER; format12Hour = "h:mm" }
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(BG)
            gravity = Gravity.CENTER
            setPadding(dp(28), dp(48), dp(28), dp(48))
            addView(View(context), LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
            addView(EyesView(context), LinearLayout.LayoutParams(dp(132), dp(60)))
            addView(clock, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(20) })
            addView(label, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(4) })
            addView(waiting, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(8) })
            addView(View(context), LinearLayout.LayoutParams(MATCH_PARENT, 0, 1.4f))
            addView(snooze, LinearLayout.LayoutParams(MATCH_PARENT, dp(64)))
            addView(dismiss, LinearLayout.LayoutParams(MATCH_PARENT, dp(76)).apply { topMargin = dp(12) })
        }
    }

    /** The app's wide-awake eyes, blinking now and then. */
    private class EyesView(context: Context) : View(context) {
        private val white = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = INK }
        private val pupil = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = BG }
        init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO }
        override fun onDraw(c: Canvas) {
            val t = (System.currentTimeMillis() % 3200) / 160f
            val open = if (t < 1f) kotlin.math.abs(t * 2 - 1).coerceAtLeast(0.08f) else 1f
            val r = height / 2f
            for (x in listOf(r, width - r)) {
                c.save(); c.scale(1f, open, x, r)
                c.drawCircle(x, r, r, white); c.drawCircle(x, r, r * 0.45f, pupil)
                c.restore()
            }
            postInvalidateDelayed(if (t < 1f) 16 else 40)
        }
    }

    private companion object {
        val BG = 0xFF14151F.toInt(); val INK = 0xFFF3F2FA.toInt(); val MUTED = 0xFFA5A6BD.toInt(); val AMBER = 0xFFF5B34C.toInt()
    }
}
