//
//  MenuView.swift
//  LosslessSwitcher
//
//  Created by Vincent Neo on 23/6/25.
//

import SwiftUI

struct MenuView: View {
    
    @EnvironmentObject private var outputDevices: OutputDevices
    @EnvironmentObject private var defaults: Defaults
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var switchPause = SwitchPause.shared
    @ObservedObject private var loginItem = LoginItem.shared
    
    var body: some View {
        VStack {
            ContentView()
            
            if let format = outputDevices.localFileFormat {
                Text("Imported file: \(format.description)")
            }
            
            ForEach(pauseDescriptions, id: \.self) { Text($0) }
            
            Divider()
            
            pauseMenu
            deviceMenu
            webAudioMenu
            settingsMenu
            
            Divider()
            
            aboutMenu
            
            Button("Quit LosslessSwitcher") {
                NSApp.terminate(self)
            }
        }
    }
    
    // MARK: Pause Switching
    
    private var pauseDescriptions: [String] {
        let state = switchPause.state
        func until(_ pause: SwitchPauseState.Pause) -> String {
            pause.end.formatted(date: .omitted, time: .shortened)
        }
        if let pause = state.sampleRate, pause == state.bitDepth {
            return ["Switching paused until \(until(pause))"]
        }
        return [
            state.sampleRate.map { "Sample rate paused until \(until($0))" },
            state.bitDepth.map { "Bit depth paused until \(until($0))" }
        ].compactMap { $0 }
    }
    
    private var pauseMenu: some View {
        Menu("Pause Switching") {
            pauseOptions("Sample Rate", for: [.sampleRate])
            pauseOptions("Bit Depth", for: [.bitDepth])
                .disabled(!defaults.userPreferBitDepthDetection)
            pauseOptions("Both", for: [.sampleRate, .bitDepth])
        }
    }
    
    private func pauseOptions(_ title: String, for parts: [SwitchPauseState.Part]) -> some View {
        let pauses = parts.map { switchPause.state[$0] }
        // for both, only a choice that applies to both is ticked
        let isSame = pauses.allSatisfy { $0 == pauses[0] }
        return Menu(title) {
            choice("Off", isOn: pauses.allSatisfy { $0 == nil }) {
                switchPause.pause(parts, minutes: nil)
            }
            ForEach(SwitchPause.options, id: \.self) { minutes in
                choice(minutes < 60 ? "\(minutes) Minutes" : minutes == 60 ? "1 Hour" : "\(minutes / 60) Hours",
                       isOn: isSame && pauses[0]?.minutes == minutes) {
                    switchPause.pause(parts, minutes: minutes)
                }
            }
        }
    }
    
    // MARK: Output Device
    
    private var deviceMenu: some View {
        Menu("Output Device") {
            choice("Default Device", isOn: outputDevices.selectedOutputDevice == nil) {
                outputDevices.selectedOutputDevice = nil
                defaults.selectedDeviceUID = nil
            }
            
            Divider()
            
            ForEach(outputDevices.outputDevices, id: \.uid) { device in
                choice(device.name, isOn: outputDevices.selectedOutputDevice?.uid == device.uid) {
                    outputDevices.selectedOutputDevice = device
                    defaults.selectedDeviceUID = device.uid
                }
            }
        }
    }
    
    // MARK: Web Audio
    
    private var webAudioMenu: some View {
        Menu("Web Audio") {
            Toggle("Switch for Web Audio", isOn: $defaults.userPreferWebAudioSwitching)
            
            Divider()
            
            Section("Sample Rate") {
                ForEach(Defaults.webAudioSampleRateOptions, id: \.self) { rate in
                    choice(String(format: "%.1f kHz", rate / 1000), isOn: defaults.webAudioSampleRate == rate) {
                        defaults.webAudioSampleRate = rate
                        outputDevices.webAudioSettingsDidChange()
                    }
                }
            }
            .disabled(!defaults.userPreferWebAudioSwitching)
            
            Section("Bit Depth") {
                ForEach(Defaults.webAudioBitDepthOptions, id: \.self) { bitDepth in
                    choice(bitDepth == 0 ? "Don't Change" : "\(bitDepth) bit", isOn: defaults.webAudioBitDepth == bitDepth) {
                        defaults.webAudioBitDepth = bitDepth
                        outputDevices.webAudioSettingsDidChange()
                    }
                }
            }
            .disabled(!defaults.userPreferWebAudioSwitching || !defaults.userPreferBitDepthDetection)
        }
    }
    
    // MARK: Settings
    
    private var settingsMenu: some View {
        Menu("Settings") {
            Toggle("Bit Depth Switching", isOn: Binding(
                get: { defaults.userPreferBitDepthDetection },
                set: { defaults.setPreferBitDepthDetection(newValue: $0) }))
            Toggle("Prefer Closest Sample Rate Multiple", isOn: $defaults.userPreferSampleRateMultiples)
            Toggle("Detect Imported Files", isOn: Binding(
                get: { defaults.userPreferLocalFileDetection },
                set: {
                    defaults.userPreferLocalFileDetection = $0
                    outputDevices.localFileSettingDidChange()
                }))
            
            Divider()
            
            Toggle("Show Sample Rate in Menu Bar", isOn: Binding(
                get: { !defaults.userPreferIconStatusBarItem },
                set: { defaults.userPreferIconStatusBarItem = !$0 }))
            Toggle("Open at Login", isOn: Binding(
                get: { loginItem.isEnabled },
                set: { loginItem.setEnabled($0) }))
            
            Divider()
            
            scriptMenu
        }
    }
    
    private var scriptMenu: some View {
        Menu("Script") {
            Text(defaults.shellScriptPath ?? "No script selected")
            
            Button("Select Script...") {
                let panel = NSOpenPanel()
                panel.canChooseFiles = true
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                panel.message = "Select a script that should be invoked when sample rate changes."
                
                panel.begin { response in
                    guard response == .OK, let path = panel.url?.path else { return }
                    DispatchQueue.main.async {
                        defaults.shellScriptPath = path
                    }
                }
            }
            
            Button("Clear Selection") {
                defaults.shellScriptPath = nil
            }
            .disabled(defaults.shellScriptPath == nil)
        }
    }
    
    // MARK: About
    
    private var aboutMenu: some View {
        Menu("About") {
            Text("Version \(currentVersion) (\(currentBuild))")
            
            Divider()
            
            Button(updater.available.map { "Update to \($0.version)..." } ?? "Check for Updates...") {
                updater.checkNow()
            }
            .disabled(updater.isBusy)
            
            Toggle("Check for Updates Automatically", isOn: Binding(
                get: { defaults.userPreferAutomaticUpdateChecks },
                set: {
                    defaults.userPreferAutomaticUpdateChecks = $0
                    if $0 { updater.startAutomaticChecks() }
                }))
        }
    }
    
    /// One of several options, ticked if it is the chosen one.
    private func choice(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { _ in action() }))
    }
}
