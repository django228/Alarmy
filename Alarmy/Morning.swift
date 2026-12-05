import SwiftUI
import CoreMotion
import BackgroundTasks

struct Plan: Codable {
    var hour = 7
    var minute = 30
    var days = Set(1...7)
    var since = Date()
}

extension Date {
    var clock: String { formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "ru_RU"))) }
    var dayKey: String {
        let c = Calendar.current.dateComponents([.year,.month,.day], from: self)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

struct Sample: Codable, Identifiable {
    let end: Int
    let steps: Int?
    let meters: Double?
    let floors: Int?
    let walking: Bool?
    let readAt: Date
    var watchSteps: Int?
    var phoneMinute: Bool?
    var id: Int { end }
    var observed: Bool { steps != nil || walking != nil || watchSteps != nil || phoneMinute == true }
    var active: Bool {
        ((steps ?? 0) >= 20 && ((meters ?? 0) >= 10 || (floors ?? 0) > 0 || walking == true)) || (watchSteps ?? 0) >= 20
    }
}
struct Morning: Codable, Identifiable {
    let target: Date
    var samples: [Sample] = []
    var id: Date { target }
    var finish: Date? {
        var movementWindows = 0
        var phoneUsed = false
        for sample in samples.sorted(by: { $0.end < $1.end }) {
            if sample.active { movementWindows += 1 }
            phoneUsed = phoneUsed || sample.phoneMinute == true
            if movementWindows >= 2 || (movementWindows >= 1 && phoneUsed) {
                return target.addingTimeInterval(Double(sample.end * 60))
            }
        }
        return nil
    }
    var status: String {
        if finish != nil { return "Подъём вероятен" }
        if samples.contains(where: { $0.phoneMinute == true }) { return "iPhone использовался" }
        if samples.contains(where: \.active) { return "Есть движение" }
        if samples.contains(where: \.observed) { return "Мало признаков" }
        return "Нет данных"
    }
}

@MainActor final class Journal: ObservableObject {
    static let taskID = "app.alarmy.morning.refresh"
    static let shared = Journal()
    @Published var plans: [Plan]
    @Published var entries: [Morning]
    @Published var issue = ""
    var plan: Plan { plans.last ?? Plan() }
    private let meter = CMPedometer()
    private let activity = CMMotionActivityManager()
    private var running = false
    init() {
        let defaults = UserDefaults.standard
        plans = defaults.data(forKey: "schedules").flatMap { try? JSONDecoder().decode([Plan].self, from: $0) } ?? []
        entries = defaults.data(forKey: "windows").flatMap { try? JSONDecoder().decode([Morning].self, from: $0) } ?? []
    }
    func save(_ value: Plan) async {
        var next = value
        next.since = Date()
        plans.append(next)
        Sources.shared.configure(self)
        UserDefaults.standard.set(try? JSONEncoder().encode(plans), forKey: "schedules")
        if !next.days.isEmpty {
            // The first user-initiated read lets iOS present Motion & Fitness consent.
            _ = await read(start: Date().addingTimeInterval(-60), end: Date(), minute: 0)
        }
        await collect()
    }
    func target(on day: Date) -> Date? {
        let cal = Calendar.current
        for (index, p) in plans.enumerated().reversed() {
            guard p.days.contains(cal.component(.weekday, from: day)),
                  let time = cal.date(bySettingHour: p.hour, minute: p.minute, second: 0, of: day),
                  time >= p.since, index+1 == plans.count || time < plans[index+1].since else { continue }
            return time
        }
        return nil
    }
    func schedule() {
        let now = Date()
        let next = (-1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: now) }
            .compactMap { target(on: $0) }.flatMap { date in [5,10,30].map { date.addingTimeInterval(Double($0 * 60)) } }
            .filter { $0 > now }.min()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskID)
        guard let next else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = next
        do { try BGTaskScheduler.shared.submit(request) }
        catch { issue = "Фоновое обновление недоступно. Окна будут обработаны при открытии приложения." }
    }
    private func read(start: Date, end: Date, minute: Int) async -> Sample {
        var data: CMPedometerData?
        if CMPedometer.isStepCountingAvailable() {
            data = await withCheckedContinuation { result in
                meter.queryPedometerData(from: start, to: end) { value, _ in result.resume(returning: value) }
            }
        }
        var walking: Bool?
        if !Task.isCancelled, CMMotionActivityManager.isActivityAvailable() {
            let values: [CMMotionActivity]? = await withCheckedContinuation { result in
                activity.queryActivityStarting(from: start, to: end, to: .main) { value, _ in result.resume(returning: value) }
            }
            if let values, !values.isEmpty { walking = values.contains { ($0.walking || $0.running) && $0.confidence != .low } }
        }
        return Sample(end: minute, steps: data?.numberOfSteps.intValue, meters: data?.distance?.doubleValue,
                      floors: data?.floorsAscended?.intValue, walking: walking, readAt: Date())
    }
    func collect() async {
        guard !running else { return }
        running = true
        defer { running = false; schedule() }
        let now = Date()
        for delta in 0...7 {
            guard !Task.isCancelled, let day = Calendar.current.date(byAdding: .day, value: -delta, to: now),
                  let target = target(on: day), now.timeIntervalSince(target) <= 7*86400 else { continue }
            for (start,end) in [(0,5),(5,10),(10,30)] {
                let stop = target.addingTimeInterval(Double(end*60))
                guard !Task.isCancelled, stop <= now else { break }
                let previous = entries.first(where: { $0.target == target })?.samples.first { $0.end == end }
                let begin = target.addingTimeInterval(Double(start*60))
                let phone = UsageStamp.arrival(target).map { $0 > begin && $0 <= stop } == true
                let refreshWatch = Sources.shared.health && (previous.map { now.timeIntervalSince($0.readAt) >= (delta < 2 ? 900 : 21600) } ?? true)
                if let previous, !refreshWatch, (!phone || previous.phoneMinute == true),
                   (previous.walking != nil && previous.steps != nil || now.timeIntervalSince(previous.readAt) < 900) { continue }
                let sample = await read(start: begin, end: stop, minute: end)
                let watch = await Sources.shared.watchSteps(from: begin, to: stop)
                guard !Task.isCancelled else { return }
                if !entries.contains(where: { $0.target == target }) { entries.append(Morning(target: target)) }
                guard let index = entries.firstIndex(where: { $0.target == target }) else { continue }
                let merged = Sample(end: end, steps: sample.steps ?? previous?.steps, meters: sample.meters ?? previous?.meters,
                                    floors: sample.floors ?? previous?.floors, walking: sample.walking ?? previous?.walking, readAt: sample.readAt,
                                    watchSteps: watch ?? previous?.watchSteps, phoneMinute: phone || previous?.phoneMinute == true)
                entries[index].samples.removeAll { $0.end == end }
                entries[index].samples.append(merged)
                UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: "windows")
            }
        }
    }
}
