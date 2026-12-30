//
//  Defaults.swift
//  Quality
//
//  Created by Vincent Neo on 23/4/22.
//

import Foundation

class Defaults: ObservableObject {
    static let shared = Defaults()
    private let kUserPreferIconStatusBarItem = "com.vincent-neo.LosslessSwitcher-Key-UserPreferIconStatusBarItem"
    private let kSelectedDeviceUID = "com.vincent-neo.LosslessSwitcher-Key-SelectedDeviceUID"
    private let kUserPreferBitDepthDetection = "com.vincent-neo.LosslessSwitcher-Key-BitDepthDetection"
    private let kShellScriptPath = "KeyShellScriptPath"
    private let kUserPreferSampleRateMultiples = "PreferSampleRateMultiples"
    private let kUserPreferWebAudioSwitching = "PreferWebAudioSwitching"
    private let kWebAudioSampleRate = "WebAudioSampleRate"
    private let kWebAudioBitDepth = "WebAudioBitDepth"
    private let kUserPreferLocalFileDetection = "PreferLocalFileDetection"
    private let kUserPreferAutomaticUpdateChecks = "PreferAutomaticUpdateChecks"
    
    /// Sample rates (Hz) offered for web audio in the menu.
    static let webAudioSampleRateOptions: [Double] = [44100, 48000, 88200, 96000]
    
    /// Bit depths offered for web audio in the menu. 0 leaves the device's bit depth alone.
    static let webAudioBitDepthOptions: [Int] = [0, 16, 24, 32]
    
    private init() {
        UserDefaults.standard.register(defaults: [
            kUserPreferIconStatusBarItem : true,
            kUserPreferBitDepthDetection : false,
            kUserPreferSampleRateMultiples : false,
            kUserPreferWebAudioSwitching : false,
            kWebAudioSampleRate : 48000.0,
            kWebAudioBitDepth : 0,
            kUserPreferLocalFileDetection : true,
            kUserPreferAutomaticUpdateChecks : true
        ])
        
        self.shellScriptPath = UserDefaults.standard.string(forKey: kShellScriptPath)
        self.userPreferIconStatusBarItem = UserDefaults.standard.bool(forKey: kUserPreferIconStatusBarItem)
        self.userPreferBitDepthDetection = UserDefaults.standard.bool(forKey: kUserPreferBitDepthDetection)
        self.userPreferSampleRateMultiples = UserDefaults.standard.bool(forKey: kUserPreferSampleRateMultiples)
        self.userPreferWebAudioSwitching = UserDefaults.standard.bool(forKey: kUserPreferWebAudioSwitching)
        self.webAudioSampleRate = UserDefaults.standard.double(forKey: kWebAudioSampleRate)
        self.webAudioBitDepth = UserDefaults.standard.integer(forKey: kWebAudioBitDepth)
        self.userPreferLocalFileDetection = UserDefaults.standard.bool(forKey: kUserPreferLocalFileDetection)
        self.userPreferAutomaticUpdateChecks = UserDefaults.standard.bool(forKey: kUserPreferAutomaticUpdateChecks)
    }
    
    /// When on, tracks playing in a web browser switch the output to `webAudioSampleRate`.
    @Published var userPreferWebAudioSwitching: Bool {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kUserPreferWebAudioSwitching)
        }
    }
    
    /// Sample rate (Hz) used for web audio. Browsers don't expose the real rate, so this is a fixed choice.
    @Published var webAudioSampleRate: Double {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kWebAudioSampleRate)
        }
    }
    
    /// Bit depth used for web audio, or 0 to leave it alone. Only used while bit depth switching is on.
    @Published var webAudioBitDepth: Int {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kWebAudioBitDepth)
        }
    }
    
    /// When on, the format of files imported into Music is read from the file itself.
    @Published var userPreferLocalFileDetection: Bool {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kUserPreferLocalFileDetection)
        }
    }
    
    /// When on, this fork's releases are checked for an update at launch and once a day.
    @Published var userPreferAutomaticUpdateChecks: Bool {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kUserPreferAutomaticUpdateChecks)
        }
    }
    
    @Published var userPreferSampleRateMultiples: Bool {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kUserPreferSampleRateMultiples)
        }
    }
    
    @Published var userPreferIconStatusBarItem: Bool {
        willSet {
            UserDefaults.standard.set(newValue, forKey: kUserPreferIconStatusBarItem)
        }
    }
    
    var selectedDeviceUID: String? {
        get {
            return UserDefaults.standard.string(forKey: kSelectedDeviceUID)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: kSelectedDeviceUID)
        }
    }
    
    @Published var shellScriptPath: String? {
        willSet {
            UserDefaults.standard.setValue(newValue, forKey: kShellScriptPath)
        }
    }
    
    @Published var userPreferBitDepthDetection: Bool
    
    
    @MainActor func setPreferBitDepthDetection(newValue: Bool) {
        UserDefaults.standard.set(newValue, forKey: kUserPreferBitDepthDetection)
        self.userPreferBitDepthDetection = newValue
    }
    
    @MainActor func setShellScriptPath(newValue: String?) {
        self.shellScriptPath = newValue
    }
    
    @MainActor func setPreferSampleRateMultiple(newValue: Bool) {
        self.userPreferSampleRateMultiples = newValue
    }

    var statusBarItemTitle: String {
        let title = self.userPreferIconStatusBarItem ? "Show Sample Rate" : "Show Icon"
        return title
    }
}
