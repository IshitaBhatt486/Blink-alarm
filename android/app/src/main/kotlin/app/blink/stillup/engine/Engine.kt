package app.blink.stillup.engine

/** What a tick produced that the platform must act on once. Everything else is read from state. */
data class TickResult(val fired: List<Session>, val skipped: List<Occurrence>)

/** When the platform must call [Engine.tick] again. */
data class Wake(val wallAt: Long?, val deadlineElapsed: Long?)

/**
 * Nudge and branch state machine. It never touches Android scheduling: callers run [tick] whenever
 * something might be due, then arm the platform for [nextWake]. Every method is safe to repeat.
 */
class Engine(private val store: Store, private val clock: Clock) {
    companion object {
        /** How late an alarm may still ring, for example after a reboot. */
        const val GRACE_MS = 30 * 60_000L
        const val HISTORY_LIMIT = 500
    }

    @Synchronized fun save(input: Nudge) {
        input.validate()
        store.tx {
            val old = store.nudge(input.id)
            val retimed = old == null || !old.sameTiming(input)
            val lastDate = if (retimed) null else old.lastDate
            val local = Recurrence.next(clock.now, clock.zone, input, lastDate)
            if (local == null && (retimed || old.nextLocal != null)) throw InvalidNudge("Pick a date and time in the future")
            store.put(withNext(input.copy(lastDate = lastDate), local), clock.now)
            if (!input.enabled) cancelWork(input.id) else if (old != null) syncActiveBranch(old, input)
        }
    }

    @Synchronized fun setEnabled(id: String, enabled: Boolean) = store.tx {
        val n = store.nudge(id) ?: return@tx
        val local = if (enabled) Recurrence.next(clock.now, clock.zone, n, n.lastDate) else null
        if (enabled && local == null) throw InvalidNudge("Pick a new date to turn this nudge back on")
        store.put(withNext(n.copy(enabled = enabled), local), clock.now)
        if (!enabled) cancelWork(id)
    }

    @Synchronized fun delete(id: String) = store.tx {
        cancelWork(id)
        store.deleteNudge(id)
    }

    /** The user tapped "I'm awake". Returns how the session really ended, which is MISSED after the deadline. */
    @Synchronized fun accept(sessionId: Long): SessionState? = store.tx {
        val s = store.session(sessionId) ?: return@tx null
        if (s.state == SessionState.PENDING) {
            if (remaining(s) > 0) decide(s, Branch.ACCEPTED, clock.now) else decide(s, Branch.MISSED, minOf(s.deadline, clock.now))
        }
        store.session(sessionId)?.state
    }

    /** Processes everything that is due. [clockChanged] means the wall clock or timezone moved. */
    @Synchronized fun tick(clockChanged: Boolean = false): TickResult = store.tx {
        val fired = mutableListOf<Session>()
        val skipped = mutableListOf<Occurrence>()
        store.pending().forEach { expireOrReanchor(it, clockChanged) }
        store.nudges().filter { it.enabled && it.nextLocal != null }.forEach { n -> triggerIfDue(n, clockChanged)?.let(fired::add) }
        store.occurrences(OccState.SCHEDULED, OccState.SNOOZED, OccState.RINGING).forEach { ringIfDue(it, clockChanged, skipped) }
        if (fired.isNotEmpty()) store.prune(HISTORY_LIMIT)
        TickResult(fired, skipped)
    }

    fun nextWake(): Wake {
        val alarms = store.occurrences(OccState.SCHEDULED, OccState.SNOOZED).map { it.fireAt }
        val nudges = store.nudges().filter { it.enabled }.mapNotNull { it.nextFire }
        return Wake((alarms + nudges).minOrNull(), store.pending().minOfOrNull { it.deadlineElapsed })
    }

    @Synchronized fun dismiss(id: Long) = finish(id, OccState.DISMISSED)
    @Synchronized fun ringTimedOut(id: Long) = finish(id, OccState.UNANSWERED)

    @Synchronized fun snooze(id: Long) {
        val o = store.occurrence(id) ?: return
        if (o.state != OccState.RINGING || !o.spec.snooze) return
        store.update(o.copy(state = OccState.SNOOZED, fireAt = clock.now + o.spec.snoozeMinutes * 60_000L, changedAt = clock.now))
    }

