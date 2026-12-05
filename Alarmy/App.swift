import SwiftUI
import BackgroundTasks

let ink = Color.primary
let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.80, green: 0.73, blue: 1, alpha: 1) : UIColor(red: 0.34, green: 0.24, blue: 0.57, alpha: 1) })
let surface = Color(uiColor: .secondarySystemGroupedBackground)
let paper = Color(uiColor: .systemGroupedBackground)
let lime = accent.opacity(0.18)

final class Lifecycle: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Journal.taskID, using: .main) { task in
            let work = Task { @MainActor in
                await Journal.shared.collect()
                if !Task.isCancelled { await CircleStore.shared.publish(Journal.shared.entries) }
                task.setTaskCompleted(success: !Task.isCancelled)
            }
            task.expirationHandler = { work.cancel() }
        }
        return true
    }
}

@main struct AlarmyApp: App {
    @UIApplicationDelegateAdaptor(Lifecycle.self) var delegate
    @StateObject private var journal = Journal.shared
    @StateObject private var circle = CircleStore.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            TabView {
                Today().tabItem { Label("Утро", systemImage: "sunrise") }
                History().tabItem { Label("Дневник", systemImage: "calendar") }
                CircleView().tabItem { Label("Друзья", systemImage: "person.2") }
            }.tint(accent).environmentObject(journal).environmentObject(circle)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .task(id: phase) {
                    if phase == .background { journal.schedule() }
                    guard phase == .active else { return }
                    Sources.shared.configure(journal)
                    while !Task.isCancelled {
                        await journal.collect()
                        await circle.publish(journal.entries)
                        try? await Task.sleep(nanoseconds: 30_000_000_000)
                    }
                }
        }
    }
}

struct Dawn: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let sun = CGPoint(x: w * 0.82, y: h * 0.44)
            for radius in [58.0, 76.0, 94.0] {
                let r = CGFloat(radius)
                ctx.stroke(Path(ellipseIn: CGRect(x: sun.x-r, y: sun.y-r, width: 2*r, height: 2*r)), with: .color(.white.opacity(0.14)), lineWidth: 1)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x-40, y: sun.y-40, width: 80, height: 80)), with: .color(Color(red: 1, green: 0.83, blue: 0.67)))
            for layer in 0..<3 {
                let y = h * 0.53 + CGFloat(layer) * 18
                var ridge = Path()
                ridge.move(to: CGPoint(x: 0, y: h))
                ridge.addLine(to: CGPoint(x: 0, y: y+40))
                ridge.addCurve(to: CGPoint(x: w, y: y), control1: CGPoint(x: w*0.42, y: y+76), control2: CGPoint(x: w*0.65, y: y-34))
                ridge.addLine(to: CGPoint(x: w, y: h))
                ridge.closeSubpath()
                ctx.fill(ridge, with: .color([Color(red: 0.50, green: 0.35, blue: 0.54), Color(red: 0.33, green: 0.26, blue: 0.44), Color(red: 0.22, green: 0.18, blue: 0.33)][layer]))
            }
        }.accessibilityHidden(true)
    }
}

