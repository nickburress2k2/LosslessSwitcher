//
//  CMPlayerStats.swift
//  Quality
//
//  Created by Vincent Neo on 19/4/22.
//

import Foundation
import OSLog
import Sweep

struct CMPlayerStats {
    let sampleRate: Double // Hz
    let bitDepth: Int? // nil when the log doesn't report a bit depth
    let date: Date
    let priority: Int
}

class CMPlayerParser {
    static func parseCoreAudioConsoleLogs(_ entries: [SimpleConsole]) -> [CMPlayerStats] {
        let kTimeDifferenceAcceptance = 5.0 // seconds
        var lastDate: Date?
        var sampleRate: Double?
        var bitDepth: Int?
        
        var stats = [CMPlayerStats]()
        
        for entry in entries {
            let date = entry.date
            let rawMessage = entry.message

            if let lastDate = lastDate, date.timeIntervalSince(lastDate) > kTimeDifferenceAcceptance {
                sampleRate = nil
                bitDepth = nil
            }
            
            if rawMessage.contains("ACAppleLosslessDecoder.cpp") && rawMessage.contains("Input format:") {
                // each decoder line describes one track; don't carry values between lines
                sampleRate = nil
                bitDepth = nil
                
                if let subSampleRate = rawMessage.firstSubstring(between: "ch, ", and: " Hz") {
                    let strSampleRate = String(subSampleRate).trimmingCharacters(in: .whitespacesAndNewlines)
                    sampleRate = Double(strSampleRate)
                }
                
                if let subBitDepth = rawMessage.firstSubstring(between: "from ", and: "-bit source") {
                    let strBitDepth = String(subBitDepth).trimmingCharacters(in: .whitespacesAndNewlines)
                    bitDepth = Int(strBitDepth)
                }
            }
            
            // Bit depth is optional: some tracks log a sample rate but no "N-bit source".
            if let sr = sampleRate {
                let stat = CMPlayerStats(sampleRate: sr, bitDepth: bitDepth, date: date, priority: 5)
                stats.append(stat)
                sampleRate = nil
                bitDepth = nil
                print("detected stat \(stat)")
            }
            
            lastDate = date
            
        }
        return stats
    }
}

/// What is known about the track being detected, used to find its decoder log entry.
struct DetectionContext {
    /// When the track change / resume happened.
    let anchor: Date
    
    /// Set when a new Music track started: when the Music track before it started.
    var previousTrackStart: Date?
    /// Source sample rate of the Music track before it, if detected.
    var previousTrackSampleRate: Double?
    
    /// True when the previous track played to its end, rather than another track being picked.
    var followsNaturally = false
    
    /// True for the first Music track seen after launch, which may have started long before.
    var isFirstTrack = false
    
    /// Set when the same Music track continues: the entry already detected for it.
    var knownStat: CMPlayerStats?
    
    /// Oldest log entry worth reading.
    var logStart: Date {
        min(previousTrackStart ?? anchor, anchor).addingTimeInterval(-1.5)
    }
    
    /// Picks the decoder log entry that belongs to the track that just started.
    ///
    /// When a track is started, skipped to, resumed or seeked, Music logs its format right away.
    /// When a track simply follows the previous one, Music logged its format while pre-buffering:
    /// typically 20-25 s before the change, but minutes before if the user paused or seeked since.
    func selectStat(from stats: [CMPlayerStats], now: Date = Date()) -> CMPlayerStats? {
        let lower = anchor.addingTimeInterval(-1.5)
        let upper = anchor.addingTimeInterval(8)
        
        let nearAnchor = stats.filter { $0.date >= lower && $0.date <= upper }
        if let best = nearAnchor.min(by: {
            abs($0.date.timeIntervalSince(anchor)) < abs($1.date.timeIntervalSince(anchor))
        }) {
            return best
        }
        
        if let knownStat { return knownStat }
        
        if isFirstTrack {
            // Nothing is known about earlier tracks. The newest entry before this one started is
            // either its own, or that of an earlier track with the same format.
            return stats.filter { $0.date < lower }.max(by: { $0.date < $1.date })
        }
        
        guard let previousTrackStart else { return nil }
        
        // A track the user picked is logged as it starts. Give that entry time to appear
        // before assuming the pre-buffered track is the one playing.
        guard followsNaturally || now.timeIntervalSince(anchor) >= 1.5 else { return nil }
        
        let duringPrevious = stats
            .filter { $0.date >= previousTrackStart && $0.date < lower }
            .sorted { $0.date > $1.date }
        
        // Seeking in the previous track logs that track's format again, possibly after the
        // pre-buffered one, so an entry with a different rate is the one for the new track.
        // If there is none, both tracks have the same rate.
        return duringPrevious.first { $0.sampleRate != previousTrackSampleRate } ?? duringPrevious.first
    }
}
