//
//  Updater.swift
//  LosslessSwitcher
//
//  Updates the app from the releases of this fork, and of no other repository.
//

import AppKit
import CryptoKit
import Security

struct AppRelease: Equatable {
    let version: String
    let notes: String
    let pageURL: URL
    let downloadURL: URL
    let sha256: String
}

enum UpdateError: LocalizedError {
    case badResponse, noDownload, wrongChecksum, unpackFailed
    case invalidApp(String)
    case cannotReplace(String)
    
    var errorDescription: String? {
        switch self {
        case .badResponse: return "GitHub did not return a usable answer. Try again later."
        case .noDownload: return "The latest release has no download that can be verified."
        case .wrongChecksum: return "The download does not match the checksum on GitHub, so it was not installed."
        case .unpackFailed: return "The download could not be unpacked."
        case .invalidApp(let reason): return "The downloaded app was not installed: \(reason)"
        case .cannotReplace(let reason): return "The app could not be replaced: \(reason)"
        }
    }
}

/// The steps of an update. Nothing here has any UI.
enum UpdateInstaller {
    static let repository = "nickburress2k2/LosslessSwitcher"
    private static let downloadPrefix = "https://github.com/\(repository)/releases/download/"
    
    private struct Response: Decodable {
        struct Asset: Decodable {
            let name: String
            let digest: String?
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL
        let body: String?
        let assets: [Asset]
    }
    
    /// Gets the newest release that isn't a draft or prerelease.
    static func latestRelease() async throws -> AppRelease {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.badResponse }
        return try release(from: data)
    }
    
    static func release(from data: Data) throws -> AppRelease {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw UpdateError.badResponse }
        let version = response.tag_name.hasPrefix("v") ? String(response.tag_name.dropFirst()) : response.tag_name
        guard numbers(version) != nil else { throw UpdateError.badResponse }
        
        for asset in response.assets where asset.name.hasPrefix("LosslessSwitcher") && asset.name.hasSuffix(".zip") {
            guard asset.browser_download_url.absoluteString.hasPrefix(downloadPrefix),
                  let digest = asset.digest, digest.hasPrefix("sha256:") else { continue }
            return AppRelease(version: version, notes: response.body ?? "", pageURL: response.html_url,
                              downloadURL: asset.browser_download_url, sha256: String(digest.dropFirst(7)).lowercased())
        }
        throw UpdateError.noDownload
    }
    
    /// Compares versions number by number, so that 2.10 is newer than 2.9 and 2.1.0 equals 2.1.
    static func isVersion(_ a: String, newerThan b: String) -> Bool {
        guard var a = numbers(a), var b = numbers(b) else { return false }
        let count = max(a.count, b.count)
        a += Array(repeating: 0, count: count - a.count)
        b += Array(repeating: 0, count: count - b.count)
        return b.lexicographicallyPrecedes(a)
    }
    
    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? nil : parts.compactMap { $0 }
    }
    
    /// Downloads a release, checks it, and puts it in place of `appURL`. The old app goes to the Trash.
    static func install(_ release: AppRelease, replacing appURL: URL) async throws {
        let files = FileManager.default
        guard let bundleIdentifier = info(of: appURL)?["CFBundleIdentifier"] as? String else {
            throw UpdateError.cannotReplace("the current app could not be read.")
        }
        guard files.isWritableFile(atPath: appURL.deletingLastPathComponent().path),
              !appURL.path.contains("/AppTranslocation/") else {
            throw UpdateError.cannotReplace("move LosslessSwitcher to your Applications folder first.")
        }
        
        // on the same disk as the app, so that the final move can't stop halfway
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: appURL, create: true)
        defer { try? files.removeItem(at: folder) }
        
        let (download, response) = try await URLSession.shared.download(from: release.downloadURL)
        defer { try? files.removeItem(at: download) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.badResponse }
        
        let digest = SHA256.hash(data: try Data(contentsOf: download)).map { String(format: "%02x", $0) }.joined()
        guard digest == release.sha256 else { throw UpdateError.wrongChecksum }
        
        let unpacked = folder.appendingPathComponent("unpacked")
        guard try run("/usr/bin/ditto", ["-x", "-k", download.path, unpacked.path]) == 0 else { throw UpdateError.unpackFailed }
        
        let newApp = unpacked.appendingPathComponent("LosslessSwitcher.app")
        try validate(newApp, bundleIdentifier: bundleIdentifier, version: release.version)
        
        var trashed: NSURL?
        do { try files.trashItem(at: appURL, resultingItemURL: &trashed) }
        catch { throw UpdateError.cannotReplace(error.localizedDescription) }
        do { try files.moveItem(at: newApp, to: appURL) }
        catch {
            if let trashed { try? files.moveItem(at: trashed as URL, to: appURL) }
            throw UpdateError.cannotReplace(error.localizedDescription)
        }
    }
    
    private static func validate(_ app: URL, bundleIdentifier: String, version: String) throws {
        guard let info = info(of: app), info["CFBundleIdentifier"] as? String == bundleIdentifier else {
            throw UpdateError.invalidApp("it is not LosslessSwitcher.")
        }
        guard info["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError.invalidApp("its version is not \(version).")
        }
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess else {
            throw UpdateError.invalidApp("it is damaged.")
        }
    }
    
    private static func info(of app: URL) -> NSDictionary? {
        NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    }
    
    private static func run(_ path: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
    
    /// Opens `appURL` as soon as this process has quit, so that two copies never run together.
    static func openAfterQuitting(_ appURL: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open \"$2\"",
                             "sh", String(ProcessInfo.processInfo.processIdentifier), appURL.path]
        try process.run()
    }
}

