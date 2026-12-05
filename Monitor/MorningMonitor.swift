import DeviceActivity
import Foundation

final class MorningMonitor: DeviceActivityMonitor {
    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        let name = activity.rawValue
        guard event.rawValue == "minute", name.hasPrefix(UsageStamp.prefix),
              let timestamp = TimeInterval(name.dropFirst(UsageStamp.prefix.count)),
              let defaults = UsageStamp.defaults else { return }
        let now = Date()
        // Delivery time gives an upper bound on when the device was used.
        guard (0...1800).contains(now.timeIntervalSince1970 - timestamp) else { return }
        let key = UsageStamp.key(name)
        if defaults.object(forKey: key) == nil { defaults.set(now, forKey: key) }
        for old in defaults.dictionaryRepresentation().keys where old.hasPrefix("threshold.morning.") {
            if let date = defaults.object(forKey: old) as? Date, now.timeIntervalSince(date) > 8*86400 {
                defaults.removeObject(forKey: old)
            }
        }
    }
}
