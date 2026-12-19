import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    NudgeEngine.shared.start()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "blink/engine", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { NudgeEngine.shared.handle($0, $1) }
    NudgeEngine.shared.onChange = { channel.invokeMethod("changed", arguments: nil) }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    NudgeEngine.shared.refresh()
    done([.banner, .list, .sound])
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler done: @escaping () -> Void
  ) {
    NudgeEngine.shared.respond(to: response, done: done)
  }
}

/// The closest iOS equivalent of the Android engine.
///
/// iOS does not run app code when a response window closes, so the "no reply" alarms are scheduled together
/// with the nudge, and "I'm awake" replaces them with the "awake" alarms. Only one set is ever left scheduled.
/// Everything is a local notification: each sounds once, and follows silent mode and Focus.
final class NudgeEngine {
  static let shared = NudgeEngine()
  typealias JSON = [String: Any]

  /// iOS keeps only the 64 soonest pending notifications.
  private let limit = 60
  /// How many future firings of each nudge are prepared in case the app is not opened for a while.
  private let horizon = 7
  private let center = UNUserNotificationCenter.current()
  private let queue = DispatchQueue(label: "blink.engine")
  private let file: URL
  private var db: JSON
  var onChange: (() -> Void)?

  private init() {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    file = dir.appendingPathComponent("nudges.json")
    let saved = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON }
    db = saved ?? ["nudges": [JSON](), "sessions": [JSON](), "rings": [JSON](), "prefs": JSON(), "nextId": 1]
  }

  func start() {
    let awake = UNNotificationAction(identifier: "AWAKE", title: "I'm awake", options: [])
    let snooze = UNNotificationAction(identifier: "SNOOZE", title: "Snooze", options: [])
    center.setNotificationCategories([
      UNNotificationCategory(identifier: "NUDGE", actions: [awake], intentIdentifiers: []),
      UNNotificationCategory(identifier: "ALARM", actions: [snooze], intentIdentifiers: []),
      UNNotificationCategory(identifier: "ALARM_PLAIN", actions: [], intentIdentifiers: []),
    ])
    installSounds()
    for name in [UIApplication.didBecomeActiveNotification, .NSSystemTimeZoneDidChange, UIApplication.significantTimeChangeNotification] {
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.refresh() }
    }
    refresh()
  }

  func refresh() {
    queue.async {
      self.settle()
      self.commit()
    }
  }

  // MARK: Storage helpers

  private func list(_ key: String) -> [JSON] { db[key] as? [JSON] ?? [] }
  private func edit(_ key: String, id: Int, _ change: (inout JSON) -> Void) {
    var rows = list(key)
    guard let i = rows.firstIndex(where: { $0["id"] as? Int == id }) else { return }
    change(&rows[i])
    db[key] = rows
  }
  private func newId() -> Int {
    let id = db["nextId"] as? Int ?? 1
    db["nextId"] = id + 1
    return id
  }
  private func ms(_ d: Date) -> Int { Int(d.timeIntervalSince1970 * 1000) }
  private func date(_ v: Any?) -> Date { Date(timeIntervalSince1970: Double(v as? Int ?? 0) / 1000) }
  private func int(_ j: JSON, _ k: String) -> Int { j[k] as? Int ?? 0 }
  private func flag(_ j: JSON, _ k: String) -> Bool { j[k] as? Bool ?? false }

  private func commit(_ done: (() -> Void)? = nil) {
    if let data = try? JSONSerialization.data(withJSONObject: db) {
      try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    schedule(done)
    DispatchQueue.main.async { self.onChange?() }
  }

  // MARK: Time

  /// First matching time strictly after `after`. `days` uses Monday = 1; 0 allows any day.
  private func next(after: Date, hour: Int, minute: Int, days: Int) -> Date {
    let cal = Calendar.current
    for i in 0...8 {
      guard let day = cal.date(byAdding: .day, value: i, to: after),
        let t = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)
      else { continue }
      let bit = 1 << ((cal.component(.weekday, from: day) + 5) % 7)
      if t > after && (days == 0 || days & bit != 0) { return t }
    }
    return after.addingTimeInterval(86_400)
  }

  private func nextFire(_ n: JSON, after: Date) -> Date? {
    guard let day = n["date"] as? String else { return next(after: after, hour: int(n, "hour"), minute: int(n, "minute"), days: int(n, "days")) }
    let p = day.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3 else { return nil }
    let t = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: int(n, "hour"), minute: int(n, "minute")))
    return t.flatMap { $0 > after ? $0 : nil }
  }

  // MARK: Engine

  /// Works out everything that happened while the app was not running.
  private func settle() {
    let now = Date()
    for n in list("nudges") where flag(n, "enabled") {
      let checked = date(n["checkedAt"])
      var cursor = checked
      while let t = nextFire(n, after: cursor), t <= now {
        addSession(n, at: t)
        cursor = t
      }
      if cursor > checked { setNudge(n["id"] as? String ?? "") { $0["checkedAt"] = self.ms(cursor) } }
      settlePending(now)
    }
    settlePending(now)
    for r in list("rings") where ["SCHEDULED", "SNOOZED"].contains(r["state"] as? String ?? "") && date(r["fireAt"]) <= now {
      ringPassed(r, now)
    }
  }

  private func settlePending(_ now: Date) {
    for s in list("sessions") where s["state"] as? String == "PENDING" && date(s["deadline"]) <= now {
      decide(s, "MISSED", at: date(s["deadline"]))
    }
  }

  /// iOS does not report whether a notification was heard, so a past alarm is recorded as delivered.
  private func ringPassed(_ r: JSON, _ now: Date) {
    edit("rings", id: int(r, "id")) { $0["state"] = "DISMISSED" }
    guard let spec = r["spec"] as? JSON, int(spec, "days") != 0, r["state"] as? String == "SCHEDULED" else { return }
    var row = r
    row["id"] = newId()
    row["fireAt"] = ms(next(after: now, hour: int(spec, "hour"), minute: int(spec, "minute"), days: int(spec, "days")))
    db["rings"] = list("rings") + [row]
  }

  private func addSession(_ n: JSON, at t: Date) {
    let id = n["id"] as? String ?? ""
    for s in list("sessions") where s["nudgeId"] as? String == id && s["state"] as? String == "PENDING" {
      decide(s, "MISSED", at: date(s["deadline"]))
    }
    let s: JSON = [
      "id": newId(), "nudgeId": id, "name": n["name"] ?? "", "state": "PENDING", "scheduledAt": ms(t),
      "deadline": ms(t.addingTimeInterval(Double(int(n, "windowMinutes")) * 60)), "resolvedAt": NSNull(), "shown": true,
    ]
    db["sessions"] = Array((list("sessions") + [s]).suffix(500))
  }

  /// The only place a nudge is decided. It runs on the serial queue and only changes a PENDING session.
  private func decide(_ s: JSON, _ outcome: String, at base: Date) {
    let sid = int(s, "id"), nid = s["nudgeId"] as? String ?? ""
    guard list("sessions").first(where: { $0["id"] as? Int == sid })?["state"] as? String == "PENDING" else { return }
    edit("sessions", id: sid) {
      $0["state"] = outcome
      $0["resolvedAt"] = self.ms(outcome == "MISSED" ? base : Date())
    }
    var rings = list("rings").filter { !($0["nudgeId"] as? String == nid && $0["state"] as? String == "SCHEDULED") }
    let nudge = list("nudges").first { $0["id"] as? String == nid }
    for spec in nudge?[outcome == "ACCEPTED" ? "accepted" : "missed"] as? [JSON] ?? [] where flag(spec, "enabled") {
      let t = next(after: base, hour: int(spec, "hour"), minute: int(spec, "minute"), days: int(spec, "days"))
      rings.append(ring(spec, at: t, session: sid, nudge: nid, branch: outcome))
    }
    db["rings"] = rings
  }

  private func ring(_ spec: JSON, at t: Date, session: Int?, nudge: String?, branch: String?) -> JSON {
    ["id": newId(), "sessionId": session ?? NSNull(), "nudgeId": nudge ?? NSNull(), "branch": branch ?? NSNull(),
      "label": spec["label"] ?? "", "fireAt": ms(t), "state": "SCHEDULED", "repeats": int(spec, "days") != 0,
      "snooze": flag(spec, "snooze"), "spec": spec]
  }

  private func accept(_ sid: Int) -> String? {
    settle()
    guard let s = list("sessions").first(where: { $0["id"] as? Int == sid }) else { return nil }
    decide(s, "ACCEPTED", at: Date())
    return list("sessions").first { $0["id"] as? Int == sid }?["state"] as? String
  }

  private func setNudge(_ id: String, _ change: (inout JSON) -> Void) {
    var rows = list("nudges")
    guard let i = rows.firstIndex(where: { $0["id"] as? String == id }) else { return }
    change(&rows[i])
    db["nudges"] = rows
  }

  private func cancelWork(_ id: String) {
    for s in list("sessions") where s["nudgeId"] as? String == id && s["state"] as? String == "PENDING" {
      edit("sessions", id: int(s, "id")) { $0["state"] = "CANCELLED" }
    }
    for r in list("rings") where r["nudgeId"] as? String == id && ["SCHEDULED", "SNOOZED"].contains(r["state"] as? String ?? "") {
      edit("rings", id: int(r, "id")) { $0["state"] = "CANCELLED" }
    }
  }

  private func save(_ n: JSON) -> String? {
    guard !(n["accepted"] as? [JSON] ?? []).isEmpty, !(n["missed"] as? [JSON] ?? []).isEmpty else { return "Add an alarm for both outcomes" }
    let id = n["id"] as? String ?? ""
    let old = list("nudges").first { $0["id"] as? String == id }
    let retimed = old.map { o in
      ["hour", "minute", "days"].contains { int(o, $0) != int(n, $0) } || o["date"] as? String != n["date"] as? String
    } ?? true
    if retimed && nextFire(n, after: Date()) == nil { return "Pick a date and time in the future" }
    var row = n
    row["checkedAt"] = ms(Date())
    if old == nil { db["nudges"] = list("nudges") + [row] } else { setNudge(id) { $0 = row } }
    syncActiveBranch(id, old: old, new: row)
    return nil
  }

  /// Applies edits to the branch already in force, without reviving alarms that have gone off.
  private func syncActiveBranch(_ id: String, old: JSON?, new: JSON) {
    guard let old = old, let s = list("sessions").last(where: { $0["nudgeId"] as? String == id }),
      let state = s["state"] as? String, state == "ACCEPTED" || state == "MISSED"
    else { return }
    let key = state == "ACCEPTED" ? "accepted" : "missed"
    let before = old[key] as? [JSON] ?? []
    let live = list("rings").filter { $0["nudgeId"] as? String == id && $0["state"] as? String == "SCHEDULED" }
    db["rings"] = list("rings").filter { r in !live.contains { int($0, "id") == int(r, "id") } }
    for spec in new[key] as? [JSON] ?? [] where flag(spec, "enabled") {
      let sid = spec["id"] as? String
      let was = before.first { $0["id"] as? String == sid }
      let same = was.map { w in ["hour", "minute", "days"].allSatisfy { int(w, $0) == int(spec, $0) } && flag(w, "enabled") } ?? false
      let row = live.first { ($0["spec"] as? JSON)?["id"] as? String == sid }
      if same && row == nil { continue }
      let t = same ? date(row?["fireAt"]) : next(after: Date(), hour: int(spec, "hour"), minute: int(spec, "minute"), days: int(spec, "days"))
      db["rings"] = list("rings") + [ring(spec, at: t, session: int(s, "id"), nudge: id, branch: state)]
    }
  }

  // MARK: Notifications

  /// Rebuilds every pending notification from stored state, soonest first.
  private func schedule(_ done: (() -> Void)?) {
    let now = Date()
    var wanted: [(Date, String, UNMutableNotificationContent)] = []
    for r in list("rings") where ["SCHEDULED", "SNOOZED"].contains(r["state"] as? String ?? "") {
      guard let spec = r["spec"] as? JSON else { continue }
      // A later decision replaces these alarms, so stop at the nudge's next deadline.
      let n = list("nudges").first { $0["id"] as? String == r["nudgeId"] as? String && flag($0, "enabled") }
      let until = n.flatMap { nextFire($0, after: now)?.addingTimeInterval(Double(int($0, "windowMinutes")) * 60) }
      wanted += expand(spec, first: date(r["fireAt"]), until: until, info: ["ring": int(r, "id")], key: "ring-\(int(r, "id"))",
        once: r["state"] as? String == "SNOOZED")
    }
    for s in list("sessions") where s["state"] as? String == "PENDING" {
      guard let n = list("nudges").first(where: { $0["id"] as? String == s["nudgeId"] as? String }) else { continue }
      wanted += missedAlarms(n, deadline: date(s["deadline"]), key: "miss-\(int(s, "id"))")
    }
    for n in list("nudges") where flag(n, "enabled") {
      var cursor = now
      for _ in 0..<horizon {
        guard let t = nextFire(n, after: cursor) else { break }
        let id = n["id"] as? String ?? ""
        let c = UNMutableNotificationContent()
        c.title = "Still awake?"
        c.body = n["name"] as? String ?? ""
        c.categoryIdentifier = "NUDGE"
        c.sound = sound(n)
        c.interruptionLevel = .timeSensitive
        c.userInfo = ["nudge": id, "at": ms(t)]
        wanted.append((t, "nudge-\(id)-\(ms(t))", c))
        wanted += missedAlarms(n, deadline: t.addingTimeInterval(Double(int(n, "windowMinutes")) * 60), key: "plan-\(id)-\(ms(t))")
        cursor = t
      }
    }
    center.removeAllPendingNotificationRequests()
    let group = DispatchGroup()
    for (t, id, content) in wanted.filter({ $0.0 > now }).sorted(by: { $0.0 < $1.0 }).prefix(limit) {
      let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: t)
      group.enter()
      center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))) { _ in group.leave() }
    }
    group.notify(queue: .main) { done?() }
  }

  private func missedAlarms(_ n: JSON, deadline: Date, key: String) -> [(Date, String, UNMutableNotificationContent)] {
    let until = nextFire(n, after: deadline)?.addingTimeInterval(Double(int(n, "windowMinutes")) * 60)
    return (n["missed"] as? [JSON] ?? []).filter { flag($0, "enabled") }.flatMap { spec in
      expand(spec, first: next(after: deadline, hour: int(spec, "hour"), minute: int(spec, "minute"), days: int(spec, "days")),
        until: until, info: [:], key: "\(key)-\(spec["id"] as? String ?? "")")
    }
  }

  private func expand(_ spec: JSON, first: Date, until: Date?, info: JSON, key: String, once: Bool = false) -> [(Date, String, UNMutableNotificationContent)] {
    var out: [(Date, String, UNMutableNotificationContent)] = []
    var t = first
    for i in 0..<(once || int(spec, "days") == 0 ? 1 : horizon) {
      if i > 0, let end = until, t >= end { break }
      let c = UNMutableNotificationContent()
      let label = spec["label"] as? String ?? ""
      c.title = label.isEmpty ? "Alarm" : label
      c.body = "Time to get up"
      c.categoryIdentifier = flag(spec, "snooze") ? "ALARM" : "ALARM_PLAIN"
      c.sound = sound(spec)
      c.interruptionLevel = .timeSensitive
      c.userInfo = info.merging(["spec": spec]) { a, _ in a }
      out.append((t, "\(key)-\(i)", c))
      t = next(after: t, hour: int(spec, "hour"), minute: int(spec, "minute"), days: int(spec, "days"))
    }
    return out
  }

  func respond(to response: UNNotificationResponse, done: @escaping () -> Void) {
    let content = response.notification.request.content
    let info = content.userInfo
    queue.async {
      self.settle()
      if response.actionIdentifier == "AWAKE", let at = info["at"] as? Int, let nudge = info["nudge"] as? String,
        let s = self.list("sessions").last(where: { $0["nudgeId"] as? String == nudge && $0["scheduledAt"] as? Int == at }) {
        _ = self.accept(self.int(s, "id"))
      }
      if response.actionIdentifier == "SNOOZE", let spec = info["spec"] as? JSON {
        // Stored like any other alarm, so rebuilding the notifications keeps it.
        let wait = Double(max(1, self.int(spec, "snoozeMinutes"))) * 60
        var row = self.ring(spec, at: Date().addingTimeInterval(wait), session: nil, nudge: nil, branch: nil)
        row["state"] = "SNOOZED"
        self.db["rings"] = self.list("rings") + [row]
      }
      self.commit(done)
    }
  }

  private func sound(_ j: JSON) -> UNNotificationSound {
    let id = j["sound"] as? String ?? ""
    guard id.hasPrefix("builtin:") else { return .default }
    return UNNotificationSound(named: UNNotificationSoundName("\(id.dropFirst(8)).wav"))
  }

  /// Notification sounds must live in Library/Sounds, so copy them from the Flutter assets once.
  private func installSounds() {
    let fm = FileManager.default
    let dir = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds")
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    for name in ["drop", "chime", "bubble", "hum", "sunrise", "marimba", "bells", "pulse"] {
      let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(name).wav")
      if let path = Bundle.main.path(forResource: key, ofType: nil) {
        try? fm.copyItem(at: URL(fileURLWithPath: path), to: dir.appendingPathComponent("\(name).wav"))
      }
    }
  }

  // MARK: Flutter bridge

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let reply: (Any?) -> Void = { v in DispatchQueue.main.async { result(v) } }
    switch call.method {
    case "openSetting":
      return requestNotifications(result)
    case "diagnostics":
      return center.getNotificationSettings { s in
        reply(self.text(["platform": "ios", "notifications": s.authorizationStatus == .authorized || s.authorizationStatus == .provisional]))
      }
    case "preview", "stopPreview", "pickSound":
      return result(nil)
    default: break
    }
    queue.async {
      self.settle()
      let args = call.arguments as? JSON ?? [:]
      let body = (call.arguments as? String)?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON } ?? [:]
      let id = call.arguments as? Int ?? 0
      switch call.method {
      case "state": return reply(self.text(self.state()))
      case "history": return reply(self.text(self.history()))
      case "prefs": return reply(self.text(self.db["prefs"] ?? JSON()))
      case "savePrefs": self.db["prefs"] = body
      case "save":
        if let problem = self.save(body) { return reply(FlutterError(code: "invalid", message: problem, details: nil)) }
      case "setEnabled":
        let nid = args["id"] as? String ?? "", on = args["enabled"] as? Bool ?? false
        if on, let n = self.list("nudges").first(where: { $0["id"] as? String == nid }), self.nextFire(n, after: Date()) == nil {
          return reply(FlutterError(code: "invalid", message: "Pick a new date to turn this nudge back on", details: nil))
        }
        self.setNudge(nid) { $0["enabled"] = on; $0["checkedAt"] = self.ms(Date()) }
        if !on { self.cancelWork(nid) }
      case "delete":
        let nid = call.arguments as? String ?? ""
        self.cancelWork(nid)
        self.db["nudges"] = self.list("nudges").filter { $0["id"] as? String != nid }
      case "accept":
        let outcome = self.accept(id)
        self.commit()
        return reply(outcome)
      case "skip": self.skip(id)
      case "testAlarm": self.db["rings"] = self.list("rings") + [self.ring(body, at: Date().addingTimeInterval(15), session: nil, nudge: nil, branch: nil)]
      case "clearHistory":
        let live = Set(self.list("rings").filter { $0["state"] as? String == "SCHEDULED" }.compactMap { $0["sessionId"] as? Int })
        self.db["sessions"] = self.list("sessions").filter { live.contains(self.int($0, "id")) || $0["state"] as? String == "PENDING" }
        self.db["rings"] = self.list("rings").filter { ["SCHEDULED", "SNOOZED"].contains($0["state"] as? String ?? "") }
      case "dismiss", "snooze": break  // Alarms never stay ringing on iOS.
      default: return reply(FlutterMethodNotImplemented)
      }
      self.commit()
      reply(nil)
    }
  }

  private func skip(_ id: Int) {
    edit("rings", id: id) { r in
      let spec = r["spec"] as? JSON ?? [:]
      if self.int(spec, "days") != 0 && r["state"] as? String == "SCHEDULED" {
        r["fireAt"] = self.ms(self.next(after: self.date(r["fireAt"]), hour: self.int(spec, "hour"), minute: self.int(spec, "minute"), days: self.int(spec, "days")))
      } else {
        r["state"] = "CANCELLED"
      }
    }
  }

  private func state() -> JSON {
    let now = Date()
    let nudges = list("nudges").map { n in n.merging(["nextFire": nextFire(n, after: now).map { ms($0) } ?? NSNull()]) { _, b in b } }
    let live = list("rings").filter { ["SCHEDULED", "SNOOZED"].contains($0["state"] as? String ?? "") }.sorted { int($0, "fireAt") < int($1, "fireAt") }
    return ["nudges": nudges, "pending": list("sessions").filter { $0["state"] as? String == "PENDING" }, "alarms": live]
  }

  private func history() -> [JSON] {
    let rings = Dictionary(grouping: list("rings").filter { $0["sessionId"] is Int }) { int($0, "sessionId") }
    return list("sessions").suffix(200).reversed().map { s in s.merging(["alarms": rings[int(s, "id")] ?? []]) { _, b in b } }
  }

  private func text(_ value: Any) -> String {
    (try? JSONSerialization.data(withJSONObject: value)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
  }

  private func requestNotifications(_ result: @escaping FlutterResult) {
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
      DispatchQueue.main.async {
        if !granted, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        self.onChange?()
        result(nil)
      }
    }
  }
}
