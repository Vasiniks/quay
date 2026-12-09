import ServiceManagement
import SwiftUI

/// The Settings page, shown in place of the list (gear button or ⌘,).
struct SettingsView: View {
    @ObservedObject var store: PortStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    /// Layout edits are staged here and only reach the panel on Apply, so the
    /// panel doesn't resize under the cursor while you drag a slider.
    @State private var draft: LayoutDraft

    init(store: PortStore) {
        self.store = store
        _draft = State(initialValue: LayoutDraft(store))
    }

    private var dirty: Bool { draft != LayoutDraft(store) }

    private func apply() {
        withAnimation(.smooth(duration: 0.25)) { draft.write(to: store) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Layout") {
                    row("Panel position", "Where the open panel sits on the right edge.") {
                        Picker("", selection: $draft.position) {
                            ForEach(PanelPosition.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 300)
                    }
                    row("Width", nil) {
                        slider($draft.width, 520...1400, step: 20) { "\(Int($0)) pt" }
                    }
                    row("Length", "The tallest the panel gets.") {
                        slider($draft.length, 320...1100, step: 20) { "\(Int($0)) pt" }
                    }
                    row("Fit to rows", "Shrink to the list when there are only a few rows.") {
                        Toggle("", isOn: $draft.fit).labelsHidden().toggleStyle(.switch)
                    }
                    row("Tab position", "Where the tab sits on the edge. You can also drag it.") {
                        // Stored 0 = bottom; shown top → bottom, like the screen.
                        slider(Binding(get: { 1 - draft.tab }, set: { draft.tab = 1 - $0 }),
                               0...1, step: 0.01) { v in
                            v < 0.03 ? "Top" : v > 0.97 ? "Bottom" : abs(v - 0.5) < 0.02 ? "Middle" : "\(Int(v * 100))%"
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer().frame(width: 170)
                        PillButton(title: "Apply", symbol: "checkmark", primary: dirty) { apply() }
                            .disabled(!dirty)
                            .opacity(dirty ? 1 : 0.45)
                        PillButton(title: "Revert") { draft = LayoutDraft(store) }
                            .disabled(!dirty)
                            .opacity(dirty ? 1 : 0.45)
                        PillButton(title: "Defaults", symbol: "arrow.counterclockwise") { draft = .defaults }
                        if dirty {
                            Text("Not applied yet")
                                .font(Theme.sans(10.5))
                                .foregroundStyle(Theme.yellowText)
                                .padding(.leading, 4)
                        }
                    }
                }

                section("Refresh") {
                    row("Only while open", "Scan nothing while the panel is tucked away.") {
                        Toggle("", isOn: $store.refreshOnlyWhenOpen).labelsHidden().toggleStyle(.switch)
                    }
                    row("Every", nil) {
                        Picker("", selection: $store.refreshInterval) {
                            Text("1s").tag(1.0)
                            Text("1.5s").tag(1.5)
                            Text("3s").tag(3.0)
                            Text("5s").tag(5.0)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 220)
                    }
                    row("Site alerts", store.refreshOnlyWhenOpen
                        ? "Needs background refresh: turn off “Only while open”."
                        : "A toast when a dev server starts or stops.") {
                        Toggle("", isOn: $store.toastsEnabled).labelsHidden().toggleStyle(.switch)
                            .disabled(store.refreshOnlyWhenOpen)
                    }
                }

                section("General") {
                    row("Hide system processes", nil) {
                        Toggle("", isOn: $store.hideSystem).labelsHidden().toggleStyle(.switch)
                    }
                    row("Launch at login", nil) {
                        Toggle("", isOn: Binding(
                            get: { launchAtLogin },
                            set: { on in
                                _ = try? (on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister())
                                launchAtLogin = SMAppService.mainApp.status == .enabled
                            }))
                        .labelsHidden().toggleStyle(.switch)
                    }
                    row("Quit", "⌘Q") {
                        PillButton(title: "Quit Quay", symbol: "power", destructive: true) { NSApp.terminate(nil) }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        .tint(Theme.yellow)
        // Dragging the tab changes the stored position; follow it unless
        // there are unapplied edits.
        .onChange(of: store.tabPosition) { old, new in
            if abs(draft.tab - old) < 0.0001 { draft.tab = new }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(Theme.sans(10, .semibold))
                .tracking(0.6)
                .foregroundStyle(Theme.text3)
            content()
        }
    }

    private func row<C: View>(_ label: String, _ hint: String?, @ViewBuilder _ control: () -> C) -> some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(Theme.sans(12.5, .medium)).foregroundStyle(Theme.text)
                if let hint {
                    Text(hint).font(Theme.sans(10.5)).foregroundStyle(Theme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 170, alignment: .leading)
            .padding(.trailing, 16)
            control()
            Spacer(minLength: 0)
        }
    }

    private func slider(_ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double,
                        label: @escaping (Double) -> String) -> some View {
        HStack(spacing: 12) {
            // No `step:` here: on macOS that draws a tick mark per step.
            Slider(value: Binding(get: { value.wrappedValue },
                                  set: { value.wrappedValue = ($0 / step).rounded() * step }),
                   in: range)
                .controlSize(.small)
                .frame(width: 240)
            Text(verbatim: label(value.wrappedValue))
                .font(Theme.mono(11, .medium))
                .foregroundStyle(Theme.text2)
                .frame(width: 64, alignment: .leading)
        }
    }
}

/// Staged layout values for the Settings page.
struct LayoutDraft: Equatable {
    var position: PanelPosition
    var width: Double
    var length: Double
    var fit: Bool
    var tab: Double

    static let defaults = LayoutDraft(position: .center, width: 860, length: 640, fit: true, tab: 0.5)

    init(position: PanelPosition, width: Double, length: Double, fit: Bool, tab: Double) {
        self.position = position; self.width = width; self.length = length; self.fit = fit; self.tab = tab
    }

    @MainActor init(_ s: PortStore) {
        self.init(position: s.panelPosition, width: s.panelWidth, length: s.panelLength,
                  fit: s.fitToContent, tab: s.tabPosition)
    }

    @MainActor func write(to s: PortStore) {
        s.panelPosition = position
        s.panelWidth = width
        s.panelLength = length
        s.fitToContent = fit
        s.tabPosition = tab
        s.layoutApplied()
    }
}
