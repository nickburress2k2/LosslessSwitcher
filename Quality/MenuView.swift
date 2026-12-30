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
    
    var body: some View {
        VStack {
            ContentView()
            
            if let format = outputDevices.localFileFormat {
                Text("Imported file: \(format.description)")
            }
            
            Divider()
            
            Button {
                defaults.userPreferIconStatusBarItem.toggle()
            } label: {
                Text(defaults.statusBarItemTitle)
            }
            
            Button {
                defaults.setPreferBitDepthDetection(newValue: !defaults.userPreferBitDepthDetection)
            } label: {
                HStack {
                    Text("Bit Depth Switching")
                    if defaults.userPreferBitDepthDetection {
                        Image(systemName: "checkmark")
                    }
                }
            }
            
            Button {
                defaults.userPreferSampleRateMultiples.toggle()
            } label: {
                HStack {
                    Text("Prefer Closest Sample Rate Multiple")
                    if defaults.userPreferSampleRateMultiples {
                        Image(systemName: "checkmark")
                    }
                }
            }
            
            Button {
                defaults.userPreferLocalFileDetection.toggle()
                outputDevices.localFileSettingDidChange()
            } label: {
                HStack {
                    Text("Detect Imported Files")
                    if defaults.userPreferLocalFileDetection {
                        Image(systemName: "checkmark")
                    }
                }
            }
            
            Button {
                defaults.userPreferWebAudioSwitching.toggle()
            } label: {
                HStack {
                    Text("Switch Rate for Web Audio")
                    if defaults.userPreferWebAudioSwitching {
                        Image(systemName: "checkmark")
                    }
                }
            }
            
            Menu {
                ForEach(Defaults.webAudioSampleRateOptions, id: \.self) { rate in
                    Button {
                        defaults.webAudioSampleRate = rate
                        outputDevices.webAudioSettingsDidChange()
                    } label: {
                        Text(String(format: "%.1f kHz", rate / 1000))
                        if defaults.webAudioSampleRate == rate {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Text("Web Audio Sample Rate")
            }
            .disabled(!defaults.userPreferWebAudioSwitching)
            
            Menu {
                ForEach(Defaults.webAudioBitDepthOptions, id: \.self) { bitDepth in
                    Button {
                        defaults.webAudioBitDepth = bitDepth
                        outputDevices.webAudioSettingsDidChange()
                    } label: {
                        Text(bitDepth == 0 ? "Don't Change" : "\(bitDepth) bit")
                        if defaults.webAudioBitDepth == bitDepth {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Text("Web Audio Bit Depth")
            }
            .disabled(!defaults.userPreferWebAudioSwitching || !defaults.userPreferBitDepthDetection)
            
            Menu {
                Button {
                    outputDevices.selectedOutputDevice = nil
                    defaults.selectedDeviceUID = nil
                } label: {
                    if outputDevices.selectedOutputDevice == nil {
                        Image(systemName: "checkmark")
                    }
                    Text("Default Device")
                }

                ForEach(outputDevices.outputDevices, id: \.uid) { device in
                    Button {
                        outputDevices.selectedOutputDevice = device
                        defaults.selectedDeviceUID = device.uid
                    } label: {
                        Text(device.name)
                        if outputDevices.selectedOutputDevice?.uid == device.uid {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Text("Selected Device")
            }
            
            Menu {
                Text("Version - \(currentVersion)")
                Text("Build - \(currentBuild)")
                
                Divider()
                
                Button {
                    updater.checkNow()
                } label: {
                    if let release = updater.available {
                        Text("Update to \(release.version)...")
                    }
                    else {
                        Text("Check for Updates...")
                    }
                }
                .disabled(updater.isBusy)
                
                Button {
                    defaults.userPreferAutomaticUpdateChecks.toggle()
                    if defaults.userPreferAutomaticUpdateChecks {
                        updater.startAutomaticChecks()
                    }
                } label: {
                    HStack {
                        Text("Check for Updates Automatically")
                        if defaults.userPreferAutomaticUpdateChecks {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            } label: {
                Text("About")
            }
            
            Menu {
                Button("Select Script...") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.message = "Select a script that should be invoked when sample rate changes."
                    
                    panel.begin { response in
                        let path = panel.url?.path
                        DispatchQueue.main.async { [weak defaults] in
                            defaults?.shellScriptPath = path
                        }
                    }
                }
                
                Button("Clear Selection") {
                    defaults.shellScriptPath = nil
                }
                
                Text(defaults.shellScriptPath ?? "No selection")
                
            } label: {
                Text("Scripting")
            }
            
            Button {
                NSApp.terminate(self)
            } label: {
                Text("Quit LosslessSwitcher")
            }
        }
    }
}
