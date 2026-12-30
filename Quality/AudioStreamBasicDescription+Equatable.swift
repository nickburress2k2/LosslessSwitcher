//
//  AudioStreamBasicDescription+Equatable.swift
//  LosslessSwitcher
//
//  Created by Vincent Neo on 2/1/23.
//

import CoreAudioTypes

extension AudioStreamBasicDescription: Equatable {
    public static func == (lhs: AudioStreamBasicDescription, rhs: AudioStreamBasicDescription) -> Bool {
        return lhs.mSampleRate == rhs.mSampleRate && lhs.mBitsPerChannel == rhs.mBitsPerChannel
    }
}

extension Array where Element == AudioStreamBasicDescription {
    /// The format at `sampleRate` with the closest bit depth, and then the closest number of channels.
    /// Non-mixable formats are for apps that take over the device: others may play no sound with them.
    func closest(sampleRate: Float64, bitDepth: Int, channels: Int?) -> AudioStreamBasicDescription? {
        let atRate = filter { $0.mSampleRate == sampleRate }
        let mixable = atRate.filter { $0.mFormatFlags & kAudioFormatFlagIsNonMixable == 0 }
        
        func distance(_ format: AudioStreamBasicDescription) -> (Int, Int) {
            (abs(Int(format.mBitsPerChannel) - bitDepth), channels.map { abs(Int(format.mChannelsPerFrame) - $0) } ?? 0)
        }
        return (mixable.isEmpty ? atRate : mixable).min { distance($0) < distance($1) }
    }
}
