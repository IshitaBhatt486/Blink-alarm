package app.blink.stillup

import androidx.test.core.app.ApplicationProvider
import app.blink.stillup.engine.*
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.ZoneId
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

// 2026-12-28 is a Monday.
@RunWith(RobolectricTestRunner::class)
@Config(application = android.app.Application::class)
class EngineTest {
    private lateinit var clock: FakeClock
    private lateinit var store: Store
    private lateinit var engine: Engine

    @Before fun setUp() {
        clock = FakeClock("2026-12-28T20:00")
        store = Store(ApplicationProvider.getApplicationContext())
        engine = Engine(store, clock)
    }

    @After fun tearDown() = store.close()

    private fun fire(n: Nudge = nudge()): Session {
        engine.save(n)
        clock.passTo("2026-12-28T23:00")
        return engine.tick().fired.single()
    }
    private fun rows(vararg states: OccState) = store.occurrences(*states)
    private fun scheduledIds() = rows(OccState.SCHEDULED).map { it.spec.id }
    private fun state(id: Long) = store.session(id)!!.state

    // --- Nudge scheduling

    @Test fun `daily nudge is scheduled for its next wall clock time`() {
        engine.save(nudge())
        assertEquals(clock.at("2026-12-28T23:00"), engine.nextWake().wallAt)
    }

    @Test fun `weekday nudge waits for the selected day`() {
        engine.save(nudge(days = TUE))
        assertEquals(clock.at("2026-12-29T23:00"), engine.nextWake().wallAt)
    }

    @Test fun `one-time nudge fires once and is not rescheduled`() {
        val s = fire(nudge(days = 0, date = "2026-12-28"))
        engine.accept(s.id)
        assertNull(store.nudge("n1")!!.nextFire)
    }

    @Test fun `one-time nudge in the past is rejected`() {
        assertThrows(InvalidNudge::class.java) { engine.save(nudge(days = 0, date = "2026-12-27")) }
    }

    @Test fun `nudge without both branches is rejected`() {
        assertThrows(InvalidNudge::class.java) { engine.save(nudge(missed = emptyList())) }
        assertThrows(InvalidNudge::class.java) { engine.save(nudge(accepted = emptyList())) }
    }

    @Test fun `a nudge fires exactly once per occurrence`() {
        fire()
        assertTrue(engine.tick().fired.isEmpty())
        assertEquals(clock.at("2026-12-29T23:00"), store.nudge("n1")!!.nextFire)
    }

    @Test fun `nothing fires before its time`() {
        engine.save(nudge())
        clock.passTo("2026-12-28T22:59:59")
        assertTrue(engine.tick().fired.isEmpty())
    }

    // --- Acknowledgement and expiry

