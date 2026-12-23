package app.blink.stillup

import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import app.blink.stillup.engine.*
import app.blink.stillup.platform.*
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowAlarmManager
import java.time.LocalDateTime

/** Checks the Android wiring: system alarms, receivers and notifications. */
@RunWith(RobolectricTestRunner::class)
class PlatformTest {
    private val app: Application = ApplicationProvider.getApplicationContext()
    private val alarms = app.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    private val notifications = app.getSystemService(NotificationManager::class.java)
    private lateinit var rt: NudgeRuntime

    @Before fun setUp() {
        ShadowAlarmManager.setCanScheduleExactAlarms(true)
        rt = NudgeRuntime.get(app)
    }
    @After fun tearDown() = NudgeRuntime.reset()

    private fun saveNudge() {
        val t = LocalDateTime.now().plusHours(2)
        rt.change { save(nudge(hour = t.hour, minute = t.minute)) }
    }

    /** Puts a nudge in the "waiting for a reply" state without waiting for real time to pass. */
    private fun pending(): Session {
        saveNudge()
        val n = rt.store.nudge("n1")!!
        val local = LocalDateTime.now().minusSeconds(5).toString()
        rt.store.put(n.copy(nextLocal = local, nextFire = System.currentTimeMillis() - 5_000), 0)
        rt.sync()
        return rt.store.pending().single()
    }

    private fun waitFor(what: String, ok: () -> Boolean) {
        val end = System.currentTimeMillis() + 5_000
        while (!ok()) {
            assertTrue("timed out waiting for $what", System.currentTimeMillis() < end)
            shadowOf(android.os.Looper.getMainLooper()).idle()
            Thread.sleep(10)
        }
    }

    @Test fun `saving a nudge arms an alarm-clock alarm at its time`() {
        saveNudge()
        assertEquals(rt.store.nudge("n1")!!.nextFire, alarms.nextAlarmClock.triggerTime)
    }

    @Test fun `deleting the only nudge leaves nothing armed`() {
        saveNudge()
        rt.change { delete("n1") }
        assertTrue(shadowOf(alarms).scheduledAlarms.isEmpty())
    }

    @Test fun `a due nudge posts a silent notification with an awake button`() {
        pending()
        val n = notifications.activeNotifications.single { it.tag == Notifier.NUDGE_TAG }.notification
        assertEquals("I'm awake", n.actions.single().title)
        assertNull(notifications.getNotificationChannel(n.channelId).sound)
    }

    @Test fun `the awake button accepts the nudge and clears its notification`() {
        val s = pending()
        val intent = Intent(app, ActionReceiver::class.java).setAction(ActionReceiver.AWAKE).setData(Uri.parse("blink://item/${s.id}"))
        app.sendBroadcast(intent)
        waitFor("acceptance") { rt.store.session(s.id)!!.state == SessionState.ACCEPTED }
        waitFor("notification removal") { notifications.activeNotifications.none { it.tag == Notifier.NUDGE_TAG } }
        assertEquals(listOf("n1-acc"), rt.store.occurrences(OccState.SCHEDULED).map { it.spec.id })
    }

    @Test fun `swiping the notification away does not answer the nudge`() {
        val s = pending()
        notifications.cancel(Notifier.NUDGE_TAG, s.id.toInt())
        rt.sync()
        assertEquals(SessionState.PENDING, rt.store.session(s.id)!!.state)
        assertTrue(notifications.activeNotifications.none { it.tag == Notifier.NUDGE_TAG })
    }

    @Test fun `boot re-arms alarms from storage and restores a waiting nudge`() {
        val s = pending()
        // A reboot clears system alarms, notifications and the process, but not the database.
        shadowOf(alarms).scheduledAlarms.toList().forEach { a -> a.operation?.let(alarms::cancel) }
        notifications.cancelAll()
        NudgeRuntime.reset()
        SystemEventReceiver().onReceive(app, Intent(Intent.ACTION_LOCKED_BOOT_COMPLETED))
        rt = NudgeRuntime.get(app)
        waitFor("alarms") { alarms.nextAlarmClock != null }
        waitFor("notification") { notifications.activeNotifications.any { it.tag == Notifier.NUDGE_TAG && it.id == s.id.toInt() } }
    }

    @Test fun `without exact alarm permission it still schedules, inexactly`() {
        ShadowAlarmManager.setCanScheduleExactAlarms(false)
        saveNudge()
        assertNull(alarms.nextAlarmClock)
        assertEquals(1, shadowOf(alarms).scheduledAlarms.size)
    }

    @Test fun `a due alarm starts the ringing service`() {
        rt.change { addTest(alarm("t", 0), 0) }
        rt.sync()
        assertEquals(RingService::class.java.name, shadowOf(app).nextStartedService.component!!.className)
    }

    @Test fun `an alarm that is already ringing does not start the service again`() {
        val service = org.robolectric.Robolectric.buildService(RingService::class.java).create()
        rt.change { addTest(alarm("t", 0), 0) }
        rt.sync()
        service.startCommand(0, 1)
        while (shadowOf(app).nextStartedService != null) Unit
        rt.sync(clockChanged = true)
        assertNull(shadowOf(app).nextStartedService)
        service.destroy()
    }

    @Test fun `with notifications blocked the nudge can still be answered in the app`() {
        shadowOf(notifications).setNotificationsEnabled(false)
        val s = pending()
        assertEquals(SessionState.ACCEPTED, rt.accept(s.id))
    }
}
