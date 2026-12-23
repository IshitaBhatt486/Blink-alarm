package app.blink.stillup

import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import app.blink.stillup.engine.*
import app.blink.stillup.platform.Diagnostics
import app.blink.stillup.platform.NudgeRuntime
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

/** Bridge between the Flutter interface and the native engine. Payloads are JSON strings. */
class MainActivity : FlutterActivity() {
    private val rt by lazy { NudgeRuntime.get(this) }
    private val worker = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null
    private var picking: MethodChannel.Result? = null
    private val changed: () -> Unit = { channel?.invokeMethod("changed", null) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "blink/engine").also {
            it.setMethodCallHandler(::handle)
        }
        rt.listeners += changed
        worker.execute { rt.sync() } // Opening the app also recovers from a force stop.
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        rt.listeners -= changed
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() { rt.sounds.stopPreview(); super.onDestroy() }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openSetting" -> { Diagnostics(this).open(this, call.arguments as String); return result.success(null) }
            "pickSound" -> return pickSound(call.argument<String>("current")!!, call.argument<Boolean>("alarm")!!, result)
        }
        worker.execute {
            try {
                val value = run(call)
                runOnUiThread { result.success(value) }
            } catch (e: InvalidNudge) {
                runOnUiThread { result.error("invalid", e.message, null) }
            } catch (e: Exception) {
                android.util.Log.e(NudgeRuntime.TAG, call.method, e)
                runOnUiThread { result.error("failed", e.message, null) }
            }
        }
    }

    private fun run(call: MethodCall): Any? {
        fun id() = (call.arguments as Number).toLong()
        when (call.method) {
            "state" -> return state().toString()
            "history" -> return history().toString()
            "save" -> { val n = Nudge.from(JSONObject(call.arguments as String)); rt.change { save(n) } }
            "setEnabled" -> { val a: String = call.argument("id")!!; val on: Boolean = call.argument("enabled")!!; rt.change { setEnabled(a, on) } }
            "delete" -> rt.change { delete(call.arguments as String) }
            "accept" -> return rt.accept(id())?.name
            "dismiss" -> rt.change { dismiss(id()) }
            "snooze" -> rt.change { snooze(id()) }
            "skip" -> rt.change { skip(id()) }
            "clearHistory" -> rt.store.clearHistory()
            "prefs" -> return rt.prefs().toString()
            "savePrefs" -> rt.store.setSetting("prefs", JSONObject(call.arguments as String).toString())
            "diagnostics" -> return Diagnostics(this).read().toString()
            "testAlarm" -> { val spec = AlarmSpec.from(JSONObject(call.arguments as String)); rt.change { addTest(spec, 15_000) } }
            "preview" -> rt.sounds.preview(call.argument("sound")!!, call.argument("volume")!!)
            "stopPreview" -> rt.sounds.stopPreview()
            else -> throw UnsupportedOperationException(call.method)
        }
        return null
    }

    private fun json(o: Occurrence) = JSONObject()
        .put("id", o.id).put("nudgeId", o.nudgeId ?: JSONObject.NULL).put("branch", o.branch?.name ?: JSONObject.NULL)
        .put("label", o.spec.label).put("fireAt", o.fireAt).put("state", o.state.name).put("repeats", o.spec.days != 0)
        .put("snooze", o.spec.snooze)

    private fun json(s: Session) = JSONObject()
        .put("id", s.id).put("nudgeId", s.nudgeId).put("name", s.name).put("state", s.state.name)
        .put("scheduledAt", s.scheduledAt).put("deadline", s.deadline).put("resolvedAt", s.resolvedAt ?: JSONObject.NULL).put("shown", s.shown)

    private fun state(): JSONObject = rt.store.tx {
        JSONObject()
            .put("nudges", JSONArray(rt.store.nudges().map { it.toJson() }))
            .put("pending", JSONArray(rt.store.pending().map(::json)))
            .put("alarms", JSONArray(rt.store.occurrences(OccState.SCHEDULED, OccState.SNOOZED, OccState.RINGING).map(::json)))
    }

    private fun history() = JSONArray(rt.store.history(200).map { s ->
        json(s).put("alarms", JSONArray(rt.store.occurrencesOf(s.id).map(::json)))
    })

    private fun pickSound(current: String, alarm: Boolean, result: MethodChannel.Result) {
        picking?.success(null)
        picking = result
        val type = if (alarm) RingtoneManager.TYPE_ALARM or RingtoneManager.TYPE_RINGTONE else RingtoneManager.TYPE_NOTIFICATION
        val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER).putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, type)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false).putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, false)
        if (current.startsWith("uri:")) intent.putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, Uri.parse(current.substringAfter('|')))
        try {
            @Suppress("DEPRECATION") startActivityForResult(intent, PICK_SOUND)
        } catch (_: Exception) {
            picking = null
            result.error("failed", "This phone has no sound picker", null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_SOUND) return
        val uri = if (Build.VERSION.SDK_INT >= 33) data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java)
        else data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        val title = uri?.let { RingtoneManager.getRingtone(this, it)?.getTitle(this) }?.replace("|", " ")
        picking?.success(uri?.let { "uri:${title ?: "Phone sound"}|$it" })
        picking = null
    }

    private companion object { const val PICK_SOUND = 7 }
}
