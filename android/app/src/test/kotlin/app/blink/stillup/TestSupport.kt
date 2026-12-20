package app.blink.stillup

import app.blink.stillup.engine.*
import java.time.LocalDateTime
import java.time.ZoneId

class FakeClock(local: String, override var zone: ZoneId = ZoneId.of("Asia/Kolkata")) : Clock {
    override var now: Long = at(local)
    override var elapsed: Long = 1_000_000
    override var boot: Int = 1

    fun at(local: String): Long = LocalDateTime.parse(local).atZone(zone).toInstant().toEpochMilli()

    /** Time passes normally until the given wall-clock time. */
    fun passTo(local: String) {
        val target = at(local)
        elapsed += target - now
        now = target
    }

    /** The user moves the clock; no real time passes. */
    fun setWallClock(local: String) { now = at(local) }

    fun rebootAt(local: String) {
        now = at(local)
        elapsed = 5_000
        boot++
    }
}

const val MON = 1
const val TUE = 2
const val DAILY = 127

fun alarm(id: String, hour: Int, minute: Int = 0, days: Int = 0, enabled: Boolean = true) = AlarmSpec(
    id = id, label = id, hour = hour, minute = minute, days = days, sound = "builtin:sunrise",
    volume = 80, vibrate = true, snooze = true, snoozeMinutes = 9, enabled = enabled,
)

fun nudge(
    id: String = "n1", hour: Int = 23, minute: Int = 0, days: Int = DAILY, date: String? = null, window: Int = 5,
    accepted: List<AlarmSpec> = listOf(alarm("$id-acc", 8)),
    missed: List<AlarmSpec> = listOf(alarm("$id-miss", 6)),
) = Nudge(
    id = id, name = id, hour = hour, minute = minute, date = date, days = days, sound = "builtin:drop",
    volume = 40, vibrate = false, windowMinutes = window, enabled = true, accepted = accepted, missed = missed,
)
