//
//  CoffeeNotificationManager.swift
//  Beans&Bites
//

import Foundation
import Combine
import UserNotifications

/// Manages native iOS local notifications for daily brew reminders and guided timer completion.
@MainActor
final class CoffeeNotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = CoffeeNotificationManager()

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published var dailyReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(dailyReminderEnabled, forKey: Keys.dailyEnabled) }
    }
    @Published var dailyReminderTime: Date {
        didSet { UserDefaults.standard.set(dailyReminderTime.timeIntervalSince1970, forKey: Keys.dailyTime) }
    }
    @Published var brewTimerAlertsEnabled: Bool {
        didSet { UserDefaults.standard.set(brewTimerAlertsEnabled, forKey: Keys.brewTimerEnabled) }
    }

    private enum Keys {
        static let dailyEnabled = "notifications.dailyReminderEnabled.v1"
        static let dailyTime = "notifications.dailyReminderTime.v1"
        static let brewTimerEnabled = "notifications.brewTimerAlertsEnabled.v1"
    }

    private enum NotificationID {
        static let dailyReminder = "beansbites.daily.reminder"
        static let brewComplete = "beansbites.brew.complete"
        static let testAlert = "beansbites.test.alert"
    }

    private override init() {
        let defaults = UserDefaults.standard
        self.dailyReminderEnabled = defaults.bool(forKey: Keys.dailyEnabled)
        if defaults.object(forKey: Keys.brewTimerEnabled) != nil {
            self.brewTimerAlertsEnabled = defaults.bool(forKey: Keys.brewTimerEnabled)
        } else {
            self.brewTimerAlertsEnabled = true
        }

        let storedTimestamp = defaults.double(forKey: Keys.dailyTime)
        if storedTimestamp > 0 {
            self.dailyReminderTime = Date(timeIntervalSince1970: storedTimestamp)
        } else {
            var comps = DateComponents()
            comps.hour = 8
            comps.minute = 0
            self.dailyReminderTime = Calendar.current.date(from: comps) ?? Date()
        }
        super.init()
    }

    func configureDelegate() {
        UNUserNotificationCenter.current().delegate = self
        Task {
            await refreshAuthorizationStatus()
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorizationStatus()
            return granted
        } catch {
            await refreshAuthorizationStatus()
            return false
        }
    }

    func setDailyReminder(enabled: Bool, time: Date? = nil) async -> Bool {
        if let time {
            dailyReminderTime = time
        }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [NotificationID.dailyReminder])

        guard enabled else {
            dailyReminderEnabled = false
            return true
        }

        let granted = await ensureAuthorized()
        guard granted else {
            dailyReminderEnabled = false
            return false
        }

        dailyReminderEnabled = true
        let comps = Calendar.current.dateComponents([.hour, .minute], from: dailyReminderTime)
        let content = UNMutableNotificationContent()
        content.title = "Morning Coffee Time"
        content.body = "Open Beans & Bites for a quick, guided cup."
        content.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        let request = UNNotificationRequest(identifier: NotificationID.dailyReminder, content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }

    func setBrewTimerAlerts(enabled: Bool) async -> Bool {
        guard enabled else {
            brewTimerAlertsEnabled = false
            cancelBrewNotifications()
            return true
        }

        let granted = await ensureAuthorized()
        brewTimerAlertsEnabled = granted
        return granted
    }

    func scheduleBrewCompleteNotification(title: String, inSeconds: Int) {
        guard brewTimerAlertsEnabled, inSeconds > 1 else { return }

        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }

            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [NotificationID.brewComplete])

            let content = UNMutableNotificationContent()
            content.title = "\(title) Ready"
            content.body = "Your brew timer has finished. Pour and enjoy!"
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(inSeconds), repeats: false)
            let request = UNNotificationRequest(identifier: NotificationID.brewComplete, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    func cancelBrewNotifications() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [NotificationID.brewComplete])
    }

    func sendTestNotification() async -> Bool {
        let granted = await ensureAuthorized()
        guard granted else { return false }

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [NotificationID.testAlert])

        let content = UNMutableNotificationContent()
        content.title = "Beans & Bites Notifications Active"
        content.body = "You'll be alerted when brew timers finish or at your daily coffee time."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        let request = UNNotificationRequest(identifier: NotificationID.testAlert, content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }

    private func ensureAuthorized() async -> Bool {
        await refreshAuthorizationStatus()
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return await requestAuthorization()
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    // Show banners cleanly while the app is open
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
