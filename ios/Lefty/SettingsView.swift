import SwiftUI

/// The whole app: where the hub is, what it last said per section, which look Auto means.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var server = ""
    @State private var token = ""
    @FocusState private var typing: Bool

    private static let names: [(key: String, name: String)] = [
        ("today", "Calendar"), ("weather", "Weather"), ("needs_you", "Needs you"),
        ("scenes", "Lights"), ("tv", "TV"), ("reading", "Reading"),
        ("out", "Picks"), ("expiring", "Use it or lose it"), ("daisy", "Photos"),
    ]

    var body: some View {
        Form {
            Section {
                TextField("pc-name.tailnet.ts.net:8493", text: $server)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($typing)
                    .accessibilityIdentifier("server")
                SecureField(model.hasToken ? "Token saved. Type to replace it" : "Token", text: $token)
                    .focused($typing)
                    .accessibilityIdentifier("token")
                Button(model.checking ? "Checking" : "Save and check") {
                    typing = false
                    let t = token
                    token = ""
                    Task { await model.save(server: server, token: t) }
                }
                .disabled(model.checking || server.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("save")
            } header: {
                Text("Hub")
            } footer: {
                Text(hubLine).accessibilityIdentifier("hub-line")
            }

            if model.configured {
                Section("Right now") {
                    ForEach(Self.names, id: \.key) { row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.name)
                            Spacer()
                            Text(statusLine(row.key))
                                .foregroundStyle(statusOK(row.key) ? Color.secondary : Color.orange)
                                .multilineTextAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("status-" + row.key)
                    }
                }
            }

            Section {
                Toggle("Demo data", isOn: Binding(
                    get: { model.config.isDemo },
                    set: { on in Task { await model.setDemo(on) } }))
                    .accessibilityIdentifier("demo")
            } header: {
                Text("Demo")
            } footer: {
                Text("Invented data, no hub needed. The widgets show a Thursday afternoon in a made-up town, and their buttons change only the demo.")
            }

            Section {
                Picker("Auto means", selection: Binding(
                    get: { Look(rawValue: model.config.autoLook) ?? .vivid },
                    set: { model.setAutoLook($0) })) {
                    ForEach(Look.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            } header: {
                Text("Look")
            } footer: {
                Text("Each widget has its own Look option: hold the widget, Edit Widget. Auto follows this.")
            }

            Section {
                NavigationLink(value: AppModel.Screen.gallery) { Text("Widget gallery") }
                    .accessibilityIdentifier("gallery")
                if model.configured && !model.config.isDemo {
                    Button("Forget this hub", role: .destructive) { model.forget(); server = ""; token = "" }
                }
            } footer: {
                Text("The gallery draws every widget in every state the hub can be in, at this phone's widget sizes.")
            }
        }
        .navigationTitle("Glance")
        .onAppear { server = model.config.server }
        .refreshable { await model.refresh() }
    }

    private var hubLine: String {
        if model.config.isDemo { return "Demo data is on. Turn it off below to use your hub." }
        if let problem = model.config.addressProblem { return problem }
        if !model.configured {
            return "The Tailscale name of your PC with the hub's port, and its token. The widgets say \"Not connected yet\" until both are set."
        }
        let s = model.snapshot
        let now = Date()
        if let e = s.attemptError {
            if let f = s.fetchedAt { return "Now: \(e). Last answer \(ago(now.timeIntervalSince(f)))." }
            return "Now: \(e). No answer yet. Is Tailscale on?"
        }
        if let f = s.fetchedAt { return "Answered \(ago(now.timeIntervalSince(f)))." }
        return "Not asked yet."
    }

    private func head(_ key: String) -> SectionHead? { model.snapshot.state.head(key) }

    private func statusOK(_ key: String) -> Bool {
        model.snapshot.down[key] == nil && head(key) != nil
    }

    private func statusLine(_ key: String) -> String {
        let now = model.clock.appTime(Date())
        let age = head(key)?.asOf.map { ago(now.timeIntervalSince($0)) }
        if let reason = model.snapshot.down[key] {
            let why = reason.replacingOccurrences(of: "_", with: " ")
            return age.map { "down: \(why)\nlast good \($0)" } ?? "down: \(why)"
        }
        if let age { return "ok, \(age)" }
        return head(key) != nil ? "ok" : "no answer yet"
    }

    private func ago(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 90 { return "just now" }
        if s < 90 * 60 { return "\(s / 60) min ago" }
        if s < 36 * 3600 { return "\(s / 3600) h ago" }
        return "\(s / 86400) days ago"
    }
}
