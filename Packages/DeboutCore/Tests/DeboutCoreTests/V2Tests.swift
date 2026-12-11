import XCTest
@testable import DeboutCore

final class DeepLinkTests: XCTestCase {
    let hosts: Set<String> = ["debout.app"]

    func testInviteCodeValidation() {
        XCTAssertTrue(InviteCode.isValid("abcde-fghjk"))
        XCTAssertEqual(InviteCode.normalize(" abcde fghjk "), "ABCDEFGHJK")
        XCTAssertFalse(InviteCode.isValid("ABCDEFGHJ0"))   // 0 interdit
        XCTAssertFalse(InviteCode.isValid("ABCDEFGHJ"))    // trop court
        XCTAssertEqual(InviteCode.formatted("abcdefghjk"), "ABCDE-FGHJK")
    }

    func testUniversalLink() {
        XCTAssertEqual(DeepLink.parse(URL(string: "https://debout.app/invite/abcdefghjk")!, allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(DeepLink.parse(URL(string: "https://www.debout.app/invite/ABCDE-FGHJK?utm=wa")!, allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(DeepLink.parse(URL(string: "https://debout.app/invite?code=ABCDEFGHJK")!, allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(DeepLink.parse(URL(string: "https://debout.app/friend/ABCD-EFGH")!, allowedHosts: hosts), .friend(code: "ABCDEFGH"))
    }

    func testRejectsForeignHostsAndBadCodes() {
        XCTAssertNil(DeepLink.parse(URL(string: "https://evil.com/invite/ABCDEFGHJK")!, allowedHosts: hosts))
        XCTAssertNil(DeepLink.parse(URL(string: "https://debout.app.evil.com/invite/ABCDEFGHJK")!, allowedHosts: hosts))
        XCTAssertNil(DeepLink.parse(URL(string: "http://debout.app/invite/ABCDEFGHJK")!, allowedHosts: hosts))
        XCTAssertNil(DeepLink.parse(URL(string: "https://debout.app/invite/'or1=1")!, allowedHosts: hosts))
        XCTAssertNil(DeepLink.parse(URL(string: "https://debout.app/")!, allowedHosts: hosts))
        XCTAssertNil(DeepLink.parse(URL(string: "https://debout.app/admin/ABCDEFGHJK")!, allowedHosts: hosts))
    }

    func testCustomScheme() {
        XCTAssertEqual(DeepLink.parse(URL(string: "debout://invite/ABCDEFGHJK")!, allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(DeepLink.parse(URL(string: "debout://friend/abcdefgh")!, allowedHosts: []), .friend(code: "ABCDEFGH"))
    }

    func testRoundTrip() {
        let link = DeepLink.invite(code: "ABCDEFGHJK")
        XCTAssertEqual(link.universalURL(host: "debout.app")?.absoluteString, "https://debout.app/invite/ABCDEFGHJK")
        XCTAssertEqual(DeepLink.parse(link.universalURL(host: "debout.app")!, allowedHosts: hosts), link)
        XCTAssertEqual(DeepLink.parse(link.appURL!, allowedHosts: hosts), link)
    }

    func testPastedText() {
        XCTAssertEqual(PastedCode.interpret("Rejoins-moi sur DEBOUT : https://debout.app/invite/ABCDEFGHJK 🔥", allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(PastedCode.interpret("abcde-fghjk\n", allowedHosts: hosts), .invite(code: "ABCDEFGHJK"))
        XCTAssertEqual(PastedCode.interpret("abcd-efgh", allowedHosts: hosts), .friend(code: "ABCDEFGH"))
        XCTAssertNil(PastedCode.interpret("bonjour", allowedHosts: hosts))
    }
}

final class VersionTests: XCTestCase {
    func testParsingAndOrder() {
        XCTAssertEqual(AppVersion("1.2"), AppVersion(1, 2, 0))
        XCTAssertEqual(AppVersion("2.0.1-beta"), AppVersion(2, 0, 1))
        XCTAssertNil(AppVersion("abc"))
        XCTAssertNil(AppVersion("1.2.3.4"))
        XCTAssertLessThan(AppVersion(1, 9, 9), AppVersion(1, 10, 0))
    }

    func testUpdatePolicy() {
        let cfg = RemoteAppConfig(apiVersion: 2, minSupportedVersion: "1.1.0", latestVersion: "1.3.0")
        XCTAssertEqual(UpdatePolicy.evaluate(installed: AppVersion(1, 0, 5), config: cfg), .required(minimum: AppVersion(1, 1, 0)))
        XCTAssertEqual(UpdatePolicy.evaluate(installed: AppVersion(1, 2, 0), config: cfg), .recommended(latest: AppVersion(1, 3, 0)))
        XCTAssertEqual(UpdatePolicy.evaluate(installed: AppVersion(1, 3, 0), config: cfg), .upToDate)
        XCTAssertEqual(UpdatePolicy.evaluate(installed: AppVersion(1, 4, 0), config: cfg), .ahead)
        let future = RemoteAppConfig(apiVersion: 3, minSupportedVersion: "1.0.0", latestVersion: "2.0.0")
        XCTAssertEqual(UpdatePolicy.evaluate(installed: AppVersion(1, 3, 0), config: future), .required(minimum: AppVersion(2, 0, 0)))
    }

    func testRemoteConfigDecodingFromServerJSON() throws {
        let json = #"{"api_version":2,"min_supported_version":"1.0.0","latest_version":"1.0.0","app_store_url":null,"maintenance_message":null,"features":{"invites":false},"updated_at":"2026-12-12T00:00:00Z"}"#
        let cfg = try JSONDecoder().decode(RemoteAppConfig.self, from: Data(json.utf8))
        XCTAssertFalse(cfg.isEnabled("invites"))
        XCTAssertTrue(cfg.isEnabled("unknown_feature"))
        let minimal = try JSONDecoder().decode(RemoteAppConfig.self, from: Data("{}".utf8))
        XCTAssertEqual(minimal.apiVersion, 1)
    }
}

final class MissionV2Tests: XCTestCase {
    func testEveryMissionIsDescribed() {
        for k in MissionKind.allCases {
            XCTAssertFalse(k.title.isEmpty)
            XCTAssertFalse(k.validationDescription.isEmpty)
            XCTAssertFalse(k.targetOptions.isEmpty)
            // Toute validation non robuste doit expliquer sa faille.
            if k.reliability < .strong { XCTAssertNotNil(k.knownLimitation, "\(k)") }
            XCTAssertTrue(MissionCategory.allCases.contains { $0.kinds.contains(k) })
        }
        XCTAssertEqual(MissionKind.pushups.reliability, .weak)
        XCTAssertTrue(MissionKind.barcode.needsReference)
    }

    func testPresets() {
        XCTAssertEqual(MissionConfig.preset(.pushups, level: .easy).target, 10)
        XCTAssertEqual(MissionConfig.preset(.pushups, level: .hard).target, 30)
        XCTAssertEqual(MissionConfig.preset(.math, level: .hard).difficulty, .hard)
        XCTAssertEqual(MissionConfig.preset(.qrCode, level: .hard).target, 1)
    }

    func testMinimumDurationsMirrorServer() {
        // Valeurs de min_mission_seconds (migration v2).
        XCTAssertEqual(MissionConfig(kind: .pushups, target: 30).minimumPlausibleSeconds, 30)
        XCTAssertEqual(MissionConfig(kind: .steps, target: 1000).minimumPlausibleSeconds, 330, accuracy: 0.001)
        XCTAssertEqual(MissionConfig(kind: .memory, target: 5).minimumPlausibleSeconds, 15)
        XCTAssertEqual(MissionConfig(kind: .barcode).minimumPlausibleSeconds, 5)
    }

    func testServerDecodesNewKinds() throws {
        let m = try JSONDecoder().decode(MissionConfig.self, from: Data(#"{"kind":"memory"}"#.utf8))
        XCTAssertEqual(m.target, 3)
    }

    func testMemoryChallenge() {
        var a = MemoryChallenge(rounds: 2, difficulty: .easy, seed: 42)
        let b = MemoryChallenge(rounds: 2, difficulty: .easy, seed: 42)
        XCTAssertEqual(a.sequence, b.sequence)              // déterministe
        XCTAssertEqual(a.currentLength, 3)
        for i in 1..<a.sequence.count { XCTAssertNotEqual(a.sequence[i], a.sequence[i - 1]) }

        // Une erreur remet l'entrée à zéro sans progresser.
        let wrong = (a.sequence[0] + 1) % MemoryChallenge.gridSize
        XCTAssertEqual(a.tap(wrong), .mistake)
        XCTAssertEqual(a.completedRounds, 0)
        XCTAssertEqual(a.mistakes, 1)

        let first = a.sequence
        for (i, c) in first.enumerated() {
            XCTAssertEqual(a.tap(c), i == first.count - 1 ? .sequenceDone : .correct)
        }
        XCTAssertEqual(a.currentLength, 4)                  // séquence plus longue
        let second = a.sequence
        for c in second.dropLast() { XCTAssertEqual(a.tap(c), .correct) }
        XCTAssertEqual(a.tap(second.last!), .finished)
        XCTAssertTrue(a.isFinished)
    }
}

final class CompetitionV2Tests: XCTestCase {
    func testTiesShareRank() {
        let t = Date(timeIntervalSince1970: 1_000)
        let ids = (0..<4).map { _ in UUID() }
        let results = [
            ParticipantResult(userID: ids[0], username: "a", status: .completed, completedAt: t),
            ParticipantResult(userID: ids[1], username: "b", status: .completed, completedAt: t),
            ParticipantResult(userID: ids[2], username: "c", status: .completed, completedAt: t.addingTimeInterval(5)),
            ParticipantResult(userID: ids[3], username: "d", status: .abandoned),
        ]
        let r = CompetitionRules.ranks(results)
        XCTAssertEqual(r[ids[0]], 1); XCTAssertEqual(r[ids[1]], 1); XCTAssertEqual(r[ids[2]], 3)
        XCTAssertNil(r[ids[3]])
        XCTAssertEqual(CompetitionRules.liveRanking(results).last?.userID, ids[3])
    }

    func testAbandonIsFinal() {
        let t = Date()
        let r = [ParticipantResult(userID: UUID(), username: "a", status: .abandoned),
                 ParticipantResult(userID: UUID(), username: "b", status: .completed, completedAt: t)]
        XCTAssertTrue(CompetitionRules.isRoundOver(r, alarmAt: t, now: t))
    }

    func testDisconnected() {
        let now = Date()
        XCTAssertTrue(CompetitionRules.isDisconnected(lastSeen: now.addingTimeInterval(-120), status: .inProgress, now: now))
        XCTAssertFalse(CompetitionRules.isDisconnected(lastSeen: now.addingTimeInterval(-30), status: .inProgress, now: now))
        XCTAssertFalse(CompetitionRules.isDisconnected(lastSeen: now.addingTimeInterval(-600), status: .completed, now: now))
        XCTAssertFalse(CompetitionRules.isDisconnected(lastSeen: nil, status: .sleeping, now: now))
    }
}

final class AlarmPlanningTests: XCTestCase {
    let paris = TimeZone(identifier: "Europe/Paris")!
    let london = TimeZone(identifier: "Europe/London")!
    let ny = TimeZone(identifier: "America/New_York")!

    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testUpcomingAcrossDST() {
        // Paris passe à l'heure d'été le 29/03/2026 : 07:00 reste 07:00 locale.
        let clock = CompetitionClock(hour: 7, minute: 0, weekdays: [], timeZone: paris)
        XCTAssertEqual(clock.upcoming(after: date("2026-03-28T07:00:00Z"), count: 1), [date("2026-03-29T05:00:00Z")])
        XCTAssertEqual(clock.upcoming(after: date("2026-03-27T12:00:00Z"), count: 1), [date("2026-03-28T06:00:00Z")])
    }

    func testDeviceRuleSameZone() {
        let clock = CompetitionClock(hour: 7, minute: 15, weekdays: Weekday.weekdays, timeZone: paris)
        let rule = clock.deviceRule(in: paris, from: date("2026-03-20T12:00:00Z"))
        XCTAssertEqual(rule?.hour, 7); XCTAssertEqual(rule?.minute, 15); XCTAssertEqual(rule?.weekdays, Weekday.weekdays)
    }

    func testDeviceRuleShiftsHourAndWeekday() {
        // 00:30 à Paris = 23:30 la veille à Londres (même régime d'heure d'été).
        let clock = CompetitionClock(hour: 0, minute: 30, weekdays: [.monday], timeZone: paris)
        let rule = clock.deviceRule(in: london, from: date("2026-06-01T12:00:00Z"))
        XCTAssertEqual(rule?.hour, 23); XCTAssertEqual(rule?.weekdays, [.sunday])
    }

    func testDeviceRuleNilWhenDSTDiffers() {
        // Les USA changent d'heure le 08/03, l'Europe le 29/03 : décalage variable → dates fixes.
        let clock = CompetitionClock(hour: 7, minute: 0, weekdays: Set(Weekday.allCases), timeZone: paris)
        XCTAssertNil(clock.deviceRule(in: ny, from: date("2026-03-01T12:00:00Z")))
        let alarm = WakeAlarm(hour: 7, minute: 0, weekdays: Set(Weekday.allCases))
        let spec = AlarmSpec.make(for: alarm, competition: clock, device: ny, now: date("2026-03-01T12:00:00Z"))
        guard case .fixed(let dates)? = spec?.timing else { return XCTFail("dates fixes attendues") }
        XCTAssertEqual(dates.count, 6)
        XCTAssertEqual(dates.first, date("2026-03-02T06:00:00Z"))
    }

    func testSoloAlarmIsRecurringAndDisabledIsNil() {
        var alarm = WakeAlarm(hour: 6, minute: 45, weekdays: [.monday])
        let spec = AlarmSpec.make(for: alarm, competition: nil, device: paris, now: Date())
        XCTAssertEqual(spec?.timing, .recurring(hour: 6, minute: 45, weekdays: [.monday]))
        alarm.isEnabled = false
        XCTAssertNil(AlarmSpec.make(for: alarm, competition: nil, device: paris, now: Date()))
    }

    func testAlarmUsesCompetitionTimeZone() {
        let alarm = WakeAlarm(hour: 7, minute: 0, weekdays: [], competitionID: UUID(), timeZoneID: "Europe/Paris")
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        // Même avec un calendrier d'appareil en UTC, 07:00 Paris (hiver) = 06:00 UTC.
        XCTAssertEqual(AlarmSchedule.nextFireDate(for: alarm, after: date("2026-01-10T00:00:00Z"), calendar: utc), date("2026-01-10T06:00:00Z"))
        XCTAssertEqual(AlarmSchedule.lastFireDate(for: alarm, onOrBefore: date("2026-01-10T06:30:00Z"), lookback: 3600, calendar: utc),
                       date("2026-01-10T06:00:00Z"))
        let spec = AlarmSpec.make(for: alarm, device: TimeZone(identifier: "UTC")!, now: date("2026-01-10T00:00:00Z"))
        XCTAssertEqual(spec?.timing, .recurring(hour: 6, minute: 0, weekdays: []))
    }

    func testDerivedSystemIDs() {
        let id = UUID()
        let spec = AlarmSpec(alarmID: id, timing: .fixed([Date(), Date().addingTimeInterval(86_400)]), title: "x", sound: .pulse)
        XCTAssertEqual(spec.systemIDs.count, 2)
        XCTAssertEqual(Set(spec.systemIDs).count, 2)
        XCTAssertFalse(spec.systemIDs.contains(id))
        XCTAssertEqual(AlarmSpec.derivedID(id, index: 0), AlarmSpec.derivedID(id, index: 0))
    }

    func testOldAlarmJSONStillDecodes() throws {
        let old = try JSONEncoder().encode(WakeAlarm())
        var dict = try JSONSerialization.jsonObject(with: old) as! [String: Any]
        dict.removeValue(forKey: "timeZoneID")
        let a = try JSONDecoder().decode(WakeAlarm.self, from: JSONSerialization.data(withJSONObject: dict))
        XCTAssertNil(a.timeZoneID)
    }

    func testSyncPlan() {
        let a = AlarmSpec(alarmID: UUID(), timing: .recurring(hour: 7, minute: 0, weekdays: []), title: "A", sound: .aurore)
        var b = AlarmSpec(alarmID: UUID(), timing: .recurring(hour: 8, minute: 0, weekdays: []), title: "B", sound: .pulse)
        let gone = UUID()
        let scheduled = [a.alarmID: a.fingerprint, b.alarmID: b.fingerprint, gone: "x"]

        // Rien n'a changé : on ne touche à rien.
        var plan = AlarmSyncPlan.make(desired: [a, b], scheduled: [a.alarmID: a.fingerprint, b.alarmID: b.fingerprint],
                                      presentInSystem: [a.alarmID, b.alarmID])
        XCTAssertTrue(plan.toSchedule.isEmpty); XCTAssertTrue(plan.toCancel.isEmpty)

        // B modifié, un réveil supprimé.
        b.sound = .clairon
        plan = AlarmSyncPlan.make(desired: [a, b], scheduled: scheduled, presentInSystem: [a.alarmID, b.alarmID, gone])
        XCTAssertEqual(plan.unchanged, [a.alarmID])
        XCTAssertEqual(plan.toSchedule.map(\.alarmID), [b.alarmID])
        XCTAssertEqual(Set(plan.toCancel), [b.alarmID, gone])

        // A disparu du système (date consommée, réinstallation) : reprogrammé.
        plan = AlarmSyncPlan.make(desired: [a], scheduled: [a.alarmID: a.fingerprint], presentInSystem: [])
        XCTAssertEqual(plan.toSchedule.map(\.alarmID), [a.alarmID])

        // Alarme inconnue présente dans le système : annulée.
        let orphan = UUID()
        plan = AlarmSyncPlan.make(desired: [], scheduled: [:], presentInSystem: [orphan])
        XCTAssertEqual(plan.toCancel, [orphan])
    }
}
