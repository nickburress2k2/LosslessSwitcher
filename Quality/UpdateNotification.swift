//
//  UpdateNotification.swift
//  LosslessSwitcher
//
//  Tells the user about an update that an automatic check has found.
//

import UserNotifications

final class UpdateNotification: NSObject, UNUserNotificationCenterDelegate {
    static let shared = UpdateNotification()
    
    private static let identifier = "UpdateAvailable"
    private static let notifiedVersionKey = "NotifiedUpdateVersion"
    
    private var center: UNUserNotificationCenter { .current() }
    
    /// Must run during launch, or a click that opened the app is lost.
    func start() {
        center.delegate = self
    }
    
    /// Notifies once per version, so that daily checks and relaunches don't repeat it.
    /// macOS asks for permission the first time there is something to show.
    func show(version: String, currentVersion: String) async {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: Self.notifiedVersionKey) != version else { return }
        
        // no sound, as it would play over the music
        let content = UNMutableNotificationContent()
        content.title = "LosslessSwitcher \(version) Is Available"
        content.body = "You have \(currentVersion). Click to see what's new and update."
        do {
            guard try await center.requestAuthorization(options: [.alert]) else { return }
            // the user may have dealt with the update before answering
            guard defaults.string(forKey: Self.notifiedVersionKey) != version else { return }
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil))
            defaults.set(version, forKey: Self.notifiedVersionKey)
        }
        catch {
            print("[UpdateNotification] \(error)")
        }
    }
    
    /// The user has been offered this version, so it needs no notification any more.
    func markAsSeen(version: String) {
        UserDefaults.standard.set(version, forKey: Self.notifiedVersionKey)
        remove()
    }
    
    /// Clears a notification that has been dealt with or is out of date.
    func remove() {
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }
    
    // without this, nothing is shown while the app is active
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor in Updater.shared.checkNow() }
        }
        completionHandler()
    }
}
