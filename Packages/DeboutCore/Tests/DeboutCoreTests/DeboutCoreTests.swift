import XCTest
@testable import DeboutCore

final class ScheduleTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testOneShotLaterToday() {
        // Jeudi 10 déc. 2026, 06:00 → réveil 07:00 le même jour.
        let next = AlarmSchedule.nextFireDate(hour: 7, minute: 0, weekdays: [], after: date(2026, 12, 10, 6, 0), calendar: cal)
        XCTAssertEqual(next, date(2026, 12, 10, 7, 0))
    }

    func testOneShotTomorrowWhenPassed() {
        let next = AlarmSchedule.nextFireDate(hour: 7, minute: 0, weekdays: [], after: date(2026, 12, 10, 7, 0), calendar: cal)
        XCTAssertEqual(next, date(2026, 12, 11, 7, 0))
    }

    func testWeekdaysSkipWeekend() {
        // Vendredi 11 déc. 2026 08:00 → prochain jour ouvré = lundi 14.
        let next = AlarmSchedule.nextFireDate(hour: 7, minute: 30, weekdays: Weekday.weekdays, after: date(2026, 12, 11, 8, 0), calendar: cal)
        XCTAssertEqual(next, date(2026, 12, 14, 7, 30))
    }

    func testLastFireDetection() {
        let now = date(2026, 12, 10, 7, 20)
        let last = AlarmSchedule.lastFireDate(hour: 7, minute: 0, weekdays: Weekday.weekdays, onOrBefore: now, lookback: 3600, calendar: cal)
        XCTAssertEqual(last, date(2026, 12, 10, 7, 0))
        let tooLate = AlarmSchedule.lastFireDate(hour: 7, minute: 0, weekdays: Weekday.weekdays, onOrBefore: date(2026, 12, 10, 9, 0), lookback: 3600, calendar: cal)
        XCTAssertNil(tooLate)
    }

    func testDisabledAlarmHasNoNextDate() {
        let alarm = WakeAlarm(isEnabled: false)
        XCTAssertNil(AlarmSchedule.nextFireDate(for: alarm, after: Date(), calendar: cal))
    }

    func testRoundDay() {
        XCTAssertEqual(AlarmSchedule.roundDay(for: date(2026, 1, 5, 7, 0), calendar: cal), "2026-01-05")
    }

    func testWeekdaySummary() {
        XCTAssertEqual(Weekday.summary(Weekday.weekdays), "En semaine")
        XCTAssertEqual(Weekday.summary(Set(Weekday.allCases)), "Tous les jours")
        XCTAssertEqual(Weekday.summary([.sunday, .monday]), "Lun Dim")
    }
}

final class MissionTests: XCTestCase {
    func testMathSeriesIsDeterministicAndCorrect() {
        let a = MathProblemFactory.series(count: 5, difficulty: .hard, seed: 42)
        let b = MathProblemFactory.series(count: 5, difficulty: .hard, seed: 42)
        XCTAssertEqual(a, b)
        for p in a {
            let parts = p.text.components(separatedBy: " ")
            let x = Int(parts[0])!, y = Int(parts[2])!, z = Int(parts[4])!
            XCTAssertEqual(x * y - z, p.answer)
            XCTAssertTrue(p.check(" \(p.answer) "))
            XCTAssertFalse(p.check("\(p.answer + 1)"))
        }
    }

    func testShakeCounterNeedsReleaseBetweenPeaks() {
        var c = ShakeCounter()
        c.add(magnitude: 2.5, at: 0.0)
        c.add(magnitude: 2.6, at: 0.2)   // pas de relâchement → ignoré
        c.add(magnitude: 1.0, at: 0.3)
        c.add(magnitude: 2.4, at: 0.5)
        c.add(magnitude: 1.0, at: 0.55)
        c.add(magnitude: 2.4, at: 0.6)   // trop rapproché (<0.12 s) → ignoré
        XCTAssertEqual(c.count, 2)
    }

    func testSquatCounter() {
        var c = ThresholdRepCounter.squats()
        let angles: [Double] = [170, 140, 100, 95, 130, 160, 170, 105, 165]
        for (i, a) in angles.enumerated() { c.add(a, at: Double(i) * 0.5) }
        XCTAssertEqual(c.count, 2)
        // Demi-squat qui ne descend pas assez : non compté.
        c.add(130, at: 10); c.add(170, at: 11)
        XCTAssertEqual(c.count, 2)
    }

    func testProximityCounterRejectsTaps() {
        var c = ProximityRepCounter()
        c.add(isNear: true, at: 0.0); c.add(isNear: false, at: 0.4)      // 1 pompe
        c.add(isNear: true, at: 0.5); c.add(isNear: false, at: 0.55)     // trop bref → non
        c.add(isNear: true, at: 0.6); c.add(isNear: false, at: 0.9)      // trop tôt (<0.7 s depuis la dernière) → non
        c.add(isNear: true, at: 1.6); c.add(isNear: false, at: 1.9)      // 2e pompe
        XCTAssertEqual(c.count, 2)
    }

