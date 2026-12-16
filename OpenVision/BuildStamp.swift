// OpenVision - BuildStamp.swift
// Overwritten by the Codemagic/Xcode prebuild script with the git short SHA.

import Foundation

enum BuildStamp {
    static let commit = "unknown"

    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    static var label: String {
        "\(marketing) (\(build)) · \(commit)"
    }
}