    @Test fun `acknowledging activates only the accepted branch`() {
        val s = fire()
        assertEquals(SessionState.ACCEPTED, engine.accept(s.id))
        assertEquals(listOf("n1-acc"), scheduledIds())
        assertEquals(clock.at("2026-12-29T08:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    @Test fun `expiry activates only the missed branch`() {
        val s = fire()
        clock.passTo("2026-12-28T23:05")
        engine.tick()
        assertEquals(SessionState.MISSED, state(s.id))
        assertEquals(listOf("n1-miss"), scheduledIds())
    }

    @Test fun `acknowledging in the last millisecond counts`() {
        val s = fire()
        clock.passTo("2026-12-28T23:04:59.999")
        assertEquals(SessionState.ACCEPTED, engine.accept(s.id))
        clock.passTo("2026-12-28T23:06")
        engine.tick()
        assertEquals(listOf("n1-acc"), scheduledIds())
    }

    @Test fun `acknowledging after the deadline is missed even if expiry was delivered late`() {
        val s = fire()
        clock.passTo("2026-12-28T23:05")
        assertEquals(SessionState.MISSED, engine.accept(s.id))
        assertEquals(listOf("n1-miss"), scheduledIds())
    }

    @Test fun `a second acknowledgement changes nothing`() {
        val s = fire()
        engine.accept(s.id)
        assertEquals(SessionState.ACCEPTED, engine.accept(s.id))
        assertEquals(1, rows(OccState.SCHEDULED).size)
    }

    @Test fun `racing acknowledgement and expiry activate exactly one branch`() {
        repeat(25) { i ->
            val id = "race$i"
            engine.save(nudge(id = id, hour = 23))
            clock.passTo("2026-12-28T23:00")
            val s = engine.tick().fired.single()
            clock.passTo("2026-12-28T23:04:59.999")
            val go = CountDownLatch(1)
            val a = thread { go.await(); engine.accept(s.id) }
            val b = thread { go.await(); clock.elapsed += 1; engine.tick() }
            go.countDown(); a.join(); b.join()
            val expected = if (state(s.id) == SessionState.ACCEPTED) "$id-acc" else "$id-miss"
            assertEquals(listOf(expected), scheduledIds())
            engine.delete(id)
            clock.setWallClock("2026-12-28T20:00")
        }
    }

    // --- Branch alarms

    @Test fun `only enabled alarms in the branch are scheduled`() {
        val s = fire(nudge(accepted = listOf(alarm("a", 7), alarm("b", 8, enabled = false), alarm("c", 9))))
        engine.accept(s.id)
        assertEquals(listOf("a", "c"), scheduledIds())
    }

    @Test fun `one-shot alarm rings once and dismisses`() {
        engine.accept(fire().id)
        clock.passTo("2026-12-29T08:00")
        engine.tick()
        val ringing = rows(OccState.RINGING).single()
        engine.dismiss(ringing.id)
        assertTrue(rows(OccState.RINGING, OccState.SCHEDULED).isEmpty())
        assertEquals(OccState.DISMISSED, store.occurrence(ringing.id)!!.state)
    }

    @Test fun `recurring alarm schedules its next day when it rings`() {
        engine.accept(fire(nudge(days = MON, accepted = listOf(alarm("r", 8, days = DAILY)))).id)
        clock.passTo("2026-12-29T08:00")
        engine.tick()
        assertEquals(clock.at("2026-12-30T08:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    @Test fun `the next decision replaces alarms from the previous one`() {
        val daily = nudge(accepted = listOf(alarm("a", 8, days = DAILY)), missed = listOf(alarm("m", 6, days = DAILY)))
        engine.accept(fire(daily).id)
        clock.passTo("2026-12-29T08:00"); engine.tick()
        engine.dismiss(rows(OccState.RINGING).single().id)
        clock.passTo("2026-12-29T23:00"); engine.tick()
        clock.passTo("2026-12-29T23:05"); engine.tick()
        assertEquals(listOf("m"), scheduledIds())
    }

    @Test fun `snooze rings again after its interval`() {
        engine.accept(fire().id)
        clock.passTo("2026-12-29T08:00"); engine.tick()
        engine.snooze(rows(OccState.RINGING).single().id)
        assertEquals(clock.at("2026-12-29T08:09"), engine.nextWake().wallAt)
        clock.passTo("2026-12-29T08:09"); engine.tick()
        assertEquals(1, rows(OccState.RINGING).size)
    }

    @Test fun `skipping a recurring alarm keeps later days`() {
        engine.accept(fire(nudge(days = MON, accepted = listOf(alarm("r", 8, days = DAILY)))).id)
        engine.skip(rows(OccState.SCHEDULED).single().id)
        assertEquals(clock.at("2026-12-30T08:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    @Test fun `an alarm keeps ringing when another nudge activates a branch`() {
        engine.save(nudge("a", accepted = listOf(alarm("x", 23, 3))))
        engine.save(nudge("b", minute = 2))
        clock.passTo("2026-12-28T23:00"); engine.accept(engine.tick().fired.single().id)
        clock.passTo("2026-12-28T23:02"); val b = engine.tick().fired.single()
        clock.passTo("2026-12-28T23:03"); engine.tick()
        engine.accept(b.id)
        assertEquals("x", rows(OccState.RINGING).single().spec.id)
        assertEquals(listOf("b-acc"), scheduledIds())
    }

    // --- Concurrent nudges

    @Test fun `simultaneous nudges resolve independently`() {
        engine.save(nudge("a")); engine.save(nudge("b"))
        clock.passTo("2026-12-28T23:00")
        val fired = engine.tick().fired
        assertEquals(2, fired.size)
        engine.accept(fired.first { it.nudgeId == "a" }.id)
        clock.passTo("2026-12-28T23:05"); engine.tick()
        assertEquals(setOf("a-acc", "b-miss"), scheduledIds().toSet())
    }

    // --- Edit, pause, delete

    @Test fun `editing the time moves the schedule`() {
        engine.save(nudge()); engine.save(nudge(hour = 22))
        assertEquals(clock.at("2026-12-28T22:00"), engine.nextWake().wallAt)
    }

    @Test fun `moving a fired nudge later the same day fires again`() {
        engine.accept(fire().id)
        engine.save(nudge(hour = 23, minute = 30))
        assertEquals(clock.at("2026-12-28T23:30"), store.nudge("n1")!!.nextFire)
    }

    @Test fun `editing an active branch updates its alarms`() {
        engine.accept(fire().id)
        engine.save(nudge(accepted = listOf(alarm("n1-acc", 9), alarm("new", 10))))
        assertEquals(listOf(clock.at("2026-12-29T09:00"), clock.at("2026-12-29T10:00")), rows(OccState.SCHEDULED).map { it.fireAt }.sorted())
    }

    @Test fun `editing does not bring back an alarm that already rang`() {
        engine.accept(fire(nudge(days = MON)).id)
        clock.passTo("2026-12-29T08:00"); engine.tick()
        engine.dismiss(rows(OccState.RINGING).single().id)
        engine.save(nudge(days = MON).copy(name = "Renamed"))
        assertTrue(scheduledIds().isEmpty())
    }

    @Test fun `deleting removes pending alarms and stops ringing ones`() {
        engine.accept(fire(nudge(accepted = listOf(alarm("r", 8, days = DAILY)))).id)
        clock.passTo("2026-12-29T08:00"); engine.tick()
        engine.delete("n1")
        assertTrue(rows(OccState.RINGING, OccState.SCHEDULED, OccState.SNOOZED).isEmpty())
        assertNull(engine.nextWake().wallAt)
    }

    @Test fun `pausing cancels the pending nudge without activating a branch`() {
        val s = fire()
        engine.setEnabled("n1", false)
        clock.passTo("2026-12-28T23:10"); engine.tick()
        assertEquals(SessionState.CANCELLED, state(s.id))
        assertTrue(scheduledIds().isEmpty())
        assertNull(engine.nextWake().wallAt)
        engine.setEnabled("n1", true)
        assertEquals(clock.at("2026-12-29T23:00"), engine.nextWake().wallAt)
    }

    // --- Persistence and reboot

    @Test fun `everything survives reopening the database`() {
        engine.save(nudge()); val before = store.nudges()
        store.close()
        store = Store(ApplicationProvider.getApplicationContext()); engine = Engine(store, clock)
        assertEquals(before, store.nudges())
    }

    @Test fun `reboot inside the window keeps the nudge answerable`() {
        val s = fire()
        clock.rebootAt("2026-12-28T23:02")
        assertTrue(engine.tick().fired.isEmpty())
        assertEquals(5_000L + 3 * 60_000, engine.nextWake().deadlineElapsed)
        assertEquals(SessionState.ACCEPTED, engine.accept(s.id))
    }

    @Test fun `reboot after the window resolves as missed`() {
        val s = fire()
        clock.rebootAt("2026-12-28T23:20"); engine.tick()
        assertEquals(SessionState.MISSED, state(s.id))
        assertEquals(clock.at("2026-12-29T06:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    @Test fun `phone off during the whole nudge falls back to the missed branch`() {
        engine.save(nudge())
        clock.rebootAt("2026-12-29T02:00")
        assertTrue(engine.tick().fired.isEmpty())
        assertEquals(listOf("n1-miss"), scheduledIds())
        assertEquals(clock.at("2026-12-29T23:00"), store.nudge("n1")!!.nextFire)
    }

    @Test fun `alarm rings when the phone boots shortly after it was due`() {
        engine.accept(fire().id)
        clock.rebootAt("2026-12-29T08:10"); engine.tick()
        assertEquals(1, rows(OccState.RINGING).size)
    }

    @Test fun `alarm due long before boot is recorded as skipped`() {
        engine.accept(fire(nudge(accepted = listOf(alarm("r", 8, days = DAILY)))).id)
        clock.rebootAt("2026-12-29T12:00"); engine.tick()
        assertTrue(rows(OccState.RINGING).isEmpty())
        assertEquals(1, rows(OccState.SKIPPED).size)
        assertEquals(clock.at("2026-12-30T08:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    // --- Clock and timezone changes

    @Test fun `timezone change keeps wall clock times`() {
        engine.accept(fire().id)
        clock.zone = ZoneId.of("Asia/Tokyo")
        engine.tick(clockChanged = true)
        assertEquals(clock.at("2026-12-29T08:00"), rows(OccState.SCHEDULED).single().fireAt)
        assertEquals(clock.at("2026-12-29T23:00"), store.nudge("n1")!!.nextFire)
    }

    @Test fun `changing the clock neither shortens nor extends the response window`() {
        val s = fire()
        clock.setWallClock("2026-12-29T03:00"); engine.tick(clockChanged = true)
        assertEquals(SessionState.PENDING, state(s.id))
        clock.setWallClock("2026-12-28T10:00"); engine.tick(clockChanged = true)
        clock.passTo("2026-12-28T10:05"); engine.tick()
        assertEquals(SessionState.MISSED, state(s.id))
    }

    @Test fun `jumping the clock past a nudge does not count as missed`() {
        engine.save(nudge())
        clock.setWallClock("2026-12-30T12:00"); engine.tick(clockChanged = true)
        assertTrue(store.history(10).isEmpty())
        assertEquals(clock.at("2026-12-30T23:00"), store.nudge("n1")!!.nextFire)
    }

    @Test fun `a small backwards correction does not repeat a nudge or a recurring alarm`() {
        engine.accept(fire(nudge(days = MON, accepted = listOf(alarm("r", 8, days = DAILY)))).id)
        clock.setWallClock("2026-12-28T22:59:58"); engine.tick(clockChanged = true)
        assertEquals(clock.at("2027-01-04T23:00"), store.nudge("n1")!!.nextFire)
        clock.passTo("2026-12-29T08:00"); engine.tick()
        clock.setWallClock("2026-12-29T07:59:58"); engine.tick(clockChanged = true)
        assertEquals(clock.at("2026-12-30T08:00"), rows(OccState.SCHEDULED).single().fireAt)
    }

    @Test fun `a nudge in the spring-forward gap still fires that day`() {
        clock.zone = ZoneId.of("America/New_York")
        clock.setWallClock("2027-03-13T20:00")
        engine.save(nudge(hour = 2, minute = 30))
        assertEquals(clock.at("2027-03-14T03:30"), engine.nextWake().wallAt)
    }
}
