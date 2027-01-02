//
//  PowerControls.swift
//  CyanideControls
//
//  Control Center buttons for Respring and Reboot (iOS 18+). A respring or
//  reboot has no on/off state to show, so these are buttons rather than
//  toggles. They ask SpringBoard (SpringBoardListener). The CarPlay button opens
//  Cyanide: its work is in the CarPlay process, which SpringBoard can't change.
//

import AppIntents
import SwiftUI
import WidgetKit

@available(iOS 18.0, *)
struct QuickRespringControl: ControlWidget {
    // Reloaded by Cyanide too (CYControlReloader).
    static let kind = "com.zeroxjf.ios-cyanide1.controls.respring.quick"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ListenerProvider()) { isReady in
            ControlWidgetButton(action: QuickRespringIntent()) {
                Label(isReady ? "Respring" : "Run Cyanide first", systemImage: "arrow.clockwise.circle.fill")
            }
            .disabled(!isReady)
        }
        .displayName("CC Respring")
        .description("Restarts SpringBoard without opening Cyanide. Needs the CC Toggles package.")
    }
}

@available(iOS 18.0, *)
struct QuickRebootControl: ControlWidget {
    static let kind = "com.zeroxjf.ios-cyanide1.controls.reboot.quick"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: ListenerProvider()) { isReady in
            ControlWidgetButton(action: QuickRebootIntent()) {
                Label(isReady ? "Reboot" : "Run Cyanide first", systemImage: "power.circle.fill")
            }
            .disabled(!isReady)
        }
        .displayName("CC Reboot")
        .description("Restarts the device without opening Cyanide. Needs the CC Toggles package.")
    }
}

@available(iOS 18.0, *)
struct ListenerProvider: ControlValueProvider {
    var previewValue: Bool { true }

    func currentValue() async throws -> Bool { SpringBoardListener.isReady }
}

// Only in the extension: if the app had them too, iOS would start Cyanide to run them.
@available(iOS 18.0, *)
struct QuickRespringIntent: AppIntent {
    static let title: LocalizedStringResource = "CC Respring"
    static let isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        _ = await SpringBoardListener.restart(.respring)
        return .result()
    }
}

@available(iOS 18.0, *)
struct QuickRebootIntent: AppIntent {
    static let title: LocalizedStringResource = "CC Reboot"
    static let isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        _ = await SpringBoardListener.restart(.reboot)
        return .result()
    }
}

@available(iOS 18.0, *)
struct CarPlayControl: ControlWidget {
    static let kind = "com.zeroxjf.ios-cyanide1.controls.carplay"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: UnlockCarPlayIntent()) {
                Label("CarPlay", systemImage: "car.fill")
            }
        }
        .displayName("CarPlay without Siri")
        .description("Lets CarPlay start while Siri is off, for the current connection.")
    }
}