    func testStepTrackerNeverDecreases() {
        var t = StepGoalTracker(goal: 500)
        t.update(cumulativeSteps: 300)
        t.update(cumulativeSteps: 200)
        XCTAssertEqual(t.steps, 300)
        t.update(cumulativeSteps: 512)
        XCTAssertTrue(t.isReached)
    }

    func testGeometryAngle() {
        let a = Geometry.angle(Point2D(x: 0, y: 1), Point2D(x: 0, y: 0), Point2D(x: 1, y: 0))!
        XCTAssertEqual(a, 90, accuracy: 0.0001)
        let straight = Geometry.angle(Point2D(x: 0, y: 1), Point2D(x: 0, y: 0), Point2D(x: 0, y: -1))!
        XCTAssertEqual(straight, 180, accuracy: 0.0001)
        XCTAssertNil(Geometry.angle(Point2D(x: 0, y: 0), Point2D(x: 0, y: 0), Point2D(x: 1, y: 0)))
    }

    func testProgressCannotBeValidatedBeforeTarget() {
        var p = MissionProgress(mission: MissionConfig(kind: .pushups, target: 10))
        p.update(current: 9)
        XCTAssertFalse(p.markValidated(by: .proximitySensor))
        XCTAssertFalse(p.isValidated)
        p.update(current: 4) // ne régresse pas
        XCTAssertEqual(p.current, 9)
        p.update(current: 15) // plafonné
        XCTAssertEqual(p.current, 10)
        XCTAssertTrue(p.markValidated(by: .proximitySensor))
        XCTAssertEqual(p.validatedBy, .proximitySensor)
    }

    func testReferenceMissionsNeedReference() {
        XCTAssertFalse(MissionConfig(kind: .qrCode).isReady)
        XCTAssertTrue(MissionConfig(kind: .qrCode, referenceID: "abc").isReady)
        XCTAssertTrue(MissionConfig(kind: .math).isReady)
    }

    func testPhotoMatch() {
        XCTAssertTrue(PhotoMatch.isMatch(distance: 0.3))
        XCTAssertFalse(PhotoMatch.isMatch(distance: 0.9))
        XCTAssertFalse(PhotoMatch.isMatch(distance: .nan))
    }
}

final class CompetitionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testMissionResolution() {
        let comp = MissionConfig(kind: .math, target: 5)
        let mine = MissionConfig(kind: .steps, target: 500)
        let assigned = MissionConfig(kind: .pushups, target: 20)
        XCTAssertEqual(CompetitionRules.resolveMission(mode: .firstWins, competitionMission: comp, assignedMission: assigned, personalMission: mine), mine)
        XCTAssertEqual(CompetitionRules.resolveMission(mode: .sameMission, competitionMission: comp, assignedMission: assigned, personalMission: mine), comp)
        XCTAssertEqual(CompetitionRules.resolveMission(mode: .custom, competitionMission: comp, assignedMission: assigned, personalMission: mine), assigned)
        XCTAssertEqual(CompetitionRules.resolveMission(mode: .custom, competitionMission: comp, assignedMission: nil, personalMission: mine), comp)
    }

    func testLiveRanking() {
        let a = ParticipantResult(userID: UUID(), username: "alice", status: .completed, completedAt: t0.addingTimeInterval(120))
        let b = ParticipantResult(userID: UUID(), username: "bob", status: .completed, completedAt: t0.addingTimeInterval(60))
        let c = ParticipantResult(userID: UUID(), username: "chloe", status: .inProgress, wokeAt: t0, progress: 0.8)
        let d = ParticipantResult(userID: UUID(), username: "dan", status: .inProgress, wokeAt: t0, progress: 0.2)
        let e = ParticipantResult(userID: UUID(), username: "eve", status: .sleeping)
        let ranked = CompetitionRules.liveRanking([e, d, a, c, b]).map(\.username)
        XCTAssertEqual(ranked, ["bob", "alice", "chloe", "dan", "eve"])
        XCTAssertEqual(CompetitionRules.winner(of: [a, b, c])?.username, "bob")
    }

    func testRoundOver() {
        let done = ParticipantResult(userID: UUID(), username: "a", status: .completed)
        let sleeping = ParticipantResult(userID: UUID(), username: "b", status: .sleeping)
        XCTAssertFalse(CompetitionRules.isRoundOver([done, sleeping], alarmAt: t0, now: t0.addingTimeInterval(600)))
        XCTAssertTrue(CompetitionRules.isRoundOver([done, sleeping], alarmAt: t0, now: t0.addingTimeInterval(7_200)))
        XCTAssertTrue(CompetitionRules.isRoundOver([done], alarmAt: t0, now: t0))
    }

    func testLeaderboard() {
        let x = LeaderboardEntry(userID: UUID(), username: "x", wins: 3, rounds: 10, completions: 9, xp: 500)
        let y = LeaderboardEntry(userID: UUID(), username: "y", wins: 3, rounds: 5, completions: 5, xp: 200)
        let z = LeaderboardEntry(userID: UUID(), username: "z", wins: 5, rounds: 20, completions: 10, xp: 100)
        XCTAssertEqual(LeaderboardEntry.ranked([x, y, z]).map(\.username), ["z", "y", "x"])
    }
}

