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
    private var pauseCancellable: AnyCancellable?
    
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
    private var deviceChangeWorkItem: DispatchWorkItem?
    
    private struct ScriptRun: Equatable {
        let path: String
        let arguments: [String]
    }
    /// Only used on the main queue.
    private var lastScriptRun: ScriptRun?
    
    /// Format of the imported file that is playing, shown in the menu. Nil for other tracks.
    @Published var localFileFormat: LocalFileFormat?
    /// Answer for the track change / resume at `anchor`, so Music is only asked once for each.
    /// Only used on `processQueue`.
    private var localFileLookup: (anchor: Date, result: LocalFileLookup)?
    
    init() {
        self.outputDevices = self.coreAudio.allOutputDevices
        self.defaultOutputDevice = self.coreAudio.defaultOutputDevice
        self.selectedOutputDevice = savedOutputDevice
        self.getDeviceSampleRate()
        
        changesCancellable =
            NotificationCenter.default.publisher(for: .deviceListChanged).sink(receiveValue: { _ in
                self.outputDevices = self.coreAudio.allOutputDevices
                // Unplugged: use the default device meanwhile. Plugged in again: it is a new object.
                let saved = self.savedOutputDevice
                if self.selectedOutputDevice != saved { self.selectedOutputDevice = saved }
            })
        
        defaultChangesCancellable =
            NotificationCenter.default.publisher(for: .defaultOutputDeviceChanged).sink(receiveValue: { _ in
                self.defaultOutputDevice = self.coreAudio.defaultOutputDevice
                if self.selectedOutputDevice == nil { self.outputDeviceDidChange() }
            })
        
        // published before the property changes, so wait until it has
        outputSelectionCancellable = $selectedOutputDevice.dropFirst().receive(on: DispatchQueue.main).sink(receiveValue: { _ in
            self.outputDeviceDidChange()
        })
        
        enableBitDepthDetectionCancellable = Defaults.shared.$userPreferBitDepthDetection.sink(receiveValue: { newValue in
            self.enableBitDepthDetection = newValue
        })
        
        pauseCancellable = SwitchPause.shared.resumed.sink { [weak self] in
            self?.switchToPlayingFormat()
        }

        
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
    
    /// The device chosen in the menu, if it is connected.
    private var savedOutputDevice: AudioDevice? {
        guard let uid = Defaults.shared.selectedDeviceUID else { return nil }
        return outputDevices.first { $0.uid == uid }
    }
    
    /// Switches the new device to what is playing, instead of waiting for the next song.
    private func outputDeviceDidChange() {
        getDeviceSampleRate()
        // Plugging in a device can change the device more than once in a row.
        deviceChangeWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in self?.switchToPlayingFormat() }
        deviceChangeWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }
    
    func getDeviceSampleRate() {
        let defaultDevice = self.selectedOutputDevice ?? self.defaultOutputDevice
        guard let defaultDevice, let sampleRate = defaultDevice.nominalSampleRate else { return }
        self.updateSampleRate(sampleRate, bitDepth: currentBitDepth(of: defaultDevice))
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
        
        let targetBitDepth = Defaults.shared.webAudioBitDepth
        let wanted = SwitchPauseState.Target(sampleRate: nearest, bitDepth: enableBitDepthDetection && targetBitDepth > 0 ? targetBitDepth : nil)
        guard let allowed = SwitchPause.shared.state.allowed(wanted, currentSampleRate: device.nominalSampleRate) else { return }
        
        print("[web audio] target \(target) Hz, nearest supported \(nearest) Hz, device currently \(device.nominalSampleRate ?? 0) Hz")
        
        if let bitDepth = allowed.bitDepth,
           let format = closestFormat(of: device, sampleRate: allowed.sampleRate, bitDepth: bitDepth) {
            self.setFormats(device: device, format: format) // sets the sample rate too
            self.updateSampleRate(allowed.sampleRate, bitDepth: Int(format.mBitsPerChannel))
            return
        }
        
        if device.nominalSampleRate != allowed.sampleRate {
            device.setNominalSampleRate(allowed.sampleRate)
        }
        self.updateSampleRate(allowed.sampleRate, bitDepth: currentBitDepth(of: device))
    }
    
    /// The device's format to switch to. Keeps its number of channels, so that surround stays surround.
    private func closestFormat(of device: AudioDevice, sampleRate: Float64, bitDepth: Int) -> AudioStreamBasicDescription? {
        guard let stream = device.streams(scope: .output)?.first else { return nil }
        let formats = stream.availablePhysicalFormats?.map { $0.mFormat } ?? []
        return formats.closest(sampleRate: sampleRate, bitDepth: bitDepth, channels: stream.physicalFormat.map { Int($0.mChannelsPerFrame) })
    }
    
    /// The bit depth the device has now, for when it is not being changed.
    private func currentBitDepth(of device: AudioDevice) -> Int? {
        device.streams(scope: .output)?.first?.physicalFormat.map { Int($0.mBitsPerChannel) }
    }
    
    /// Catches up with what is playing after a pause, or on another device. Detection carries on during a pause.
    private func switchToPlayingFormat() {
        let device = self.selectedOutputDevice ?? self.defaultOutputDevice
        processQueue.async { [weak self] in
            guard let self else { return }
            // the user may have changed the device by hand during the pause
            let sampleRate = device?.nominalSampleRate
            guard sampleRate != self.previousSampleRate else { return }
            self.previousSampleRate = sampleRate
            DispatchQueue.main.async { self.lastScriptRun = nil }
        }
        guard lastIsPlaying != false else { return } // done when playback resumes
        if isWebAudioActive {
            webAudioSettingsDidChange()
            return
        }
        guard currentTrack?.isMusicApp == true, let stat = musicTrackStat,
              let device, let supported = device.nominalSampleRates else { return }
        processQueue.async { [weak self] in
            self?.apply(stat, to: device, supported: supported)
        }
    }
    
    /// Applies a new menu choice right away if web audio is playing.
    func webAudioSettingsDidChange() {
        guard isWebAudioActive, lastIsPlaying != false else { return }
        processQueue.async { [weak self] in
            self?.switchToWebAudioSampleRate()
        }
    }
    
    /// Applies the menu choice right away if a Music track is playing.
    func localFileSettingDidChange() {
        if Defaults.shared.userPreferLocalFileDetection {
            LocalFileDetector.requestPermission()
        }
        else {
            localFileFormat = nil
        }
        guard currentTrack?.isMusicApp == true else { return }
        processQueue.async { [weak self] in
            self?.localFileLookup = nil
            self?.switchLatestSampleRate(recursion: true)
        }
    }
    
    /// Switches to the format of the playing track if it is an imported file.
    /// - Returns: true if it is one, so the log should not be used.
    private func switchToLocalFile(_ detection: DetectionContext) -> Bool {
        guard Defaults.shared.userPreferLocalFileDetection,
              let track = currentTrack, track.isMusicApp else { return false }
        
        if let known = localFileLookup, known.anchor == detection.anchor {
            if case .file = known.result { return true } // already switched
            return false
        }
        
        let result = LocalFileDetector.lookUpCurrentTrack(title: track.title)
        // The track changed during the lookup. The new one has its own detection.
        guard self.detection?.anchor == detection.anchor else { return true }
        print("[local file] \(track.title ?? "nil"): \(result)")
        
        guard result != .unknown else { return false } // ask again at the next check
        localFileLookup = (detection.anchor, result)
        guard case .file(let format) = result else { return false }
        
        let stat = CMPlayerStats(sampleRate: format.sampleRate, bitDepth: format.bitDepth, date: detection.anchor, priority: 10)
        DispatchQueue.main.async {
            guard self.detection?.anchor == detection.anchor, self.currentTrack?.isMusicApp == true else { return }
            self.musicTrackStat = stat
            self.localFileFormat = format
        }
        if let device = self.selectedOutputDevice ?? self.defaultOutputDevice, let supported = device.nominalSampleRates {
            self.apply(stat, to: device, supported: supported)
        }
        return true
    }
    
    /// - Parameter stats: entries already read from the log. Reads the log if nil.
    func switchLatestSampleRate(recursion: Bool = false, stats: [CMPlayerStats]? = nil) {
        // Web audio uses a fixed rate, see switchToWebAudioSampleRate()
        if isWebAudioActive { return }
        
        guard let detection = self.detection else { return }
        
        if switchToLocalFile(detection) { return }
        
        let allStats = stats ?? self.getAllStats(since: detection.logStart)
        let defaultDevice = self.selectedOutputDevice ?? self.defaultOutputDevice
        
        if let first = detection.selectStat(from: allStats), let device = defaultDevice, let supported = device.nominalSampleRates {
            DispatchQueue.main.async {
                // the track may have changed while the log was being read
                guard self.detection?.anchor == detection.anchor, self.currentTrack?.isMusicApp == true else { return }
                self.musicTrackStat = first
            }
            
            let sampleRate = Float64(first.sampleRate)
            
            if self.currentTrack == self.previousTrack, let prevSampleRate = currentSampleRate, prevSampleRate > sampleRate {
                print("same track, prev sample rate is higher")
                return
            }
            
            if sampleRate == 48000 && !recursion {
                processQueue.asyncAfter(deadline: .now() + 1) {
                    self.switchLatestSampleRate(recursion: true)
                }
            }
            
            self.apply(first, to: device, supported: supported)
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
    
    /// Switches the device to the supported format closest to `stat`.
    private func apply(_ stat: CMPlayerStats, to device: AudioDevice, supported: [Float64]) {
        let sampleRate = Float64(stat.sampleRate)
        
        // https://stackoverflow.com/a/65060134
        var nearest = supported.min(by: {
            abs($0 - sampleRate) < abs($1 - sampleRate)
        })
        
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
        
        guard let wantedRate = nearest else { return }
        // With bit depth switching off, a sample rate that is paused leaves nothing to change.
        let wanted = SwitchPauseState.Target(sampleRate: wantedRate, bitDepth: stat.bitDepth)
        let pause = SwitchPause.shared.state
        guard let allowed = pause.allowed(wanted, currentSampleRate: device.nominalSampleRate),
              enableBitDepthDetection || !pause.isPaused(.sampleRate) else { return }
        nearest = allowed.sampleRate
        
        // There is a sample rate but no bit depth: switch the sample rate only
        // and leave the device's current bit depth alone.
        guard let bitDepth = allowed.bitDepth else {
            if let nearest = nearest {
                if nearest != previousSampleRate {
                    device.setNominalSampleRate(nearest)
                }
                self.updateSampleRate(nearest, bitDepth: currentBitDepth(of: device))
                if let currentTrack = currentTrack {
                    self.trackAndSample[currentTrack] = nearest
                }
            }
            return
        }
        
        if let suitableFormat = closestFormat(of: device, sampleRate: allowed.sampleRate, bitDepth: bitDepth) {
            print("NEAREST FORMAT \(suitableFormat)")
            if enableBitDepthDetection {
                self.setFormats(device: device, format: suitableFormat)
            }
            else if suitableFormat.mSampleRate != previousSampleRate { // bit depth disabled
                device.setNominalSampleRate(suitableFormat.mSampleRate)
            }
            self.updateSampleRate(suitableFormat.mSampleRate,
                                  bitDepth: enableBitDepthDetection ? Int(suitableFormat.mBitsPerChannel) : currentBitDepth(of: device))
            if let currentTrack = currentTrack {
                self.trackAndSample[currentTrack] = suitableFormat.mSampleRate
                self.trackAndBitDepth[currentTrack] = Int(suitableFormat.mBitsPerChannel)
            }
        }

//            if let nearest = nearest {
//                let nearestSampleRate = nearest.element
//                if nearestSampleRate != previousSampleRate {
//                    device.setNominalSampleRate(nearestSampleRate)
//                    self.updateSampleRate(nearestSampleRate)
//                    if let currentTrack = currentTrack {
//                        self.trackAndSample[currentTrack] = nearestSampleRate
//                    }
//                }
//            }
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
            self.runUserScript(sampleRate, bitDepth: bitDepth)
        }
    }
    
    /// Runs the script if the format has changed. Each song is checked several times.
    private func runUserScript(_ sampleRate: Float64, bitDepth: Int?) {
        guard let scriptPath = Defaults.shared.shellScriptPath else { return }
        let argumentSampleRate = String(Int(sampleRate))
        var arguments = [argumentSampleRate]
        
        // Add bit depth as second argument if available
        if let bitDepth = bitDepth {
            arguments.append(String(bitDepth))
        }
        
        let run = ScriptRun(path: scriptPath, arguments: arguments)
        guard run != lastScriptRun else { return }
        lastScriptRun = run
        
        // the task must not see later changes
        let runArguments = arguments
        Task.detached {
            let scriptURL = URL(fileURLWithPath: scriptPath)
            do {
                let task = try NSUserUnixTask(url: scriptURL)
                try await task.execute(withArguments: runArguments)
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
            if self.switchToLocalFile(detection) { return }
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
        if trackChanged { self.localFileFormat = nil }
        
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
