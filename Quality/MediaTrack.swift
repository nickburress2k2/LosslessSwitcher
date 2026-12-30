//
//  MediaTrack.swift
//  LosslessSwitcher
//
//  Created by Vincent Neo on 1/5/22.
//

import Foundation
import PrivateMediaRemote
import MediaRemoteAdapter

/// Bundle identifier prefixes of web browsers. Prefix matching also covers
/// beta/canary builds and web apps (e.g. "com.google.Chrome.app.xxxx").
enum WebAudioSources {
    private static let browserPrefixes = [
        "com.apple.Safari",
        "com.apple.WebKit", // Safari's media helper processes (e.g. com.apple.WebKit.GPU)
        "com.google.Chrome",
        "org.mozilla.firefox",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "company.thebrowser.Browser", // Arc
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "org.chromium.Chromium",
        "app.zen-browser.zen"
    ]
    
    static func isBrowser(_ bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return browserPrefixes.contains(where: { bundleIdentifier.hasPrefix($0) })
    }
}

struct MediaTrack: Equatable, Hashable {
    
    let isMusicApp: Bool
    let bundleIdentifier: String?
    let id: String?
    
    let title: String?
    let album: String?
    let artist: String?
    let trackNumber: String?
    
    var isWebAudio: Bool {
        WebAudioSources.isBrowser(bundleIdentifier)
    }
    
    init(mediaRemote info: [String : Any]) {
        self.bundleIdentifier = nil
        self.id = info[kMRMediaRemoteNowPlayingInfoUniqueIdentifier] as? String
        self.isMusicApp = info[kMRMediaRemoteNowPlayingInfoIsMusicApp] as? Bool ?? false
        self.title = info[kMRMediaRemoteNowPlayingInfoTitle] as? String
        self.album = info[kMRMediaRemoteNowPlayingInfoAlbum] as? String
        self.artist = info[kMRMediaRemoteNowPlayingInfoArtist] as? String
        self.trackNumber = info[kMRMediaRemoteNowPlayingInfoTrackNumber] as? String
    }
    
    init(trackInfo: TrackInfo) {
        let payload = trackInfo.payload
        self.id = payload.uniqueIdentifier
        self.bundleIdentifier = payload.bundleIdentifier
        self.isMusicApp = payload.bundleIdentifier == "com.apple.Music"
        self.title = payload.title
        self.album = payload.album
        self.artist = payload.artist
        self.trackNumber = nil
    }
}