final class ProgressionTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }()

    func day(_ d: Int, _ h: Int = 7) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }

    func testLevelCurve() {
        XCTAssertEqual(Level.from(xp: 0).number, 1)
        XCTAssertEqual(Level.from(xp: 99).number, 1)
        XCTAssertEqual(Level.from(xp: 100).number, 2)
        XCTAssertEqual(Level.from(xp: 250).number, 3)
        XCTAssertEqual(Level.from(xp: 449).number, 3)
        let l = Level.from(xp: 175)
        XCTAssertEqual(l.xpIntoLevel, 75)
        XCTAssertEqual(l.xpForNextLevel, 150)
    }

    func testStatsAndStreaks() {
        let m = MissionConfig(kind: .math)
        let records = [
            WakeRecord(alarmAt: day(1), completedAt: day(1).addingTimeInterval(100), mission: m, rank: 1, participants: 2),
            WakeRecord(alarmAt: day(2), completedAt: day(2).addingTimeInterval(400), mission: m, rank: 2, participants: 2),
            WakeRecord(alarmAt: day(3), completedAt: nil, mission: m),
            WakeRecord(alarmAt: day(4), completedAt: day(4).addingTimeInterval(60), mission: m),
            WakeRecord(alarmAt: day(5), completedAt: day(5).addingTimeInterval(60), mission: m),
            WakeRecord(alarmAt: day(6), completedAt: day(6).addingTimeInterval(60), mission: m),
        ]
        let s = WakeStats.compute(from: records, now: day(7, 12), calendar: cal)
        XCTAssertEqual(s.total, 6)
        XCTAssertEqual(s.successes, 5)
        XCTAssertEqual(s.wins, 1)
        XCTAssertEqual(s.losses, 1)
        XCTAssertEqual(s.bestStreak, 3)
        XCTAssertEqual(s.currentStreak, 3)
        XCTAssertEqual(s.winRate, 0.5)
        // XP : j1 20+50+15 ; j2 20+2 ; j3 0 ; j4 20+15 ; j5 20+15+2 ; j6 20+15+4
        XCTAssertEqual(s.xp, 85 + 22 + 0 + 35 + 37 + 39)

        let later = WakeStats.compute(from: records, now: day(10), calendar: cal)
        XCTAssertEqual(later.currentStreak, 0, "la série s'éteint après un jour sans réveil")
    }

    func testUnlocks() {
        let u = Unlocks.newlyUnlocked(from: 1, to: 4)
        XCTAssertEqual(u.accessories, [.glasses, .headphones])
        XCTAssertEqual(u.decorations, [.rug, .poster])
        XCTAssertFalse(Unlocks.isUnlocked(.crown, level: 9))
    }
}

final class FriendCodeTests: XCTestCase {
    func testNormalizeAndValidate() {
        XCTAssertTrue(FriendCode.isValid("abcd-efgh"))
        XCTAssertFalse(FriendCode.isValid("ABCD-EFG0"), "0 est exclu")
        XCTAssertEqual(FriendCode.formatted(" abcd efgh "), "ABCD-EFGH")
        var rng = SeededGenerator(seed: 7)
        for _ in 0..<50 { XCTAssertTrue(FriendCode.isValid(FriendCode.random(using: &rng))) }
    }

    func testUsername() {
        XCTAssertTrue(Username.isValid("liam_b"))
        XCTAssertFalse(Username.isValid("li"))
        XCTAssertFalse(Username.isValid("liam bonnet"))
        XCTAssertFalse(Username.isValid("élodie"))
    }

    func testHexColor() {
        let c = HexColor("#FF8000").rgb
        XCTAssertEqual(c.r, 1); XCTAssertEqual(c.g, 128.0 / 255); XCTAssertEqual(c.b, 0)
        XCTAssertEqual(HexColor("nope").rgb.r, 0)
    }

    func testCodableRoundTrip() throws {
        let alarm = WakeAlarm(hour: 6, minute: 45, weekdays: [.monday, .friday], mission: MissionConfig(kind: .squats, target: 20), locksApps: true)
        let data = try JSONEncoder().encode(alarm)
        XCTAssertEqual(try JSONDecoder().decode(WakeAlarm.self, from: data), alarm)
        XCTAssertEqual(try JSONDecoder().decode(CompetitionMode.self, from: Data("\"same_mission\"".utf8)), .sameMission)
    }
}

final class DecodingTests: XCTestCase {
    func testMissionConfigTolerantDecoding() throws {
        let m = try JSONDecoder().decode(MissionConfig.self, from: Data(#"{"kind":"pushups"}"#.utf8))
        XCTAssertEqual(m.kind, .pushups)
        XCTAssertEqual(m.target, 10)
        XCTAssertEqual(m.difficulty, .medium)
        XCTAssertThrowsError(try JSONDecoder().decode(MissionConfig.self, from: Data(#"{"target":3}"#.utf8)))
    }
}
