# Beyond a basic version

What Blink does differently from the simplest app that could do the same job, the numbers behind it, and the techniques used.

"Basic version" here means a typical first implementation: a timer in the app, one system alarm per item, and in-memory state. **It was not built or benchmarked**; the comparison is about design. Everything under [Numbers](#numbers) was measured or is set in this code.

## Compared with a basic version

| Situation | Basic version | Blink |
|---|---|---|
| App closed or killed | Timers in Flutter stop with the app | Android's own alarm system wakes a native engine |
| Phone restarts | System alarms are lost | Rebuilt from storage, even before the first unlock |
| Reply and deadline at the same moment | Both can win, setting both groups of alarms | One atomic update, so exactly one wins |
| Expiry delivered late | A late tap still counts | Judged by the deadline, not by when Android delivered it |
| Clock changed during a nudge | The window shrinks, stretches or never ends | Measured in time since boot, so it keeps its real length |
| Timezone changed | Alarms ring at the old zone's time | Stored as local time, recalculated for the new zone |
| Nudge edited or deleted | Leftover alarms can still ring | Nothing to leave behind: the next alarm is always recalculated |
| Two alarms at once | They overlap, or one is lost | They queue and ring one after the other |
| Phone off during the nudge | Nothing happens | Counts as no reply, so you still get a wake-up |
| Permission revoked | Fails silently | Falls back where it can, and says what is blocked |
| Chosen sound deleted | Silent alarm | Falls back to a bundled sound |

## Numbers

### Measured

| What | Result |
|---|---|
| Automated tests | 66: 38 engine, 10 Android integration, 18 interface and data |
| Tests that fail against an empty engine | 44 of the 47 Kotlin tests that existed then |
| Reply-against-deadline race | 25 rounds per run, one winner each time |
| Release APK, 32-bit and 64-bit ARM together | 341.1 MB in the first build, **33.7 MB** now (90% smaller) |
| Flutter engine libraries inside it | 322.4 MB before, 19.8 MB after removing debug symbols |
| Internet permissions in the release APK | 0 |
| README animation | 90 KB, font included |

These come from a PC and a simulated Android device. There are no battery, timing or reliability figures from real phones yet.

### Limits set in the code

| What | Value |
|---|---|
| System alarms armed at once, however many nudges exist | 2 at most |
| Response window | 1 to 120 minutes |
| Longest nudge sound | 5 seconds, played once |
| How late a missed alarm may still ring | 30 minutes |
| Volume rise when an alarm starts | 30% to 100% of your setting over 5 seconds |
| Volume during a call | 20% of your setting |
| Unanswered alarm stops after | 10 minutes |
| History kept | About 500 results |

## Techniques

### Reliability

- **One wake-up routine.** Alarms, reboots, clock changes and opening the app all call `Engine.tick()`, which handles whatever is due. Running it twice is harmless.
- **State decides, not events.** The database says what should be ringing or pending. Notifications and system alarms are brought in line with it, so a crash midway corrects itself on the next wake-up.
- **Always re-arm.** The next alarm is set even if handling the current one fails.
- **Alarm-clock alarms.** `setAlarmClock()` is the Android alarm type that Doze does not delay.
- **Storage readable before unlock.** Device-protected storage lets alarms ring after an overnight restart.
- **Backup alarm.** If Android refuses to start the ringing service, a full-screen notification rings instead.

### Correctness

- **Compare-and-set.** A nudge changes only `WHERE state='PENDING'`, inside a transaction, so the first decision is final.
- **Two clocks.** Wall-clock time decides when things start; time since boot measures how long they last.
- **Remembering the last date fired.** A small clock correction cannot fire the same nudge twice.
- **Tests first.** The clock is passed into the engine, so tests can reboot, change timezone or cross a daylight-saving gap instantly.

### Sound and interface

- **Squared volume curve.** Hearing isn't linear, so half on the slider sounds closer to half as loud.
- **Generated sounds.** All 8 are made by a script, so there is no third-party audio.
- **Native ringing screen.** It appears without waiting for Flutter to start.
- **Accessibility tests.** Tap size, labels, contrast, large text on a small screen and reduced motion.

### Size and privacy

- **Debug symbols removed** from the native libraries, which accounts for nearly all of the size reduction.
- **One Dart package** beyond Flutter itself.
- **No network access.** The release app does not request it, so your data stays on the phone.

## Not done yet

- Testing on real phones, including battery use and phone makers that stop background apps
- Compiling and running the iOS version