    /** Cancels one upcoming ring. A repeating alarm moves on to its next day. */
    @Synchronized fun skip(id: Long) {
        val o = store.occurrence(id) ?: return
        when {
            o.state == OccState.SCHEDULED && o.spec.days != 0 -> store.update(reschedule(o, o.fireAt, null))
            o.state == OccState.SCHEDULED || o.state == OccState.SNOOZED ->
                store.update(o.copy(state = OccState.CANCELLED, changedAt = clock.now))
        }
    }

    /** A one-off alarm outside any nudge, used by the reliability check. */
    @Synchronized fun addTest(spec: AlarmSpec, inMs: Long) {
        val at = clock.now + inMs
        val local = java.time.Instant.ofEpochMilli(at).atZone(clock.zone).toLocalDateTime().toString()
        store.add(Occurrence(0, null, null, null, spec, local, at, null, OccState.SCHEDULED, clock.now))
    }

    // --- Sessions

    /** Time left to answer. Uses time since boot, so changing the clock cannot stretch or cut the window. */
    private fun remaining(s: Session): Long =
        if (s.boot == clock.boot) s.deadlineElapsed - clock.elapsed
        else (s.deadline - clock.now).coerceAtMost(maxOf(0, s.deadline - s.scheduledAt))

    private fun expireOrReanchor(s: Session, clockChanged: Boolean) {
        val left = remaining(s)
        when {
            left <= 0 -> decide(s, Branch.MISSED, if (clockChanged) clock.now else minOf(s.deadline, clock.now))
            clockChanged || s.boot != clock.boot -> store.setDeadline(s.id, clock.now + left, clock.elapsed + left, clock.boot)
        }
    }

    private fun decide(s: Session, branch: Branch, base: Long) {
        if (!store.resolve(s.id, SessionState.valueOf(branch.name), clock.now)) return
        store.setActive(s.nudgeId, s.id)
        store.deleteScheduled(s.nudgeId)
        store.nudge(s.nudgeId)?.branch(branch)?.filter { it.enabled }?.forEach { schedule(s, branch, it, base) }
    }

    private fun triggerIfDue(n: Nudge, clockChanged: Boolean): Session? {
        val zone = clock.zone
        var due = n.nextLocal!!
        val dueAt = Recurrence.millis(due, zone)
        val late = clock.now - dueAt
        if (late < 0) {
            // Not due. After a clock or timezone change, recompute from the wall-clock settings.
            if (clockChanged) store.put(withNext(n, Recurrence.next(clock.now, zone, n, n.lastDate)), clock.now)
            return null
        }
        if (late >= n.windowMs && clockChanged) {
            store.put(withNext(n, Recurrence.next(clock.now, zone, n, n.lastDate)), clock.now)
            return null
        }
        if (late >= n.windowMs) {
            // Several days may have passed; only the latest occurrence matters.
            while (true) {
                val next = Recurrence.next(Recurrence.millis(due, zone), zone, n, null) ?: break
                if (Recurrence.millis(next, zone) > clock.now) break
                due = next
            }
        }
        val scheduledAt = Recurrence.millis(due, zone)
        val shown = clock.now - scheduledAt < n.windowMs
        store.pending().filter { it.nudgeId == n.id }.forEach { store.resolve(it.id, SessionState.CANCELLED, clock.now) }
        val deadline = (if (shown) clock.now else scheduledAt) + n.windowMs
        val s = store.addSession(Session(0, n.id, n.name, SessionState.PENDING, scheduledAt, deadline,
            clock.elapsed + (deadline - clock.now), clock.boot, null, active = false, shown = shown))
        val lastDate = Recurrence.dateOf(due)
        store.put(withNext(n.copy(lastDate = lastDate), Recurrence.next(clock.now, zone, n, lastDate)), clock.now)
        if (shown) return s
        // The phone was off for the whole window. Ringing the "didn't reply" alarms is the safe outcome.
        decide(s, Branch.MISSED, deadline)
        return null
    }

    // --- Alarms

    private fun schedule(s: Session, branch: Branch, spec: AlarmSpec, after: Long) {
        val local = Recurrence.next(after, clock.zone, spec.hour, spec.minute, spec.days)
        store.add(Occurrence(0, s.id, s.nudgeId, branch, spec, local, Recurrence.millis(local, clock.zone), null, OccState.SCHEDULED, clock.now))
    }

