//
//  MenuBarController.swift
//  LosslessSwitcher
//
//  Created by Vincent Neo on 18/6/25.
//

import Observation
import SwiftUI

@Observable
class MenuBarController {
    /// The only one. A second would detect songs and switch the device at the same time as this one.
    static let shared = MenuBarController()
    
    @ObservationIgnored
    var outputDevices: OutputDevices!
    
    @ObservationIgnored
    private var mrController: MediaRemoteController!
    
    private init() {
        self.outputDevices = OutputDevices()
    }
    
    /// Starts following the playing song, and with it switching the device.
    func start() {
        guard mrController == nil else { return }
        mrController = MediaRemoteController(outputDevices: outputDevices)
    }
    
    /// Stops the helper process that reports the playing song. It would outlive the app otherwise.
    func stop() {
        mrController?.stop()
        mrController = nil
    }
}
