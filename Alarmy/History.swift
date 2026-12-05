import SwiftUI

struct History: View {
    @EnvironmentObject var journal: Journal
    @State private var offset = 0
    @State private var selected = Date()
    private let cal = Calendar.current
    var month: Date {
        let first = cal.date(from: cal.dateComponents([.year, .month], from: Date()))!
        return cal.date(byAdding: .month, value: offset, to: first)!
    }
    var body: some View {
        let rows = journal.entries.filter { cal.isDate($0.target, equalTo: month, toGranularity: .month) }
        let finished = rows.filter { $0.finish != nil }
        let item = rows.first { $0.target.dayKey == selected.dayKey }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Button { offset -= 1; selected = month } label: { Image(systemName: "chevron.left").padding(8) }.accessibilityLabel("Предыдущий месяц")
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "ru_RU"))).capitalized).font(.headline)
                        Spacer()
                        Button { offset += 1; selected = month } label: { Image(systemName: "chevron.right").padding(8) }.disabled(offset == 0).accessibilityLabel("Следующий месяц")
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                        ForEach(["Пн","Вт","Ср","Чт","Пт","Сб","Вс"], id: \.self) { Text($0).font(.caption) }
                        ForEach(0..<((cal.component(.weekday, from: month)+5)%7), id: \.self) { _ in Color.clear.frame(height: 32) }
                        ForEach(0..<(cal.range(of: .day, in: .month, for: month)?.count ?? 0), id: \.self) { index in
                            let day = cal.date(byAdding: .day, value: index, to: month)!
                            let row = rows.first { $0.target.dayKey == day.dayKey }
                            Button { selected = day } label: {
                                Text("\(index+1)").font(.subheadline.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 34)
                                    .foregroundStyle(row?.finish == nil ? ink : Color(uiColor: .systemBackground))
                                    .background(row?.finish != nil ? accent : row == nil ? surface : lime, in: RoundedRectangle(cornerRadius: 8))
                                    .overlay { if day.dayKey == selected.dayKey { RoundedRectangle(cornerRadius: 8).stroke(accent, lineWidth: 2) } }
                            }.accessibilityLabel(day.dayKey + (row?.finish != nil ? ", подъём вероятен" : row == nil ? ", нет записи" : ", наблюдение"))
                        }
                    }
                    HStack { Circle().fill(lime).frame(width: 10); Text("Наблюдение"); Circle().fill(accent).frame(width: 10); Text("Подъём вероятен") }.font(.caption)
                    HStack {
                        Image(systemName: "sunrise.fill").font(.title2).foregroundStyle(accent)
                        VStack(alignment: .leading) {
                            Text("Вероятный подъём").font(.headline)
                            Text("За месяц · дней с наблюдениями: \(rows.count)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(finished.count)").font(.system(.largeTitle, design: .rounded).bold())
                    }.padding().background(surface, in: RoundedRectangle(cornerRadius: 18))
                    VStack(alignment: .leading, spacing: 10) {
                        Text(selected.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU")))).font(.title2.bold())
                        if let item {
                            Text("По расписанию · " + item.target.clock)
                            Text(item.status)
                            if let finish = item.finish { Text("К концу окна · " + finish.clock) }
                            WindowList(item: item)
                        } else { Text("Записей за этот день нет.") }
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(surface, in: RoundedRectangle(cornerRadius: 18))
                }.padding(22)
            }.background(paper).navigationTitle("Дневник")
        }
    }
}
