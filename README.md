<p align="center">
  <picture>
    <source srcset="media/banner.webp" type="image/webp">
    <img src="media/banner.gif" alt="Two blinking eyes beside the hand-lettered title Blink" width="960">
  </picture>
</p>

# Blink
<!-- stats:start --><!-- stats:end -->

**For people who never know when they'll fall asleep.**

One quiet sound at night asks if you're still up. Tap **I'm awake** and you get your late alarm. Drift off and you get your early one.

<p align="center"><img src="docs/demo.svg" width="720" alt="At 11 PM a nudge asks: still awake? Tapping I'm awake sets an alarm for 9:00. Not replying sets one for 6:30."></p>

**Android download:** [`blink-1.0.0.apk`](../../releases/latest) from the latest release.

> [!NOTE]
> Early release. Phones differ in how they treat background apps, so keep a backup alarm for the first few nights.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="assets/screenshots/home.png" width="190" alt="Your nudges"><br><sub>Your nudges</sub></td>
    <td align="center"><img src="assets/screenshots/nudge.png" width="190" alt="The nudge, waiting for a reply"><br><sub>The nudge, waiting for a reply</sub></td>
    <td align="center"><img src="assets/screenshots/alarms.png" width="190" alt="An alarm for each outcome"><br><sub>An alarm for each outcome</sub></td>
    <td align="center"><img src="assets/screenshots/history.png" width="190" alt="What happened each night"><br><sub>What happened each night</sub></td>
  </tr>
</table>

## Features

- **One sound, once.** A nudge never repeats or nags.
- **Two sets of alarms.** Choose what rings if you reply, and what rings if you don't.
- **Made for one hand.** The reply, snooze and dismiss buttons are 72 points high and sit at the bottom, where a thumb reaches.
- **Finds a better time.** If you nearly always reply, or never do, the history suggests moving the nudge by half an hour.
- **As many nudges as you like**, one-time or on chosen days.
- **Built to survive** a closed app, a reboot, and clock or timezone changes.
- **Private.** Works offline, with no account.

## Improvements

| | Basic version | Blink |
|---|---|---|
| **App closed** | Timers stop | Native engine keeps going |
| **Phone restarts** | Alarms are lost | Restored, even before unlock |
| **Reply right at the deadline** | Both sets of alarms can win | Exactly one wins |
| **Clock or timezone changes** | Wrong or missed alarms | Times stay right |
| **Something is blocked** | Fails silently | Tells you what, and why it matters |

"Basic version" refers to the first implementation, compared by design rather than benchmarked.

| | |
|---|---|
| Automated tests | **66** |
| Release APK | **33.7 MB**, down from 341.1 MB in the first build |
| System alarms armed at once | **2 at most**, however many nudges you have |
| Internet permissions | **0** |

The full comparison, all the numbers and the techniques behind them are in [docs/improvements.md](docs/improvements.md).

## Platforms

| Platform | Status |
|---|---|
| Android 8.0+ | Early release |
| iOS | Preview, build from source |

## Build

Requires Flutter 3.50, JDK 17, Android SDK 36 and NDK 28.2.

```sh
flutter pub get
flutter build apk --release --target-platform android-arm,android-arm64
```

Without `android/key.properties`, the APK is signed with a debug key. To use your own key, put `storeFile`, `storePassword`, `keyAlias` and `keyPassword` in that file.

## Test

```sh
flutter test                                       # interface
cd android && ./gradlew :app:testDebugUnitTest     # engine and Android integration
```

## Notes

- **Force stopping the app cancels everything** until you open it again. Android allows no way around this.
- **Do Not Disturb** must allow alarms, or nothing will sound.
- **If your phone is off for the whole nudge**, that counts as no reply.
- **Some phone makers stop background apps.** Settings in the app shows what your phone is blocking.
- **On iOS**, alarms are notifications that sound once and follow silent mode.

## How it works

Flutter draws the screens. A native Kotlin engine makes every decision, so nudges and alarms don't need the app open. Every wake-up runs one function, `Engine.tick()`, which handles whatever is due in the database and arms the next system alarm. A nudge is decided by a single atomic update, so only one set of alarms can ever win.

| Part | Where |
|---|---|
| Interface | `lib/` |
| Engine and storage | `android/app/src/main/kotlin/app/blink/stillup/engine/` |
| Alarms, notifications, sound | `android/app/src/main/kotlin/app/blink/stillup/platform/` |
| iOS | `ios/Runner/AppDelegate.swift` |

## Credits

The font is [Figtree](assets/fonts/OFL.txt), under the SIL Open Font License.

## Problems solved

All cases are in [improvements](docs/improvements.md). The largest:

| What went wrong | How it was found | Fix | Effect |
|---|---|---|---|
| The app was huge | Listing the contents of the APK | Remove debug symbols from the Flutter engine | 341.1 → **33.7 MB** |
| Answering at the very last moment could set both groups of alarms | A test that repeats the race 25 times | One database update decides | One winner every time |
| The README's build command made a 49.4 MB app | Building it again and listing the contents | It also packed a version for PC emulators. The command now names phone processors only | 49.4 → **33.2 MB** |

The formulas are explained in [the maths](docs/math.md).

## Licence

Open source under the [MIT Licence](LICENSE).
