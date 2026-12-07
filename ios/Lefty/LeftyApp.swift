import SwiftUI
import WidgetKit

@main
struct LeftyApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Color(hex: 0x1670EE))
                // A widget tap comes in as lefty://open?to=<url> and goes on to Maps, the Kindle app, a steward page;
                // lefty://daisy/<id> opens the photo viewer at that photo.
                .onOpenURL { url in
                    if let id = LeftyLinkTarget.daisyID(of: url) {
                        model.viewing = DaisyViewerRequest(id: id)
                    } else if let target = LeftyLinkTarget.target(of: url) {
                        UIApplication.shared.open(target)
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack(path: $model.path) {
            SettingsView()
                .navigationDestination(for: AppModel.Screen.self) { screen in
                    switch screen {
                    case .gallery: WidgetGallery()
                    }
                }
        }
        .fullScreenCover(item: $model.viewing) { req in
            DaisyViewer(request: req, snapshot: model.snapshot)
        }
        .task { await model.start() }
        .onChange(of: phase) { _, new in
            if new == .active { Task { await model.refresh() } }
        }
    }
}

/// The app's state: the two settings, and what the hub last said.
@MainActor
final class AppModel: ObservableObject {
    enum Screen: Hashable { case gallery }

    @Published var path: [Screen] = []
    /// The Daisy photo being looked at, opened by a tap on the widget.
    @Published var viewing: DaisyViewerRequest?
    @Published var config: LeftyConfig
    @Published var hasToken: Bool
    @Published var snapshot: Snapshot
    @Published var checking = false
    /// Where the token went at the last save ("keychain"; "file" only on the simulator).
    @Published var tokenPlace: String?
    /// Set when a gallery export finished (QA).
    @Published var exported: String?

    private let configs = ConfigStore()
    private let store = StateStore(root: AppGroup.container)
    private var started = false

    init() {
        let env = ProcessInfo.processInfo.environment
        var c = configs.load()
        // Setup from the launch environment (the install script passes the two values; nothing is typed on the
        // phone). LEFTY_SETUP_SERVER, LEFTY_SETUP_TOKEN.
        var changed = false
        if let s = env["LEFTY_SETUP_SERVER"], !s.isEmpty, s != c.server { c.server = s; changed = true }
        if let t = env["LEFTY_SETUP_TOKEN"], !t.isEmpty { tokenPlace = configs.setToken(t); changed = true }
        // LEFTY_DEMO=1: start in demo mode (invented data, no hub), as the Demo switch in the app does.
        if env["LEFTY_DEMO"] == "1", Demo.install() { c.demo = true; store.clear(); changed = true }
        #if targetEnvironment(simulator)
        // QA on the simulator: LEFTY_SCENARIO picks the fake hub's fixture ("-" clears it), LEFTY_QA_CLOCK=1 draws
        // by the fixture's own clock.
        if let s = env["LEFTY_SCENARIO"] { c.scenario = (s.isEmpty || s == "-") ? nil : s; changed = true }
        if let q = env["LEFTY_QA_CLOCK"] { c.qaClock = q == "1" ? true : nil; changed = true }
        if env["LEFTY_RESET"] == "1" { store.clear(); changed = true }
        #endif
        if changed { configs.save(c) }
        config = c
        hasToken = configs.token != nil
        snapshot = store.load()
        if env["LEFTY_SCREEN"] == "gallery" { path = [.gallery] }
    }

    var configured: Bool { config.isDemo || (config.baseURL != nil && hasToken) }

    /// Demo mode on or off. On: invented data from the app's bundle, no hub, buttons change only the demo.
    func setDemo(_ on: Bool) async {
        if on {
            guard Demo.install() else { return }
            config.demo = true
        } else {
            config.demo = nil
            Demo.remove()
        }
        configs.save(config)
        store.clear()
        snapshot = Snapshot()
        await refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }

    var clock: LeftyClock { LeftyClock(config: config, snapshot: snapshot) }

    func start() async {
        guard !started else { return }
        started = true
        await refresh()
        if let mode = ProcessInfo.processInfo.environment["LEFTY_GALLERY"], !mode.isEmpty {
            exported = await GalleryExport.run()
        }
    }

    /// Ask the hub now and redraw the widgets from the answer.
    func refresh() async {
        guard configured else { return }
        checking = true
        snapshot = await HubSync.shared.refresh(force: true)
        checking = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    func save(server: String, token: String) async {
        config.server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        configs.save(config)
        if !token.isEmpty { tokenPlace = configs.setToken(token) }
        hasToken = configs.token != nil
        await refresh()
        if !configured { WidgetCenter.shared.reloadAllTimelines() }
    }

    func forget() {
        configs.setToken(nil)
        config.server = ""
        config.demo = nil
        Demo.remove()
        configs.save(config)
        store.clear()
        hasToken = false
        snapshot = Snapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setAutoLook(_ look: Look) {
        config.autoLook = look.rawValue
        configs.save(config)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