struct Today: View {
    @EnvironmentObject var journal: Journal
    @State private var settings = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU"))).capitalized)
                        Spacer()
                        Button { settings = true } label: { Image(systemName: "slider.horizontal.3").padding(10).background(surface, in: Circle()) }.accessibilityLabel("Расписание")
                    }
                    Text("Моё утро").font(.system(size: 42, weight: .medium, design: .serif))
                    let next = (0...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }.compactMap { journal.target(on: $0) }.first
                    VStack(alignment: .leading, spacing: 8) {
                        Text(next.map { "Подъём · " + $0.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))) } ?? "Расписание выключено")
                        Text(next?.clock ?? "—").font(.system(size: 58, weight: .medium, design: .rounded)).monospacedDigit()
                    }.padding(24).frame(maxWidth: .infinity, minHeight: 192, alignment: .topLeading)
                        .foregroundStyle(.white).background { ZStack { LinearGradient(colors: [Color(red: 0.19, green: 0.16, blue: 0.32), Color(red: 0.56, green: 0.38, blue: 0.54)], startPoint: .leading, endPoint: .trailing); Dawn() } }.clipShape(RoundedRectangle(cornerRadius: 24))
                    let today = journal.entries.first { Calendar.current.isDateInToday($0.target) }
                    HStack(alignment: .firstTextBaseline) {
                        Text("Первые полчаса").font(.title2.bold())
                        Spacer()
                        if let finish = today?.finish { Text(finish.clock).font(.headline.monospacedDigit()).foregroundStyle(accent) }
                    }
                    if let today { Label(today.status, systemImage: today.finish == nil ? "waveform.path" : "sunrise.fill").font(.subheadline.weight(.medium)).foregroundStyle(accent) }
                    WindowList(item: today)
                    if journal.plans.isEmpty {
                        Button("Настроить тихую проверку") { settings = true }.buttonStyle(.borderedProminent)
                    }
                    NavigationLink { SourceSettings() } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "sensor.tag.radiowaves.forward.fill").font(.title2).foregroundStyle(accent)
                            VStack(alignment: .leading) { Text("Источники сигналов").font(.headline); Text("iPhone и часы Haylou").font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        }.padding().background(surface, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain)
                    if !journal.issue.isEmpty { Text(journal.issue).font(.footnote) }
                }.padding(22)
            }.background(paper).sheet(isPresented: $settings) { Schedule(plan: journal.plan) }
        }
    }
}

struct WindowList: View {
    let item: Morning?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach([5,10,30], id: \.self) { end in
                let sample = item?.samples.first { $0.end == end }
                VStack(alignment: .leading, spacing: 5) {
                    Label("\(end == 5 ? 0 : end == 10 ? 5 : 10)–\(end) мин", systemImage: sample?.active == true ? "figure.walk" : "clock")
                        .font(.headline)
                    if let s = sample {
                        let facts = [s.steps.map { "\($0) шаг." }, s.meters.map { "\(Int($0)) м" }, s.floors.map { "\($0) эт." }, s.walking.map { $0 ? "ходьба или бег" : "ходьба не обнаружена" }].compactMap { $0 }
                        if !facts.isEmpty { Label(facts.joined(separator: " · "), systemImage: "figure.walk").font(.footnote) }
                        if let steps = s.watchSteps { Label("Haylou · \(steps) шаг.", systemImage: "applewatch").font(.footnote) }
                        if s.phoneMinute == true { Label("Накопилась минута использования iPhone", systemImage: "iphone").font(.footnote).foregroundStyle(accent) }
                        if !s.observed { Text("Нет данных источников").font(.footnote).foregroundStyle(.secondary) }
                    } else { Text("Нет записи").font(.footnote).foregroundStyle(.secondary) }
                }
                if end != 30 { Divider() }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(surface, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct Schedule: View {
    @EnvironmentObject var journal: Journal
    @Environment(\.dismiss) var dismiss
    @State var plan: Plan
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Время подъёма", selection: Binding(get: { Calendar.current.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: Date()) ?? Date() }, set: { plan.hour = Calendar.current.component(.hour, from: $0); plan.minute = Calendar.current.component(.minute, from: $0) }), displayedComponents: .hourAndMinute)
                Section("Дни недели") {
                    ForEach([2,3,4,5,6,7,1], id: \.self) { d in
                        Toggle(["Воскресенье","Понедельник","Вторник","Среда","Четверг","Пятница","Суббота"][d-1], isOn: Binding(get: { plan.days.contains(d) }, set: { if $0 { plan.days.insert(d) } else { plan.days.remove(d) } }))
                    }
                }
                Button(saving ? "Сохраняем…" : "Сохранить расписание") { saving = true; Task { await journal.save(plan); dismiss() } }.disabled(saving)
            }.navigationTitle("Расписание")
        }
    }
}
