//
//  LocalFileDetector.swift
//  LosslessSwitcher
//
//  Finds the format of files the user imported into Music. Music only logs a format for tracks
//  it decodes with the Apple Lossless decoder, so AAC, MP3, AIFF and WAV files never show up in
//  the log. Their format is read from the file itself instead.
//

import AppKit
import AudioToolbox

struct LocalFileFormat: Equatable {
    let sampleRate: Double // Hz
    let bitDepth: Int? // nil for lossy formats, which have none
    
    var description: String {
        let rate = String(format: "%.1f kHz", sampleRate / 1000)
        return bitDepth.map { "\($0) bit / \(rate)" } ?? rate
    }
}

enum LocalFileLookup: Equatable {
    /// The playing track is an imported file.
    case file(LocalFileFormat)
    /// The playing track is streamed, or downloaded from Apple Music. Use the log.
    case notImported
    /// Music could not be asked, or has not moved on to the new track yet.
    case unknown
}

enum LocalFileDetector {
    private static let musicBundleID = "com.apple.Music"
    
    /// Downloads from Apple Music. These can hold several qualities, or are copy protected.
    private static let appleMusicExtensions: Set<String> = ["movpkg", "m4p", "m4v"]
    
    // MARK: Permission
    
    /// Asks for permission to control Music if the user hasn't been asked yet.
    static func requestPermission() {
        // blocks until the prompt is answered
        DispatchQueue.global(qos: .utility).async {
            _ = permissionStatus(askIfNeeded: true)
        }
    }
    
    private static func permissionStatus(askIfNeeded: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: musicBundleID)
        guard let desc = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, askIfNeeded)
    }
    
    // MARK: Lookup
    
    /// Looks up the track Music is playing. Blocks, so don't call it on the main thread.
    /// - Parameter title: title of the track that is expected to be playing.
    static func lookUpCurrentTrack(title: String?) -> LocalFileLookup {
        // Sending an event would launch Music if it isn't running, or wait on the permission prompt.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: musicBundleID).isEmpty,
              permissionStatus(askIfNeeded: false) == noErr else { return .unknown }
        
        // Music can take a moment to move on to the track that MediaRemote already reports.
        for attempt in 0..<4 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.1) }
            if let title, currentTrackProperty("pnam")?.stringValue != title { continue }
            
            guard let url = currentTrackProperty("pLoc")?.fileURLValue else { return .notImported }
            let reportedRate = currentTrackProperty("pSRt")?.doubleValue
            
            // the track may have changed between these events
            if let title, currentTrackProperty("pnam")?.stringValue != title { continue }
            
            if appleMusicExtensions.contains(url.pathExtension.lowercased()) { return .notImported }
            if let format = format(of: url) { return .file(format) }
            // The file can't be read (e.g. no access to its disk): go by what Music says.
            if let reportedRate, reportedRate > 0 {
                return .file(LocalFileFormat(sampleRate: reportedRate, bitDepth: nil))
            }
            return .notImported
        }
        return .unknown
    }
    
    /// Reads a property of Music's `current track`. Codes are from Music's scripting dictionary.
    private static func currentTrackProperty(_ code: String) -> NSAppleEventDescriptor? {
        guard let track = propertySpecifier("pTrk", of: .null()),
              let property = propertySpecifier(code, of: track) else { return nil }
        
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kAECoreSuite),
            eventID: AEEventID(kAEGetData),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: musicBundleID),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(property, forKeyword: keyDirectObject)
        
        let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 2)
        guard let reply, (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0 else { return nil }
        return reply.paramDescriptor(forKeyword: keyDirectObject)
    }
    
    private static func propertySpecifier(_ code: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor? {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: OSType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: NSHFSTypeCodeFromFileType("'\(code)'")), forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier))
    }
    
    // MARK: File format
    
    /// Reads the format from an audio file's header.
    static func format(of url: URL) -> LocalFileFormat? {
        var file: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr, let file else { return nil }
        defer { AudioFileClose(file) }
        
        var description = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioFileGetProperty(file, kAudioFilePropertyDataFormat, &size, &description) == noErr else { return nil }
        
        // HE-AAC files hold a half-rate base layer too. The format list has the best one first.
        var listSize: UInt32 = 0
        if AudioFileGetPropertyInfo(file, kAudioFilePropertyFormatList, &listSize, nil) == noErr {
            let count = Int(listSize) / MemoryLayout<AudioFormatListItem>.stride
            var list = [AudioFormatListItem](repeating: AudioFormatListItem(), count: count)
            if count > 0, AudioFileGetProperty(file, kAudioFilePropertyFormatList, &listSize, &list) == noErr {
                description = list[0].mASBD
            }
        }
        
        guard description.mSampleRate > 0 else { return nil }
        return LocalFileFormat(sampleRate: description.mSampleRate, bitDepth: bitDepth(of: description))
    }
    
    private static func bitDepth(of description: AudioStreamBasicDescription) -> Int? {
        switch description.mFormatID {
        case kAudioFormatLinearPCM:
            return description.mBitsPerChannel > 0 ? Int(description.mBitsPerChannel) : nil
        case kAudioFormatAppleLossless, kAudioFormatFLAC:
            switch description.mFormatFlags {
            case kAppleLosslessFormatFlag_16BitSourceData: return 16
            case kAppleLosslessFormatFlag_20BitSourceData: return 20
            case kAppleLosslessFormatFlag_24BitSourceData: return 24
            case kAppleLosslessFormatFlag_32BitSourceData: return 32
            default: return nil
            }
        default:
            return nil
        }
    }
}
