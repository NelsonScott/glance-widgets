import AppIntents
import WidgetKit

// The widgets' buttons. Each runs in the widget extension, calls the hub, and folds the answer (which carries the
// fresh section) into the App Group store; WidgetKit then reloads the widget, which redraws from that answer with no
// second request. A press that fails is noted in the store and said on the widget for a minute.
//
// All of them need the phone unlocked (`requiresAuthentication`): the Today View opens from the Lock Screen, and
// the lights and the TV should not be anyone's who picks the phone up. With Face ID that costs nothing: the
// phone is unlocked by the time your thumb lands.

protocol HubButtonIntent: AppIntent {}

extension HubButtonIntent {
    static var openAppWhenRun: Bool { false }
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresAuthentication }
}

struct RunSceneIntent: HubButtonIntent {
    static let title: LocalizedStringResource = "Run a scene"

    @Parameter(title: "Scene") var scene: String

    init() {}
    init(scene: String) { self.scene = scene }

    func perform() async throws -> some IntentResult {
        let id = scene.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? scene
        await HubSync.shared.act("v1/scenes/\(id)/run", section: "scenes")
        return .result()
    }
}

struct AllLightsIntent: HubButtonIntent {
    static let title: LocalizedStringResource = "All lights"

    @Parameter(title: "On") var on: Bool

    init() {}
    init(on: Bool) { self.on = on }

    func perform() async throws -> some IntentResult {
        await HubSync.shared.act(on ? "v1/lights/on" : "v1/lights/off", section: "scenes")
        return .result()
    }
}

struct TVButtonIntent: HubButtonIntent {
    static let title: LocalizedStringResource = "TV button"

    /// `vol_up`, `vol_down`, `mute`, `play_pause`, `power_on`, `power_off` (docs/API.md).
    @Parameter(title: "Button") var button: String

    init() {}
    init(_ button: String) { self.button = button }

    func perform() async throws -> some IntentResult {
        await HubSync.shared.act("v1/tv/\(button)", section: "tv")
        return .result()
    }
}