    private fun reschedule(o: Occurrence, after: Long, skipDate: String?): Occurrence {
        val local = Recurrence.next(after, clock.zone, o.spec.hour, o.spec.minute, o.spec.days, skipDate)
        return o.copy(local = local, fireAt = Recurrence.millis(local, clock.zone), lastDate = skipDate)
    }

    private fun ringIfDue(o: Occurrence, clockChanged: Boolean, skipped: MutableList<Occurrence>) {
        val now = clock.now
        if (o.state == OccState.RINGING) {
            if (clockChanged) store.update(o.copy(changedAt = now))
            else if (now - o.changedAt > GRACE_MS) store.update(o.copy(state = OccState.UNANSWERED, changedAt = now))
            return
        }
        val isTest = o.nudgeId == null
        val at = if (o.state == OccState.SNOOZED || isTest) {
            if (clockChanged) minOf(o.fireAt, now + o.spec.snoozeMinutes * 60_000L) else o.fireAt
        } else Recurrence.millis(o.local, clock.zone)
        val late = now - at
        when {
            late in 0..GRACE_MS || (late > 0 && clockChanged && o.state == OccState.SNOOZED) -> {
                store.update(o.copy(state = OccState.RINGING, fireAt = at, changedAt = now))
                if (o.state == OccState.SCHEDULED) addNextDay(o, now)
            }
            late > 0 && !clockChanged -> {
                val missed = o.copy(state = OccState.SKIPPED, changedAt = now)
                store.update(missed)
                skipped += missed
                if (o.state == OccState.SCHEDULED) addNextDay(o, now - GRACE_MS)
            }
            clockChanged && o.state == OccState.SCHEDULED && !isTest -> store.update(reschedule(o, now, o.lastDate))
            at != o.fireAt -> store.update(o.copy(fireAt = at))
        }
    }

    private fun addNextDay(o: Occurrence, after: Long) {
        if (o.spec.days == 0) return
        val next = reschedule(o, after, Recurrence.dateOf(o.local)).copy(id = 0, state = OccState.SCHEDULED, changedAt = clock.now)
        val id = store.add(next)
        if (next.fireAt <= clock.now) ringIfDue(next.copy(id = id), false, mutableListOf())
    }

    private fun finish(id: Long, to: OccState) {
        val o = store.occurrence(id) ?: return
        if (o.state == OccState.RINGING) store.update(o.copy(state = to, changedAt = clock.now))
    }

    /** Applies edits to the branch already in force, without reviving alarms that have rung. */
    private fun syncActiveBranch(old: Nudge, new: Nudge) {
        val s = store.activeSession(new.id) ?: return
        val branch = Branch.valueOf(s.state.name)
        val before = old.branch(branch).associateBy { it.id }
        val live = store.occurrences(OccState.SCHEDULED, OccState.SNOOZED, OccState.RINGING).filter { it.nudgeId == new.id }
        val wanted = new.branch(branch).filter { it.enabled }.associateBy { it.id }
        live.filter { it.spec.id !in wanted }.forEach {
            if (it.state == OccState.SCHEDULED) store.deleteOccurrence(it.id)
            else store.update(it.copy(state = OccState.CANCELLED, changedAt = clock.now))
        }
        val scheduled = live.filter { it.state == OccState.SCHEDULED }.associateBy { it.spec.id }
        wanted.values.forEach { spec ->
            val was = before[spec.id]
            val row = scheduled[spec.id]
            when {
                row != null && row.spec.sameTiming(spec) -> store.update(row.copy(spec = spec))
                row != null -> store.update(reschedule(row.copy(spec = spec), clock.now, null))
                was == null || !was.enabled || !was.sameTiming(spec) -> schedule(s, branch, spec, clock.now)
            }
        }
    }

    private fun cancelWork(nudgeId: String) {
        store.pending().filter { it.nudgeId == nudgeId }.forEach { store.resolve(it.id, SessionState.CANCELLED, clock.now) }
        store.setActive(nudgeId, null)
        store.deleteScheduled(nudgeId)
        store.occurrences(OccState.SNOOZED, OccState.RINGING).filter { it.nudgeId == nudgeId }
            .forEach { store.update(it.copy(state = OccState.CANCELLED, changedAt = clock.now)) }
    }

    private fun withNext(n: Nudge, local: String?) =
        n.copy(nextLocal = local, nextFire = local?.let { Recurrence.millis(it, clock.zone) })
}
