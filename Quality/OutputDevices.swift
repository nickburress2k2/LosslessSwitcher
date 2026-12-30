//
//  OutputDevices.swift
//  Quality
//
//  Created by Vincent Neo on 20/4/22.
//

import Combine
import Foundation
import SimplyCoreAudio
import CoreAudioTypes
import MediaRemoteAdapter

class OutputDevices: ObservableObject {
    @Published var selectedOutputDevice: AudioDevice? // auto if nil
    @Published var defaultOutputDevice: AudioDevice?
    @Published var outputDevices = [AudioDevice]()
    @Published var currentSampleRate: Float64?
    @Published var currentBitDepth: Int?
    @Published var enableBitDepthDetection = Defaults.shared.userPreferBitDepthDetection
    
    private var enableBitDepthDetectionCancellable: AnyCancellable?
    
    private let coreAudio = SimplyCoreAudio()
    
    private var changesCancellable: AnyCancellable?
    private var defaultChangesCancellable: AnyCancellable?
    private var timerCancellable: AnyCancellable?
    private var outputSelectionCancellable: AnyCancellable?
    
    private var consoleQueue = DispatchQueue(label: "consoleQueue", qos: .userInteractive)
    
    private var processQueue = DispatchQueue(label: "processQueue", qos: .userInitiated)
    
    private var previousSampleRate: Float64?
    private var previousBitDepth: Int?
    var trackAndSample = [MediaTrack : Float64]()
    var trackAndBitDepth = [MediaTrack : Int]()
    var previousTrack: MediaTrack?
    var currentTrack: MediaTrack?
    
    var timerActive = false
    var timerCalls = 0
    
    /// When the track change / resume that started the current detection happened.
    private var detectionAnchor: Date?
    private var lastIsPlaying: Bool?
    
    init() {
        self.outputDevices = self.coreAudio.allOutputDevices
        self.defaultOutputDevice = self.coreAudio.defaultOutputDevice
        self.getDeviceSampleRate()
        
        changesCancellable =
            NotificationCenter.default.publisher(for: .deviceListChanged).sink(receiveValue: { _ in
                self.outputDevices = self.coreAudio.allOutputDevices
            })
        
        defaultChangesCancellable =
            NotificationCenter.default.publisher(for: .defaultOutputDeviceChanged).sink(receiveValue: { _ in
                self.defaultOutputDevice = self.coreAudio.defaultOutputDevice
                self.getDeviceSampleRate()
            })
        
        outputSelectionCancellable = $selectedOutputDevice.sink(receiveValue: { _ in
            self.getDeviceSampleRate()
        })
        
        enableBitDepthDetectionCancellable = Defaults.shared.$userPreferBitDepthDetection.sink(receiveValue: { newValue in
            self.enableBitDepthDetection = newValue
        })

        
    }
    
    deinit {
        changesCancellable?.cancel()
        defaultChangesCancellable?.cancel()
        timerCancellable?.cancel()
        enableBitDepthDetectionCancellable?.cancel()
        //timer.upstream.connect().cancel()
    }
    
