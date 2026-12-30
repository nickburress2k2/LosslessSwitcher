//
//  LoginItem.swift
//  LosslessSwitcher
//
//  Opens the app at login. macOS keeps the setting, and it can also be changed in System Settings.
//

import AppKit
import ServiceManagement

@MainActor final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    
    @Published private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    
    private init() {
        // it may have been changed in System Settings since the menu was last open
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in LoginItem.shared.refresh() }
        }
    }
    
    private func refresh() {
        let isEnabled = SMAppService.mainApp.status == .enabled
        if isEnabled != self.isEnabled { self.isEnabled = isEnabled }
    }
    
    func setEnabled(_ enabled: Bool) {
        var failure: Error?
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        }
        catch { failure = error }
        refresh()
        guard isEnabled != enabled else { return }
        
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = enabled ? "Open at Login Could Not Be Turned On" : "Open at Login Could Not Be Turned Off"
        alert.informativeText = SMAppService.mainApp.status == .requiresApproval
            ? "Allow LosslessSwitcher in System Settings > General > Login Items & Extensions."
            : failure?.localizedDescription ?? "You can change it in System Settings > General > Login Items & Extensions."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
