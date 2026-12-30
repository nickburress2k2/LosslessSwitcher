//
//  AppDelegate.swift
//  Quality
//
//  Created by Vincent Neo on 21/4/22.
//

import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    
    // https://stackoverflow.com/a/66160164
    static private(set) var instance: AppDelegate! = nil
    var outputDevices: OutputDevices! { MenuBarController.shared.outputDevices }
    
    func checkPermissions() {
        do {
            if try !User.current.isAdmin() {
                let alert = NSAlert()
                alert.messageText = "Requires Privileges"
                alert.informativeText = "LosslessSwitcher requires Administrator privileges in order to detect each song's lossless sample rate in the Music app."
                alert.alertStyle = .critical
                alert.runModal()
                NSApp.terminate(self)
            }
        }
        catch {
            let alert = NSAlert()
            alert.messageText = "Requires Privileges"
            alert.informativeText = "LosslessSwitcher could not check if your account has Administrator privileges. If your account lacks Administrator privileges, sample rate detection will not work."
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.instance = self
        
        // before anything can switch the device
        guard SingleInstance.resolveConflicts() else {
            NSApp.terminate(self)
            return
        }
        UpdateNotification.shared.start()
        MenuBarController.shared.start()
        
        checkPermissions()
        
        if Defaults.shared.userPreferLocalFileDetection {
            LocalFileDetector.requestPermission()
        }
        
        Updater.shared.startAutomaticChecks()
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        MenuBarController.shared.stop()
    }
}
