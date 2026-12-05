import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

struct Friend: Identifiable {
    let id: String
    let name: String
    let days: [[String:String]]
}

@MainActor final class CircleStore: ObservableObject {
    static let shared = CircleStore()
    @Published var uid = ""
    @Published var friends: [Friend] = []
    @Published var issue = ""
    @Published var working = false
    var configured: Bool { Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil }
    private var db: Firestore { Firestore.firestore() }
    private var lastUpload: Data?
    private var name: String { UserDefaults.standard.string(forKey: "circleName") ?? "" }
    private func session() async throws {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        if let user = Auth.auth().currentUser { uid = user.uid }
        else { uid = try await Auth.auth().signInAnonymously().user.uid }
    }
    func publish(_ entries: [Morning]) async {
        guard configured, !name.isEmpty, !working else { return }
        working = true
        defer { working = false }
        do {
            try await session()
            let days = entries.sorted { $0.target > $1.target }.prefix(90).map { morning -> [String:String] in
                var row = ["day": morning.target.dayKey, "status": morning.status]
                row["time"] = morning.finish?.clock
                return row
            }
            let payload: [String:Any] = ["name": name, "days": days]
            let data = try JSONSerialization.data(withJSONObject: payload, options: .sortedKeys)
            if data != lastUpload {
                try await db.collection("profiles").document(uid).setData(payload)
                lastUpload = data
            }
        } catch { issue = error.localizedDescription }
    }
    func refresh() async {
        guard configured, !name.isEmpty else { return }
        do {
            try await session()
            let edges = try await db.collection("profiles").document(uid).collection("allowed").getDocuments(source: .server)
            var list: [Friend] = []
            for edge in edges.documents {
                do {
                    let profile = try await db.collection("profiles").document(edge.documentID).getDocument(source: .server)
                    list.append(Friend(id: edge.documentID, name: profile.get("name") as? String ?? "Друг", days: profile.get("days") as? [[String:String]] ?? []))
                } catch let error as NSError {
                    guard error.domain == FirestoreErrorDomain && error.code == FirestoreErrorCode.permissionDenied.rawValue else { throw error }
                    list.append(Friend(id: edge.documentID, name: "Ожидает взаимного доступа", days: []))
                }
            }
            friends = list
            issue = ""
        } catch { friends = []; issue = error.localizedDescription }
    }
    func allow(_ peer: String, remove: Bool = false) async {
        guard peer.range(of: "^[A-Za-z0-9]{20,128}$", options: .regularExpression) != nil, peer != uid, !uid.isEmpty else { issue = "Проверьте код друга."; return }
        do {
            let ref = db.collection("profiles").document(uid).collection("allowed").document(peer)
            if remove { try await ref.delete() } else { try await ref.setData(["ok": true]) }
            await refresh()
        } catch { issue = error.localizedDescription }
    }
}

struct CircleView: View {
    @EnvironmentObject var circle: CircleStore
    @EnvironmentObject var journal: Journal
    @AppStorage("circleName") var name = ""
    @State private var draft = ""
    @State private var peer = ""
    var body: some View {
        NavigationStack {
            List {
                if !circle.configured {
                    Text("Для подключения друзей добавьте конфигурацию Firebase в сборку.")
                } else if name.isEmpty {
                    Section("Мой профиль") {
                        TextField("Ваше имя", text: $draft)
                        Text("Друзья увидят дневные статусы и время оценки за 90 записанных утр после взаимного обмена кодами.").font(.footnote)
                        Button("Включить обмен") { name = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } else {
                    Section("Подключить друга") {
                        if !circle.uid.isEmpty { ShareLink(item: circle.uid) { Label("Поделиться моим кодом", systemImage: "square.and.arrow.up") } }
                        TextField("Код друга", text: $peer).autocorrectionDisabled().textInputAutocapitalization(.never)
                        Button("Разрешить доступ другу") { Task { await circle.allow(peer.trimmingCharacters(in: .whitespacesAndNewlines)) } }.disabled(circle.uid.isEmpty || peer.isEmpty)
                        Text("Каждый вводит код другого. Удаление связи закрывает доступ в обе стороны.").font(.footnote)
                    }
                    Section("Мои друзья") {
                        if circle.friends.isEmpty { Text("Пока никого").foregroundStyle(.secondary) }
                        ForEach(circle.friends) { friend in
                            NavigationLink {
                                List {
                                    ForEach(friend.days.indices, id: \.self) { i in
                                        let row = friend.days[i]
                                        VStack(alignment: .leading) { Text(row["day"] ?? "").font(.headline); Text([row["status"],row["time"]].compactMap { $0 }.joined(separator: " · ")) }
                                    }
                                    Button("Закрыть доступ", role: .destructive) { Task { await circle.allow(friend.id, remove: true) } }
                                }.navigationTitle(friend.name)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.crop.circle.fill").font(.largeTitle).symbolRenderingMode(.hierarchical).foregroundStyle(accent)
                                    VStack(alignment: .leading, spacing: 4) {
                                    Text(friend.name).font(.headline)
                                    let today = friend.days.first { $0["day"] == Date().dayKey }
                                    Text(today.map { [$0["status"],$0["time"]].compactMap { $0 }.joined(separator: " · ") } ?? "Сегодня пока нет отметки").font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                if !circle.issue.isEmpty { Text(circle.issue).font(.footnote).foregroundStyle(.red) }
            }.scrollContentBackground(.hidden).background(paper).navigationTitle("Друзья")
                .task(id: name) { await circle.publish(journal.entries); await circle.refresh() }
                .refreshable { await circle.publish(journal.entries); await circle.refresh() }
        }
    }
}
