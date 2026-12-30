//
//  SingleInstance.swift
//  LosslessSwitcher
//
//  Two running copies would switch the same device against each other.
//

import AppKit

enum SingleInstance {
    
    /// Copies of the app that were already running when this one was opened.
    static func otherCopies(of bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> [NSRunningApplication] {
        guard let bundleIdentifier else { return [] }
        let current = NSRunningApplication.current
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter { other in
            guard other.processIdentifier != current.processIdentifier, !other.isTerminated else { return false }
            // If two are opened at once, only the later one asks.
            if let theirs = other.launchDate, let ours = current.launchDate, theirs != ours { return theirs < ours }
            return true
        }
    }
    
    /// Asks what to do if another copy is running.
    /// - Returns: false if this copy should quit.
    @MainActor static func resolveConflicts() -> Bool {
        let others = otherCopies()
        guard !others.isEmpty else { return true }
        
        let alert = NSAlert()
        alert.messageText = "LosslessSwitcher Is Already Running"
        alert.informativeText = "Only one copy can run at a time, or they would switch your device against each other.\n\nAlready running:\n"
            + others.map(describe).joined(separator: "\n")
            + "\n\nThis copy:\n\(currentVersion) (\(currentBuild)), \(Bundle.main.bundlePath)"
        alert.addButton(withTitle: others.count == 1 ? "Quit the Other Copy" : "Quit the Other Copies")
        alert.addButton(withTitle: "Quit This Copy")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        
        if others.map({ quit($0) }).allSatisfy({ $0 }) { return true }
        
        let failure = NSAlert()
        failure.alertStyle = .warning
        failure.messageText = "The Other Copy Could Not Be Quit"
        failure.informativeText = "This copy will quit instead. You can force the other one to quit in Activity Monitor."
        failure.runModal()
        return false
    }
    
    /// Asks a copy to quit, and forces it to if it doesn't.
    /// - Returns: true once it is no longer running.
    static func quit(_ app: NSRunningApplication, patience: TimeInterval = 3) -> Bool {
        app.terminate()
        if waitForExit(app, patience) { return true }
        app.forceTerminate()
        return waitForExit(app, patience)
    }
    
    /// Asks the system about the process itself. `isTerminated` only changes while the run loop runs,
    /// and running it here let the menu open and hold up the rest of the launch.
    private static func waitForExit(_ app: NSRunningApplication, _ seconds: TimeInterval) -> Bool {
        let pid = app.processIdentifier
        guard pid > 0 else { return app.isTerminated } // it had already quit
        func hasExited() -> Bool { kill(pid, 0) != 0 && errno == ESRCH }
        
        let deadline = Date().addingTimeInterval(seconds)
        while !hasExited(), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        return hasExited()
    }
    
    private static func describe(_ app: NSRunningApplication) -> String {
        guard let url = app.bundleURL else { return "Process \(app.processIdentifier)" }
        // read from disk: Bundle would cache the details of a copy that has since been replaced
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        let version = info?["CFBundleShortVersionString"] as? String ?? "Unknown version"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build)), \(url.path)"
    }
}
