import CoreLocation
import UIKit
import UserNotifications

/// Reminders at a place. iOS watches the regions itself and wakes yfme for a moment when the person comes or goes, but Dart does not run
/// then. So this rings by itself, with the same number and answers as Dart's own reminder, and tells Dart later that it did.
final class Places: NSObject, CLLocationManagerDelegate {
    static let shared = Places()

    /// iOS watches no more than this for one app.
    private static let most = 20
    private static let kept = "places"
    private static let rang = "places.rang"
    private static let prefix = "yfme/"

    private let manager = CLLocationManager()

    /// At every start, also the ones in the background, because only a delegate that is there hears of it.
    func start() {
        manager.delegate = self
        // What happened while Dart was not there.
        let missed = UserDefaults.standard.dictionary(forKey: Self.rang) as? [String: Bool] ?? [:]
        for (thing, inside) in missed { Phone.shared.tell("place", ["thing": thing, "inside": inside, "rang": true]) }
        UserDefaults.standard.removeObject(forKey: Self.rang)
    }

    private var all: [[String: Any]] {
        get { UserDefaults.standard.array(forKey: Self.kept) as? [[String: Any]] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.kept) }
    }

    /// False when iOS does not watch them, for want of the right "Always".
    func watch(_ places: [[String: Any]]) -> Bool {
        all = places
        if places.isEmpty {
            clear()
            return true
        }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self), manager.authorizationStatus == .authorizedAlways
        else {
            clear()
            return false
        }
        choose()
        // The nearest ones change on a journey.
        if places.count > Self.most, CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
        }
        return true
    }

    private func clear() {
        for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.prefix) { manager.stopMonitoring(for: r) }
        manager.stopMonitoringSignificantLocationChanges()
    }

    private func region(_ p: [String: Any]) -> CLCircularRegion? {
        guard let thing = p["thing"] as? String, let lat = (p["lat"] as? NSNumber)?.doubleValue,
              let lon = (p["lon"] as? NSNumber)?.doubleValue
        else { return nil }
        let metres = (p["metres"] as? NSNumber)?.doubleValue ?? 150
        // A smaller one iOS does not notice.
        let r = CLCircularRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
            radius: min(max(metres, 100), manager.maximumRegionMonitoringDistance), identifier: Self.prefix + thing)
        r.notifyOnEntry = true
        r.notifyOnExit = true
        return r
    }

    private func choose() {
        var regions = all.compactMap(region)
        if regions.count > Self.most, let here = manager.location {
            func away(_ r: CLCircularRegion) -> Double {
                here.distance(from: CLLocation(latitude: r.center.latitude, longitude: r.center.longitude))
            }
            regions.sort { away($0) < away($1) }
        }
        let want = Dictionary(regions.prefix(Self.most).map { ($0.identifier, $0) }, uniquingKeysWith: { a, _ in a })
        var there = Set<String>()
        for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.prefix) {
            if let w = want[r.identifier], let old = r as? CLCircularRegion, old.center.latitude == w.center.latitude,
               old.center.longitude == w.center.longitude, old.radius == w.radius {
                there.insert(r.identifier)
            } else {
                manager.stopMonitoring(for: r)
            }
        }
        for (id, r) in want where !there.contains(id) { manager.startMonitoring(for: r) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if all.count > Self.most { choose() }
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) { crossed(region, inside: true) }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) { crossed(region, inside: false) }

    /// Nothing to do: Dart asks again when the right is given.
    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {}

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func crossed(_ region: CLRegion, inside: Bool) {
        guard region.identifier.hasPrefix(Self.prefix) else { return }
        let thing = String(region.identifier.dropFirst(Self.prefix.count))
        guard let p = all.first(where: { $0["thing"] as? String == thing }) else { return manager.stopMonitoring(for: region) }
        var told = UserDefaults.standard.dictionary(forKey: Self.rang) as? [String: Bool] ?? [:]
        let front = UIApplication.shared.applicationState == .active
        told[thing] = front ? nil : inside
        UserDefaults.standard.set(told, forKey: Self.rang)
        if front { return Phone.shared.tell("place", ["thing": thing, "inside": inside]) }
        // Dart may be there all the same, asleep behind another app.
        Phone.shared.tell("place", ["thing": thing, "inside": inside, "rang": true])
        if inside != (p["leaving"] as? Bool ?? false) { ring(p, inside: inside) }
    }

    /// As `lib/system/bell.dart` and its package would do it, so that the buttons work and Dart can take it away.
    private func ring(_ p: [String: Any], inside: Bool) {
        guard let id = p["id"] as? NSNumber, let tag = p["tag"] as? String else { return }
        let name = (p["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "the place"
        let c = UNMutableNotificationContent()
        c.title = p["title"] as? String ?? "yfme"
        c.body = inside ? "You are at \(name)" : "You left \(name)"
        c.sound = .default
        c.categoryIdentifier = "remind"
        c.interruptionLevel = .timeSensitive
        c.userInfo = [
            "NotificationId": id, "title": c.title, "payload": tag, "presentAlert": true, "presentSound": true, "presentBadge": false,
            "presentBanner": true, "presentList": true,
        ]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.stringValue, content: c, trigger: nil))
    }
}
