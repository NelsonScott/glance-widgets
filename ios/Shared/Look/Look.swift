import AppIntents
import SwiftUI

/// The looks that are built. A look is a set of views, one per widget, over the same models (Shared/Logic).
/// Adding one: a case here and in `LookChoice`, a folder of views beside `Vivid/`, and an arm in each switch of
/// `WidgetViews.swift`. Models, the store, the hub client and the intents do not change.
enum Look: String, CaseIterable, Sendable {
    case vivid

    var name: String {
        switch self {
        case .vivid: return "Vivid"
        }
    }
}

/// The widget's own option: a look, or Auto (whatever the app says Auto means now).
enum LookChoice: String, AppEnum, CaseIterable, Sendable {
    case auto
    case vivid

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Look"
    static let caseDisplayRepresentations: [LookChoice: DisplayRepresentation] = [
        .auto: "Auto",
        .vivid: "Vivid",
    ]

    /// Auto is resolved by the app's setting (later: by weekday and Focus). An unknown saved name falls back to Vivid.
    func resolve(_ config: LeftyConfig) -> Look {
        switch self {
        case .auto: return Look(rawValue: config.autoLook) ?? .vivid
        case .vivid: return .vivid
        }
    }
}

/// The reference sizes the looks were drawn at (a stock iPhone 16). A view lays out from the widget's real size with
/// one scale factor from these.
enum WidgetRef {
    static let small = CGSize(width: 158, height: 158)
    static let medium = CGSize(width: 338, height: 158)
    static let large = CGSize(width: 338, height: 354)
}
