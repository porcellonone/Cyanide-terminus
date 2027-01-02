//
//  LocationServicesControl.swift
//  CyanideControls
//
//  A Control Center toggle for Location Services. It shows the real state
//  (read with CLLocationManager, which needs no entitlement). With CC Toggles,
//  SpringBoard changes it when asked (Cyanide/tweaks/cc_listener.h), and
//  Cyanide isn't started at all.
//

import AppIntents
import CoreLocation
import SwiftUI
import WidgetKit
import notify

@main
struct CyanideControlsBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 18.0, *) {
            QuickLocationControl()
            QuickRespringControl()
            QuickRebootControl()
            CarPlayControl()
        }
    }
}

@available(iOS 18.0, *)
struct QuickLocationControl: ControlWidget {
    // Reloaded by Cyanide too (CYControlReloader).
    static let kind = "com.zeroxjf.ios-cyanide1.controls.location.quick"

    struct State {
        var isOn: Bool
        var isReady: Bool
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: Provider()) { state in
            ControlWidgetToggle("Location Services", isOn: state.isOn, action: QuickLocationIntent()) { on in
                let status: LocalizedStringKey = !state.isReady ? "Run Cyanide first" : on ? "On" : "Off"
                Label(status, systemImage: on ? "location.fill" : "location.slash.fill")
            }
            .tint(.blue)
            .disabled(!state.isReady)
        }
        .displayName("CC Location Toggle")
        .description("Turns Location Services on or off without opening Cyanide. Needs the CC Toggles package.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: State { State(isOn: true, isReady: true) }

        func currentValue() async throws -> State {
            State(isOn: CLLocationManager.locationServicesEnabled(), isReady: SpringBoardListener.isReady)
        }
    }
}

// Only in the extension: if the app had it too, iOS would start Cyanide to run it.
@available(iOS 18.0, *)
struct QuickLocationIntent: SetValueIntent {
    static let title: LocalizedStringResource = "CC Location Toggle"
    static let isDiscoverable: Bool = false

    @Parameter(title: "Location Services On")
    var value: Bool

    init() {}

    // Afterwards Control Center reads the real state again, so a request that
    // came to nothing shows.
    func perform() async throws -> some IntentResult {
        _ = await SpringBoardListener.setLocation(value)
        return .result()
    }
}

// The names are those in Cyanide/tweaks/cc_listener.h.
enum SpringBoardListener {
    enum Signal: String {
        case locationOn = "com.zeroxjf.ios-cyanide1.location.on"
        case locationOff = "com.zeroxjf.ios-cyanide1.location.off"
        case respring = "com.zeroxjf.ios-cyanide1.respring"
        case reboot = "com.zeroxjf.ios-cyanide1.reboot"
    }

    private static let ready: UInt64 = 1

    /// Whether SpringBoard listens. It says so in the state of `locationOn`, which
    /// notifyd forgets with SpringBoard.
    static var isReady: Bool {
        var token: Int32 = 0
        guard notify_register_check(Signal.locationOn.rawValue, &token) == NOTIFY_STATUS_OK else { return false }
        defer { notify_cancel(token) }
        var state: UInt64 = 0
        return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state == ready
    }

    /// Asks SpringBoard and waits for the change. False if it isn't listening or
    /// nothing came of it.
    static func setLocation(_ enabled: Bool) async -> Bool {
        if CLLocationManager.locationServicesEnabled() == enabled { return true }
        guard isReady else { return false }
        return await post(enabled ? .locationOn : .locationOff) { CLLocationManager.locationServicesEnabled() == enabled }
    }

    /// Respring or reboot: done once the SpringBoard that listened is gone.
    static func restart(_ signal: Signal) async -> Bool {
        guard isReady else { return false }
        return await post(signal) { !isReady }
    }

    private static func post(_ signal: Signal, until done: () -> Bool) async -> Bool {
        guard notify_post(signal.rawValue) == NOTIFY_STATUS_OK else { return false }
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if done() { return true }
        }
        return false
    }
}
