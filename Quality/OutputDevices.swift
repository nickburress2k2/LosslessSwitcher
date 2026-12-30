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
    
    /// Describes the track change / resume that started the current detection.
    private var detection: DetectionContext?
    
    // The Music track that is, or was last, playing. Kept while another app is now playing.
    private var musicTrack: MediaTrack?
    private var musicTrackStart: Date?
    private var musicTrackStat: CMPlayerStats?
    private var musicTrackDetection: DetectionContext?
    
    /// When the playing Music track is expected to reach its end.
    private var expectedEnd: Date?
    private var prefetchWorkItem: DispatchWorkItem?
    /// Log entries read shortly before the playing Music track ends.
    private var prefetchedStats: [CMPlayerStats]?
    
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
    
    func getAllStats(since: Date) -> [CMPlayerStats] {
        var allStats = [CMPlayerStats]()
        
        do {
            let coreAudioLogs = try Console.getEntries(type: .coreAudio, since: since)
            allStats.append(contentsOf: CMPlayerParser.parseCoreAudioConsoleLogs(coreAudioLogs))
            print("[getAllStats] \(allStats)")
        }
        catch {
            print("[getAllStats, error] \(error)")
        }
        
        return allStats
    }
    
    /// True when a browser is the now-playing app and web audio switching is enabled.
    private var isWebAudioActive: Bool {
        guard Defaults.shared.userPreferWebAudioSwitching else { return false }
        return currentTrack?.isWebAudio ?? false
    }
    
    /// Browsers don't write the log lines we parse, and don't expose the stream's real
    /// sample rate or bit depth, so web audio is switched to the fixed ones chosen in the menu.
    func switchToWebAudioSampleRate() {
        let device = self.selectedOutputDevice ?? self.defaultOutputDevice
        guard let device, let supported = device.nominalSampleRates, !supported.isEmpty else { return }
        
        let target = Defaults.shared.webAudioSampleRate
        guard let nearest = supported.min(by: { abs($0 - target) < abs($1 - target) }) else { return }
        
        print("[web audio] target \(target) Hz, nearest supported \(nearest) Hz, device currently \(device.nominalSampleRate ?? 0) Hz")
        
        let targetBitDepth = Defaults.shared.webAudioBitDepth
        if enableBitDepthDetection, targetBitDepth > 0,
           let format = webAudioFormat(device: device, sampleRate: nearest, bitDepth: targetBitDepth) {
            self.setFormats(device: device, format: format) // sets the sample rate too
            self.updateSampleRate(nearest, bitDepth: Int(format.mBitsPerChannel))
            return
        }
        
        if device.nominalSampleRate != nearest {
            device.setNominalSampleRate(nearest)
        }
        self.updateSampleRate(nearest, bitDepth: nil)
    }
    
    /// The device's format at `sampleRate` with the bit depth closest to `bitDepth`.
    private func webAudioFormat(device: AudioDevice, sampleRate: Float64, bitDepth: Int) -> AudioStreamBasicDescription? {
        let formats = device.streams(scope: .output)?.first?.availablePhysicalFormats?.map { $0.mFormat } ?? []
        return formats
            // non-mixable formats are for apps that take over the device exclusively
            .filter { $0.mSampleRate == sampleRate && $0.mFormatFlags & kAudioFormatFlagIsNonMixable == 0 }
            .min { abs(Int($0.mBitsPerChannel) - bitDepth) < abs(Int($1.mBitsPerChannel) - bitDepth) }
    }
    
    /// Applies a new menu choice right away if web audio is playing.
    func webAudioSettingsDidChange() {
        guard isWebAudioActive, lastIsPlaying != false else { return }
        processQueue.async { [weak self] in
            self?.switchToWebAudioSampleRate()
        }
    }
    
    /// - Parameter stats: entries already read from the log. Reads the log if nil.
    func switchLatestSampleRate(recursion: Bool = false, stats: [CMPlayerStats]? = nil) {
        // Web audio uses a fixed rate, see switchToWebAudioSampleRate()
        if isWebAudioActive { return }
        
        guard let detection = self.detection else { return }
        
        let allStats = stats ?? self.getAllStats(since: detection.logStart)
        let defaultDevice = self.selectedOutputDevice ?? self.defaultOutputDevice
        
        if let first = detection.selectStat(from: allStats), let device = defaultDevice, let supported = device.nominalSampleRates {
            DispatchQueue.main.async {
                // the track may have changed while the log was being read
                guard self.detection?.anchor == detection.anchor, self.currentTrack?.isMusicApp == true else { return }
                self.musicTrackStat = first
            }
            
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
    
    private func makeDetectionContext(for track: MediaTrack, payload: TrackInfo.Payload) -> DetectionContext {
        var context = DetectionContext(anchor: Date())
        guard track.isMusicApp else { return context }
        
        if isSameTrack(musicTrack, track) {
            // Music can report a new track as paused first and playing a moment later.
            // That is still the same start, so carry on with its detection.
            if let started = musicTrackDetection, context.anchor.timeIntervalSince(started.anchor) < 8 {
                return started
            }
            // resumed, or back from another app
            context.knownStat = musicTrackStat
        }
        else {
            if musicTrack == nil {
                // Launched mid-song: go by when the track was last started, resumed or seeked.
                let measuredAt = payload.timestampEpochMicros.map { Date(timeIntervalSince1970: $0 / 1_000_000) }
                let oldest = Date().addingTimeInterval(-24 * 60 * 60)
                let started = min(max(measuredAt ?? context.anchor, oldest), context.anchor)
                context = DetectionContext(anchor: started, isFirstTrack: true)
            }
            context.previousTrackStart = musicTrackStart
            context.previousTrackSampleRate = musicTrackStat?.sampleRate
            if let expectedEnd {
                context.followsNaturally = abs(context.anchor.timeIntervalSince(expectedEnd)) < 3
            }
            // musicTrackStat is kept: if nothing is logged, the new track has the same format
            musicTrack = track
            musicTrackStart = context.anchor
            musicTrackDetection = context
        }
        return context
    }
    
    /// Finds the format of a track that was already playing at launch. Reads much more of the log
    /// than usual, so it is only done once.
    private func detectFirstTrack(_ detection: DetectionContext) {
        // if the track only just started, give its own entry time to appear
        let delay = max(0, 2 - Date().timeIntervalSince(detection.anchor))
        processQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let stats = self.getAllStats(since: detection.anchor.addingTimeInterval(-3 * 60 * 60))
            guard self.detection?.anchor == detection.anchor else { return }
            self.switchLatestSampleRate(recursion: true, stats: stats)
        }
    }
    
    /// Works out when the playing Music track ends, and reads the log shortly before that, so the
    /// next track's rate is already known when it starts. Music logs it about 20 s ahead.
    private func schedulePrefetch(_ payload: TrackInfo.Payload) {
        guard payload.bundleIdentifier == "com.apple.Music",
              let duration = payload.durationMicros, duration > 0,
              let elapsed = payload.elapsedTimeMicros else { return }
        
        let remaining = (duration - elapsed) / 1_000_000
        guard payload.isPlaying != false else {
            // Music reports a pause as a track ends; only a pause before that moves the end.
            if remaining > 3 {
                expectedEnd = nil
                prefetchWorkItem?.cancel()
            }
            return
        }
        
        let measuredAt = payload.timestampEpochMicros.map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? Date()
        let end = measuredAt.addingTimeInterval(remaining)
        expectedEnd = end
        
        prefetchWorkItem?.cancel()
        let untilEnd = end.timeIntervalSinceNow
        guard untilEnd > 0, let start = musicTrackStart else { return }
        
        let workItem = DispatchWorkItem { [weak self] in
            self?.processQueue.async {
                guard let self else { return }
                let stats = self.getAllStats(since: start.addingTimeInterval(-1.5))
                DispatchQueue.main.async {
                    guard self.musicTrackStart == start else { return }
                    self.prefetchedStats = stats
                }
            }
        }
        prefetchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, untilEnd - 8), execute: workItem)
    }
    
    func trackDidChange(_ newTrack: TrackInfo) {
        // runs last: detection needs the end time of the track before this one
        defer { schedulePrefetch(newTrack.payload) }
        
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
        let detection = makeDetectionContext(for: newMediaTrack, payload: newTrack.payload)
        self.detection = detection
        
        let prefetched = detection.followsNaturally ? self.prefetchedStats : nil
        if newMediaTrack.isMusicApp { self.prefetchedStats = nil }
        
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
        
        if detection.isFirstTrack { detectFirstTrack(detection) }
        
        self.renewTimer()
        processQueue.async { [unowned self] in
            if let prefetched {
                self.switchLatestSampleRate(recursion: true, stats: prefetched)
            }
            self.switchLatestSampleRate()
        }
        // a track the user picked is usually logged within half a second
        processQueue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.switchLatestSampleRate(recursion: true)
        }
    }
}
