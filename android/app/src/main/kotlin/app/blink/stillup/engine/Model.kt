package app.blink.stillup.engine

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId

/** Everything the engine knows about time. Injected so tests can control it. */
interface Clock {
    val now: Long
    /** Milliseconds since boot; unaffected by the user changing the clock. */
    val elapsed: Long
    /** Changes on every reboot, which is when [elapsed] restarts. */
    val boot: Int
    val zone: ZoneId
}

class InvalidNudge(message: String) : IllegalArgumentException(message)

enum class Branch { ACCEPTED, MISSED }
enum class SessionState { PENDING, ACCEPTED, MISSED, CANCELLED }
enum class OccState { SCHEDULED, SNOOZED, RINGING, DISMISSED, UNANSWERED, SKIPPED, CANCELLED }

/** One alarm inside a branch. [days] is a bitmask (Monday = 1); 0 means "ring once". */
data class AlarmSpec(
    val id: String, val label: String, val hour: Int, val minute: Int, val days: Int, val sound: String,
    val volume: Int, val vibrate: Boolean, val snooze: Boolean, val snoozeMinutes: Int, val enabled: Boolean,
) {
    fun sameTiming(o: AlarmSpec) = hour == o.hour && minute == o.minute && days == o.days

    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("label", label).put("hour", hour).put("minute", minute).put("days", days)
        .put("sound", sound).put("volume", volume).put("vibrate", vibrate).put("snooze", snooze)
        .put("snoozeMinutes", snoozeMinutes).put("enabled", enabled)

    companion object {
        fun from(j: JSONObject) = AlarmSpec(
            j.getString("id"), j.optString("label"), j.getInt("hour"), j.getInt("minute"), j.getInt("days"),
            j.getString("sound"), j.getInt("volume"), j.getBoolean("vibrate"), j.getBoolean("snooze"),
            j.getInt("snoozeMinutes"), j.getBoolean("enabled"),
        )
    }
}

/** A nudge. One-time nudges have a [date]; repeating ones have a [days] bitmask instead. */
data class Nudge(
    val id: String, val name: String, val hour: Int, val minute: Int, val date: String?, val days: Int,
    val sound: String, val volume: Int, val vibrate: Boolean, val windowMinutes: Int, val enabled: Boolean,
    val accepted: List<AlarmSpec>, val missed: List<AlarmSpec>,
    /** Next trigger as local wall-clock time, and the same moment in epoch millis. */
    val nextLocal: String? = null, val nextFire: Long? = null,
    /** Local date it last fired, so a clock correction cannot fire it twice. */
    val lastDate: String? = null,
) {
    val windowMs get() = windowMinutes * 60_000L
    fun branch(b: Branch) = if (b == Branch.ACCEPTED) accepted else missed
    fun sameTiming(o: Nudge) = hour == o.hour && minute == o.minute && days == o.days && date == o.date

    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("name", name).put("hour", hour).put("minute", minute).put("date", date ?: JSONObject.NULL)
        .put("days", days).put("sound", sound).put("volume", volume).put("vibrate", vibrate)
        .put("windowMinutes", windowMinutes).put("enabled", enabled)
        .put("accepted", JSONArray(accepted.map { it.toJson() })).put("missed", JSONArray(missed.map { it.toJson() }))
        .put("nextFire", nextFire ?: JSONObject.NULL)

    /** Throws [InvalidNudge] with a message that can be shown to the user. */
    fun validate() {
        fun check(ok: Boolean, msg: String) { if (!ok) throw InvalidNudge(msg) }
        check(id.isNotBlank(), "This nudge has no id")
        check(name.isNotBlank(), "Give the nudge a name")
        check(windowMinutes in 1..120, "The response window must be 1 to 120 minutes")
        check(date != null || days in 1..127, "Pick a date or at least one day")
        check(accepted.isNotEmpty(), "Add an alarm for when you're awake")
        check(missed.isNotEmpty(), "Add an alarm for when you don't reply")
        check(hour in 0..23 && minute in 0..59 && volume in 0..100, "This nudge has an invalid time or volume")
        val alarms = accepted + missed
        check(alarms.map { it.id }.toSet().size == alarms.size, "Two alarms share the same id")
        check(alarms.all { it.hour in 0..23 && it.minute in 0..59 && it.days in 0..127 && it.volume in 0..100 && it.snoozeMinutes in 1..60 },
            "An alarm has an invalid setting")
    }

    companion object {
        fun from(j: JSONObject): Nudge {
            fun alarms(k: String) = j.getJSONArray(k).let { a -> List(a.length()) { AlarmSpec.from(a.getJSONObject(it)) } }
            return Nudge(
                j.getString("id"), j.getString("name").trim(), j.getInt("hour"), j.getInt("minute"),
                if (j.isNull("date")) null else j.getString("date"), j.getInt("days"), j.getString("sound"),
                j.getInt("volume"), j.getBoolean("vibrate"), j.getInt("windowMinutes"), j.getBoolean("enabled"),
                alarms("accepted"), alarms("missed"),
            )
        }
    }
}

/** One firing of a nudge, and how it ended. */
data class Session(
    val id: Long, val nudgeId: String, val name: String, val state: SessionState,
    val scheduledAt: Long, val deadline: Long, val deadlineElapsed: Long, val boot: Int,
    val resolvedAt: Long?,
    /** True while this session's branch is the one in force for its nudge. */
    val active: Boolean,
    /** False when the phone was off, so the nudge was never shown. */
    val shown: Boolean,
)

/** One concrete ring of a branch alarm. Holds a copy of the alarm's settings. */
data class Occurrence(
    val id: Long, val sessionId: Long?, val nudgeId: String?, val branch: Branch?, val spec: AlarmSpec,
    val local: String, val fireAt: Long, val lastDate: String?, val state: OccState, val changedAt: Long,
)

object Recurrence {
    fun millis(local: String, zone: ZoneId): Long = LocalDateTime.parse(local).atZone(zone).toInstant().toEpochMilli()

    /** First hour:minute strictly after [after] on an allowed day, as local time. [days] 0 allows any day. */
    fun next(after: Long, zone: ZoneId, hour: Int, minute: Int, days: Int, skipDate: String? = null): String {
        val start = Instant.ofEpochMilli(after).atZone(zone).toLocalDate()
        for (i in 0L..15L) {
            val date = start.plusDays(i)
            if (days != 0 && days and (1 shl (date.dayOfWeek.value - 1)) == 0) continue
            if (date.toString() == skipDate) continue
            val local = LocalDateTime.of(date, LocalTime.of(hour, minute)).toString()
            if (millis(local, zone) > after) return local
        }
        error("No matching day in mask $days")
    }

    fun next(after: Long, zone: ZoneId, n: Nudge, skipDate: String?): String? {
        if (n.date == null) return next(after, zone, n.hour, n.minute, n.days, skipDate)
        val local = LocalDateTime.of(LocalDate.parse(n.date), LocalTime.of(n.hour, n.minute)).toString()
        return local.takeIf { n.date != skipDate && millis(it, zone) > after }
    }

    fun dateOf(local: String) = local.substringBefore('T')
}
