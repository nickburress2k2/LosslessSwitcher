//
//  Console.swift
//  Quality
//
//  Created by Vincent Neo on 19/4/22.
//
// https://developer.apple.com/forums/thread/677068

import OSLog
import Cocoa

struct SimpleConsole {
    let date: Date
    let message: String
}

enum EntryType: String {
    case music = "com.apple.Music"
    case coreAudio = "com.apple.coreaudio"
    case coreMedia = "com.apple.coremedia"
    
    var predicate: NSPredicate {
        // Only decoder format lines are parsed. Filtering here keeps long look-backs cheap.
        NSPredicate(format: "(subsystem = %@) AND (process = %@) AND (composedMessage CONTAINS %@)",
                    argumentArray: [rawValue, "Music", "Input format:"])
    }
}

class Console {
    static func getEntries(type: EntryType, since: Date) throws -> [SimpleConsole] {
        var messages = [SimpleConsole]()
        let store = try OSLogStore.local()
        let position = store.position(date: since)
        let entries = try store.getEntries(with: [], at: position, matching: type.predicate)
        // for some reason AnySequence to Array turns it into a empty array?
        for entry in entries {
            let consoleMessage = SimpleConsole(date: entry.date, message: entry.composedMessage)
            //print((date: entry.date, message: entry.composedMessage))
            messages.append(consoleMessage)
        }
        
        return messages.reversed()
    }
}
