import SwiftUI
import HealthKit
import FamilyControls
import DeviceActivity

@MainActor final class Sources: ObservableObject {
    static let shared = Sources()
    private let store = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)
    private let center = DeviceActivityCenter()
    @Published var health = UserDefaults.standard.bool(forKey: "haylou.enabled")
    @Published var screen = false
    @Published var message = ""
    var healthAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func setHealth(_ enabled: Bool) async {
        if enabled {
            do {
                guard healthAvailable else { message = "Apple Здоровье недоступно на этом устройстве."; return }
                try await store.requestAuthorization(toShare: [], read: [stepType])
            } catch { message = error.localizedDescription; return }
        }
        health = enabled
        UserDefaults.standard.set(enabled, forKey: "haylou.enabled")
        if enabled { message = "В Haylou Fun включите запись шагов в Apple Здоровье. Синхронизируйте часы после подъёма." }
    }

    func watchSteps(from start: Date, to end: Date) async -> Int? {
        guard health, healthAvailable else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate, .strictEndDate])
        return await withCheckedContinuation { result in
            let query = HKSampleQuery(sampleType: stepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                let rows = (samples as? [HKQuantitySample] ?? []).filter { row in
                    let source = row.sourceRevision.source
                    let labels = [source.name, source.bundleIdentifier, row.device?.name ?? "", row.device?.manufacturer ?? ""]
                    return labels.contains { $0.localizedCaseInsensitiveContains("haylou") } &&
                        (row.metadata?[HKMetadataKeyWasUserEntered] as? Bool) != true && row.startDate < end
                }
                result.resume(returning: rows.isEmpty ? nil : Int(rows.reduce(0.0) { $0 + $1.quantity.doubleValue(for: .count()) }))
            }
            store.execute(query)
        }
    }

    func setScreen(_ enabled: Bool, journal: Journal) async {
        if enabled {
            do { try await AuthorizationCenter.shared.requestAuthorization(for: .individual) }
            catch { message = error.localizedDescription; return }
        }
        UserDefaults.standard.set(enabled, forKey: "screen.enabled")
        configure(journal)
    }

    func configure(_ journal: Journal) {
        screen = UserDefaults.standard.bool(forKey: "screen.enabled") && AuthorizationCenter.shared.authorizationStatus == .approved
        let now = Date()
        let targets = screen ? (-1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: now) }
            .compactMap { journal.target(on: $0) }.filter { $0.addingTimeInterval(1800) > now } : []
        let names = Set(targets.map { DeviceActivityName(UsageStamp.name($0)) })
        let current = Set(center.activities.filter { $0.rawValue.hasPrefix(UsageStamp.prefix) })
        let stale = current.subtracting(names)
        if !stale.isEmpty { center.stopMonitoring(Array(stale)) }
        for target in targets {
            let name = DeviceActivityName(UsageStamp.name(target))
            guard !current.contains(name) else { continue }
            let fields: Set<Calendar.Component> = [.year,.month,.day,.hour,.minute]
            let schedule = DeviceActivitySchedule(intervalStart: Calendar.current.dateComponents(fields, from: target),
                intervalEnd: Calendar.current.dateComponents(fields, from: target.addingTimeInterval(1800)), repeats: false)
            do { try center.startMonitoring(name, during: schedule, events: [DeviceActivityEvent.Name("minute"): DeviceActivityEvent(threshold: DateComponents(minute: 1))]) }
            catch { message = "Не удалось поставить проверку Экранного времени: " + error.localizedDescription; break }
        }
    }
}

struct SourceSettings: View {
    @ObservedObject var sources = Sources.shared
    @EnvironmentObject var journal: Journal
    @State private var changing = false
    var body: some View {
        Form {
            Section {
                Toggle("Использование iPhone", isOn: Binding(get: { sources.screen }, set: { enabled in
                    changing = true
                    Task { await sources.setScreen(enabled, journal: journal); changing = false }
                }))
            } header: { Label("Экранное время", systemImage: "iphone") } footer: {
                Text("За первые полчаса iOS отметит минуту использования приложений и сайтов. Названия и история просмотров остаются скрыты.")
            }
            Section {
                Toggle("Шаги Haylou", isOn: Binding(get: { sources.health }, set: { enabled in
                    changing = true
                    Task { await sources.setHealth(enabled); changing = false }
                })).disabled(!sources.healthAvailable)
            } header: { Label("Solar Ultra", systemImage: "applewatch") } footer: {
                Text("Подключите часы к Haylou Fun и разрешите запись шагов в «Здоровье». Для каждого окна подходят записи с временем начала и конца внутри него.")
            }
            if !sources.message.isEmpty { Text(sources.message).font(.footnote) }
        }.disabled(changing).navigationTitle("Источники").navigationBarTitleDisplayMode(.inline)
            .onAppear { sources.configure(journal) }
    }
}
