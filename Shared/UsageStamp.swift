import Foundation

enum UsageStamp {
    static let group = "group.app.alarmy.morning"
    static let prefix = "morning."
    static func name(_ target: Date) -> String { prefix + String(Int(target.timeIntervalSince1970)) }
    static func key(_ name: String) -> String { "threshold." + name }
    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
    static func arrival(_ target: Date) -> Date? {
        defaults?.object(forKey: key(name(target))) as? Date
    }
}