    func renewTimer() {
        if timerCancellable != nil { return }
        timerCancellable = Timer
            .publish(every: 2, on: .main, in: .default)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.timerCalls += 1
                if self.timerCalls >= 5 {
                    self.timerCalls = 0
                    self.timerCancellable?.cancel()
                    self.timerCancellable = nil
                }
                else {
                    self.processQueue.async {
                        self.switchLatestSampleRate()
                    }
                }
            }
    }
    
    func getDeviceSampleRate() {
        let defaultDevice = self.selectedOutputDevice ?? self.defaultOutputDevice
        guard let sampleRate = defaultDevice?.nominalSampleRate else { return }
        self.updateSampleRate(sampleRate, bitDepth: nil)
    }
    
    func getAllStats() -> [CMPlayerStats] {
        var allStats = [CMPlayerStats]()
        
        do {
            let coreAudioLogs = try Console.getRecentEntries(type: .coreAudio)
            allStats.append(contentsOf: CMPlayerParser.parseCoreAudioConsoleLogs(coreAudioLogs))
            print("[getAllStats] \(allStats)")
        }
        catch {
            print("[getAllStats, error] \(error)")
        }
        
        return allStats
    }
    
    /// Picks the decoder log entry that belongs to the track that just started.
    ///
    /// Music also logs the *next* track's format while it pre-buffers it, so "the newest entry"
    /// can be the wrong track. The right entry is the one logged closest to the track change.
    private func selectStat(from stats: [CMPlayerStats]) -> CMPlayerStats? {
        guard let anchor = detectionAnchor else { return stats.first }
        
        let lower = anchor.addingTimeInterval(-1.5)
        let upper = anchor.addingTimeInterval(8)
        
        let nearAnchor = stats.filter { $0.date >= lower && $0.date <= upper }
        if let best = nearAnchor.min(by: {
            abs($0.date.timeIntervalSince(anchor)) < abs($1.date.timeIntervalSince(anchor))
        }) {
            return best
        }
        
        // Natural transitions: Music can log the next track's format a few seconds
        // before MediaRemote reports the change, so fall back to the newest earlier entry.
        return stats.filter { $0.date < lower }.max(by: { $0.date < $1.date })
    }
    
    /// True when a browser is the now-playing app and web audio switching is enabled.
    private var isWebAudioActive: Bool {
        guard Defaults.shared.userPreferWebAudioSwitching else { return false }
        return currentTrack?.isWebAudio ?? false
    }
    
    /// Browsers don't write the log lines we parse, and don't expose the stream's real
    /// sample rate, so web audio is switched to the fixed rate chosen in the menu.
    func switchToWebAudioSampleRate() {
        let device = self.selectedOutputDevice ?? self.defaultOutputDevice
        guard let device, let supported = device.nominalSampleRates, !supported.isEmpty else { return }
        
        let target = Defaults.shared.webAudioSampleRate
        guard let nearest = supported.min(by: { abs($0 - target) < abs($1 - target) }) else { return }
        
        print("[web audio] target \(target) Hz, nearest supported \(nearest) Hz, device currently \(device.nominalSampleRate ?? 0) Hz")
        if device.nominalSampleRate != nearest {
            device.setNominalSampleRate(nearest)
        }
        self.updateSampleRate(nearest, bitDepth: nil)
    }
    
    func switchLatestSampleRate(recursion: Bool = false) {
        // Web audio uses a fixed rate, see switchToWebAudioSampleRate()
        if isWebAudioActive { return }
        
        let allStats = self.getAllStats()
        let defaultDevice = self.selectedOutputDevice ?? self.defaultOutputDevice
        
        if let first = selectStat(from: allStats), let device = defaultDevice, let supported = device.nominalSampleRates {
            let sampleRate = Float64(first.sampleRate)
            let bitDepth = first.bitDepth.map { Int32($0) }
            
            if self.currentTrack == self.previousTrack, let prevSampleRate = currentSampleRate, prevSampleRate > sampleRate {
                print("same track, prev sample rate is higher")
                return
            }
            
            if sampleRate == 48000 && !recursion {
                processQueue.asyncAfter(deadline: .now() + 1) {
                    self.switchLatestSampleRate(recursion: true)
                }
            }
            
            let formats = self.getFormats(bestStat: first, device: device) ?? []
            
            // https://stackoverflow.com/a/65060134
            var nearest = supported.min(by: {
                abs($0 - sampleRate) < abs($1 - sampleRate)
            })
            
            let nearestBitDepth: AudioStreamBasicDescription? = bitDepth.flatMap { bitDepth in
                formats.min(by: {
                    abs(Int32($0.mBitsPerChannel) - bitDepth) < abs(Int32($1.mBitsPerChannel) - bitDepth)
                })
            }
            

            if Defaults.shared.userPreferSampleRateMultiples,
                let nearestSampleRate = nearest,
                nearestSampleRate != sampleRate {
                    
                    // Cast to Int for mathematically safe modulo operations
                    let sourceInt = Int(sampleRate)
                    let is44kFamily = sourceInt % 44100 == 0
                    let baseRate = is44kFamily ? 44100 : 48000
                    
                    // Filter supported rates to match the family AND be strictly less than the source
                    let familyRates = supported.filter {
                        Int($0) % baseRate == 0 && $0 < sampleRate
                    }
                    
                    // Fall back to the highest available matching rate
                    if let bestMatch = familyRates.max() {
                        nearest = bestMatch
                    }
                }
            
            // The log gave a sample rate but no bit depth: switch the sample rate only
            // and leave the device's current bit depth alone.
            if bitDepth == nil {
                if let nearest = nearest {
                    if nearest != previousSampleRate {
                        defaultDevice?.setNominalSampleRate(nearest)
                    }
                    self.updateSampleRate(nearest, bitDepth: nil)
                    if let currentTrack = currentTrack {
                        self.trackAndSample[currentTrack] = nearest
                    }
                }
                return
            }
            
            let nearestFormat = formats.filter({
                $0.mSampleRate == nearest && $0.mBitsPerChannel == nearestBitDepth?.mBitsPerChannel
            })
            
            print("NEAREST FORMAT \(nearestFormat)")
            
            if let suitableFormat = nearestFormat.first {
                if enableBitDepthDetection {
                    self.setFormats(device: defaultDevice, format: suitableFormat)
                }
                else if suitableFormat.mSampleRate != previousSampleRate { // bit depth disabled
                    defaultDevice?.setNominalSampleRate(suitableFormat.mSampleRate)
                }
                self.updateSampleRate(suitableFormat.mSampleRate, bitDepth: Int(suitableFormat.mBitsPerChannel))
                if let currentTrack = currentTrack {
                    self.trackAndSample[currentTrack] = suitableFormat.mSampleRate
                    self.trackAndBitDepth[currentTrack] = Int(suitableFormat.mBitsPerChannel)
                }
            }

//            if let nearest = nearest {
//                let nearestSampleRate = nearest.element
//                if nearestSampleRate != previousSampleRate {
//                    defaultDevice?.setNominalSampleRate(nearestSampleRate)
//                    self.updateSampleRate(nearestSampleRate)
//                    if let currentTrack = currentTrack {
//                        self.trackAndSample[currentTrack] = nearestSampleRate
//                    }
//                }
//            }
        }
        else if !recursion {
            processQueue.asyncAfter(deadline: .now() + 1) {
                self.switchLatestSampleRate(recursion: true)
            }
        }
        else {
//                print("cache \(self.trackAndSample)")
            if self.currentTrack == self.previousTrack {
                print("same track, ignore cache")
                return
            }
//            if let currentTrack = currentTrack, let cachedSampleRate = trackAndSample[currentTrack] {
//                print("using cached data")
//                if cachedSampleRate != previousSampleRate {
//                    defaultDevice?.setNominalSampleRate(cachedSampleRate)
//                    self.updateSampleRate(cachedSampleRate)
//                }
//            }
        }

    }
    
    func getFormats(bestStat: CMPlayerStats, device: AudioDevice) -> [AudioStreamBasicDescription]? {
        // new sample rate + bit depth detection route
        let streams = device.streams(scope: .output)
        let availableFormats = streams?.first?.availablePhysicalFormats?.compactMap({$0.mFormat})
        return availableFormats
    }
    
    func setFormats(device: AudioDevice?, format: AudioStreamBasicDescription?) {
        guard let device, let format else { return }
        let streams = device.streams(scope: .output)
        if streams?.first?.physicalFormat != format {
            streams?.first?.physicalFormat = format
        }
    }
    
    func updateSampleRate(_ sampleRate: Float64, bitDepth: Int?) {
        self.previousSampleRate = sampleRate
        self.previousBitDepth = bitDepth
        DispatchQueue.main.async { [self] in
            let readableSampleRate = sampleRate / 1000
            self.currentSampleRate = readableSampleRate
            self.currentBitDepth = bitDepth
        }
        self.runUserScript(sampleRate, bitDepth: bitDepth)
    }
    
    func runUserScript(_ sampleRate: Float64, bitDepth: Int?) {
        guard let scriptPath = Defaults.shared.shellScriptPath else { return }
        let argumentSampleRate = String(Int(sampleRate))
        var arguments = [argumentSampleRate]
        
        // Add bit depth as second argument if available
        if let bitDepth = bitDepth {
            arguments.append(String(bitDepth))
        }
        
        Task.detached {
            let scriptURL = URL(fileURLWithPath: scriptPath)
            do {
                let task = try NSUserUnixTask(url: scriptURL)
                try await task.execute(withArguments: arguments)
            }
            catch {
                print("TASK ERR \(error)")
            }
        }
    }
    
    private func isSameTrack(_ a: MediaTrack?, _ b: MediaTrack) -> Bool {
        guard let a = a, a.bundleIdentifier == b.bundleIdentifier else { return false }
        if let idA = a.id, let idB = b.id { return idA == idB }
        return a.title == b.title && a.artist == b.artist && a.album == b.album
    }
    
    func trackDidChange(_ newTrack: TrackInfo) {
        let newMediaTrack = MediaTrack(trackInfo: newTrack)
        let isPlaying = newTrack.payload.isPlaying
        
        let trackChanged = !isSameTrack(self.currentTrack, newMediaTrack)
        let resumed = (self.lastIsPlaying == false) && (isPlaying != false)
        if let isPlaying = isPlaying { self.lastIsPlaying = isPlaying }
        
        // MediaRemote also reports queue, metadata and artwork changes in the middle of a
        // track, and Music logs the next track's format while pre-buffering it. Detecting on
        // every callback therefore switched to the next track's rate mid-song (issue #231).
        // Only a real track change or a resume is worth detecting.
        guard trackChanged || resumed else { return }
        
        self.previousTrack = self.currentTrack
        self.currentTrack = newMediaTrack
        self.detectionAnchor = Date().addingTimeInterval(-1) // callbacks are delayed by 1s
        
        print("[trackDidChange] \(trackChanged ? "track changed" : "resumed") app=\(newTrack.payload.bundleIdentifier ?? "nil") webAudio=\(isWebAudioActive)")
        
        // restart the polling window for this event
        timerCancellable?.cancel()
        timerCancellable = nil
        timerCalls = 0
        
        if isWebAudioActive {
            if isPlaying != false {
                processQueue.async { [weak self] in
                    self?.switchToWebAudioSampleRate()
                }
            }
            return
        }
        
        self.renewTimer()
        processQueue.async { [unowned self] in
            self.switchLatestSampleRate()
        }
    }
}
