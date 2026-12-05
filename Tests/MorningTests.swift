import XCTest
@testable import Alarmy

final class MorningTests: XCTestCase {
    let target = Date(timeIntervalSince1970: 1_800_000_000)

    func sample(_ minute: Int, steps: Int? = nil, distance: Double? = nil,
                watch: Int? = nil, phone: Bool = false) -> Sample {
        Sample(end: minute, steps: steps, meters: distance, floors: nil, walking: nil,
               readAt: target.addingTimeInterval(7200), watchSteps: watch, phoneMinute: phone)
    }

    func testMissingAndStationaryReadingsAreDistinct() {
        XCTAssertEqual(Morning(target: target, samples: [sample(5)]).status, "Нет данных")
        XCTAssertEqual(Morning(target: target, samples: [sample(5, steps: 0)]).status, "Мало признаков")
    }

    func testPhoneUseAloneDoesNotConfirmGettingUp() {
        let day = Morning(target: target, samples: [sample(5, phone: true)])
        XCTAssertEqual(day.status, "iPhone использовался")
        XCTAssertNil(day.finish)
    }

    func testPhoneAndWatchCanConfirmWithoutPhoneSteps() {
        let day = Morning(target: target, samples: [sample(5, phone: true), sample(10, watch: 20)])
        XCTAssertEqual(day.finish, target.addingTimeInterval(600))
    }

    func testBothMotionSourcesInOneWindowCountOnce() {
        let day = Morning(target: target, samples: [sample(5, steps: 20, distance: 10, watch: 20)])
        XCTAssertNil(day.finish)
        XCTAssertEqual(day.status, "Есть движение")
    }

    func testBackfillUsesWindowOrderAndThresholds() {
        let day = Morning(target: target, samples: [sample(30, watch: 20), sample(5, steps: 19, distance: 12),
                                                   sample(10, steps: 20, distance: 10)])
        XCTAssertEqual(day.finish, target.addingTimeInterval(1800))
    }

    func testOldJournalLoadsWithoutOptionalSources() throws {
        let data = Data(#"{"target":0,"samples":[{"end":5,"steps":24,"walking":true,"readAt":300}]}"#.utf8)
        let day = try JSONDecoder().decode(Morning.self, from: data)
        XCTAssertEqual(day.status, "Есть движение")
        XCTAssertNil(day.samples.first?.watchSteps)
        XCTAssertNil(day.samples.first?.phoneMinute)
    }

    @MainActor func testOnlyEffectiveScheduleAndSelectedWeekdayApply() throws {
        let cal = Calendar.current
        let start = cal.startOfDay(for: target)
        let journal = Journal()
        journal.plans = [Plan(hour: 7, minute: 30, days: [cal.component(.weekday, from: start)], since: start)]
        XCTAssertEqual(journal.target(on: start), cal.date(bySettingHour: 7, minute: 30, second: 0, of: start))
        XCTAssertNil(journal.target(on: try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: start))))
        journal.plans.append(Plan(days: [], since: start.addingTimeInterval(60)))
        XCTAssertNil(journal.target(on: start))
    }
}
