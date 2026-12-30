//
//  SwitchPause.swift
//  LosslessSwitcher
//
//  Stops the app from changing the sample rate, the bit depth, or both for a while.
//

import Combine
import Foundation

struct SwitchPauseState: Codable, Equatable {
    enum Part: CaseIterable { case sampleRate, bitDepth }
    
    struct Pause: Codable, Equatable {
        let minutes: Int
        let end: Date
    }
    
    /// What the app may change the device to.
    struct Target: Equatable {
        let sampleRate: Double
        let bitDepth: Int? // nil leaves it alone
    }
    
    var sampleRate: Pause?
    var bitDepth: Pause?
    
    subscript(part: Part) -> Pause? {
        get { part == .sampleRate ? sampleRate : bitDepth }
        set {
            if part == .sampleRate { sampleRate = newValue }
            else { bitDepth = newValue }
        }
    }
    
    func isPaused(_ part: Part, at date: Date = Date()) -> Bool {
        self[part].map { $0.end > date } ?? false
    }
    
    /// Leaves out what is paused.
    /// - Parameter currentSampleRate: the device's rate now, which is kept while the sample rate is paused.
    /// - Returns: nil if nothing is left to change.
    func allowed(_ target: Target, currentSampleRate: Double?, at date: Date = Date()) -> Target? {
        let bitDepth = isPaused(.bitDepth, at: date) ? nil : target.bitDepth
        guard isPaused(.sampleRate, at: date) else { return Target(sampleRate: target.sampleRate, bitDepth: bitDepth) }
        guard let currentSampleRate, bitDepth != nil else { return nil }
        return Target(sampleRate: currentSampleRate, bitDepth: bitDepth)
    }
}

final class SwitchPause: ObservableObject {
    static let shared = SwitchPause()
    
    /// Pause lengths offered in the menu, in minutes.
    static let options = [30, 60, 120]
    
    private static let key = "SwitchPause"
    
    /// Kept between launches, so that an update or restart doesn't end a pause early.
    @Published private(set) var state: SwitchPauseState {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(state), forKey: Self.key) }
    }
    
    /// Sent on the main queue when a pause ends, by itself or from the menu.
    let resumed = PassthroughSubject<Void, Never>()
    
    private init() {
        let saved = UserDefaults.standard.data(forKey: Self.key)
        state = saved.flatMap { try? JSONDecoder().decode(SwitchPauseState.self, from: $0) } ?? SwitchPauseState()
        for part in SwitchPauseState.Part.allCases {
            if state.isPaused(part) { scheduleEnd(of: part) }
            else { state[part] = nil }
        }
    }
    
    /// - Parameter minutes: how long to pause for from now, or nil to stop pausing.
    func pause(_ parts: [SwitchPauseState.Part], minutes: Int?) {
        let wasPaused = parts.contains { state[$0] != nil }
        let pause = minutes.map { SwitchPauseState.Pause(minutes: $0, end: Date().addingTimeInterval(Double($0) * 60)) }
        var newState = state
        parts.forEach { newState[$0] = pause }
        state = newState
        
        if pause != nil { parts.forEach(scheduleEnd) }
        else if wasPaused { resumed.send() }
    }
    
    private func scheduleEnd(of part: SwitchPauseState.Part) {
        guard let pause = state[part] else { return }
        // wall time, so that time asleep counts too
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + pause.end.timeIntervalSinceNow) { [weak self] in
            // a pause that was changed since then has its own end
            guard let self, self.state[part] == pause else { return }
            self.state[part] = nil
            self.resumed.send()
        }
    }
}