/// Update state and prompts for the menu.
@MainActor final class Updater: ObservableObject {
    static let shared = Updater()
    
    /// A newer release than this copy, once one has been found.
    @Published private(set) var available: AppRelease?
    @Published private(set) var isBusy = false
    
    private static let lastCheckKey = "LastUpdateCheck"
    private var timer: Timer?
    
    private init() {
        // timers stand still during sleep
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            // the network takes a moment to come back
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                Task { @MainActor in await Updater.shared.checkIfDue() }
            }
        }
    }
    
    /// Looks for updates now and once a day, while the setting is on.
    func startAutomaticChecks() {
        timer?.invalidate()
        // hourly, so that a check that was missed or failed is made up for soon
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in await Updater.shared.checkIfDue() }
        }
        timer?.tolerance = 5 * 60
        Task { await checkInBackground() }
    }
    
    /// True a day after the last check that got an answer, or if the clock has been set back since.
    nonisolated static func isCheckDue(last: Date?, now: Date) -> Bool {
        guard let last, last <= now else { return true }
        return now.timeIntervalSince(last) >= 24 * 60 * 60
    }
    
    private func checkIfDue() async {
        guard Self.isCheckDue(last: UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date, now: Date()) else { return }
        await checkInBackground()
    }
    
    private func latestRelease() async throws -> AppRelease {
        let release = try await UpdateInstaller.latestRelease()
        UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
        return release
    }
    
    /// Updates the menu and notifies about a new version. Being offline is no reason to interrupt anyone.
    private func checkInBackground() async {
        guard Defaults.shared.userPreferAutomaticUpdateChecks, !isBusy else { return }
        guard let release = try? await latestRelease() else { return }
        guard UpdateInstaller.isVersion(release.version, newerThan: currentVersion) else {
            available = nil
            UpdateNotification.shared.remove()
            return
        }
        available = release
        // the user may have started a check of their own meanwhile, which offers the update itself
        guard !isBusy else { return }
        await UpdateNotification.shared.show(version: release.version, currentVersion: currentVersion)
    }
    
    /// Checks because the user asked to, and offers the update if there is one.
    func checkNow() {
        guard !isBusy else { return }
        isBusy = true
        UpdateNotification.shared.remove()
        Task {
            defer { isBusy = false }
            do {
                let release = try await latestRelease()
                guard UpdateInstaller.isVersion(release.version, newerThan: currentVersion) else {
                    available = nil
                    show("You're Up to Date", "LosslessSwitcher \(currentVersion) is the latest version of this fork.")
                    return
                }
                available = release
                UpdateNotification.shared.markAsSeen(version: release.version)
                try await offer(release)
            }
            catch {
                show("Update Failed", error.localizedDescription, style: .warning)
            }
        }
    }
    
    private func offer(_ release: AppRelease) async throws {
        let alert = NSAlert()
        alert.messageText = "LosslessSwitcher \(release.version) Is Available"
        alert.informativeText = "You have \(currentVersion). The app will reopen after updating, and the old version goes to the Trash. macOS may ask again for access to Music."
        alert.addButton(withTitle: "Install and Reopen")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "View on GitHub")
        
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 420, height: 180)
        scroll.borderType = .bezelBorder
        if let text = scroll.documentView as? NSTextView {
            text.string = release.notes
            text.isEditable = false
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textContainerInset = NSSize(width: 4, height: 6)
        }
        alert.accessoryView = scroll
        
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let appURL = Bundle.main.bundleURL
            try await UpdateInstaller.install(release, replacing: appURL)
            try UpdateInstaller.openAfterQuitting(appURL)
            NSApp.terminate(nil)
        case .alertThirdButtonReturn:
            NSWorkspace.shared.open(release.pageURL)
        default:
            break
        }
    }
    
    private func show(_ title: String, _ text: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
