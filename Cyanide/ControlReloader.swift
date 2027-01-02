//
//  ControlReloader.swift
//  Cyanide
//
//  Lets the Objective-C side ask Control Center to refresh Cyanide's
//  controls after their state changed (ControlCenter is Swift-only).
//

import Foundation
import WidgetKit

@objc(CYControlReloader)
final class CYControlReloader: NSObject {
    // Must match the kinds in LocationServicesControl.swift and PowerControls.swift of the CyanideControls extension.
    private static let quickLocationKind = "com.zeroxjf.ios-cyanide1.controls.location.quick"
    private static let quickRespringKind = "com.zeroxjf.ios-cyanide1.controls.respring.quick"
    private static let quickRebootKind = "com.zeroxjf.ios-cyanide1.controls.reboot.quick"

    @objc static func reloadLocationControl() {
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadControls(ofKind: quickLocationKind)
            ControlCenter.shared.reloadControls(ofKind: quickRespringKind)
            ControlCenter.shared.reloadControls(ofKind: quickRebootKind)
        }
    }
}
