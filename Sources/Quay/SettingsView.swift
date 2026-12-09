import ServiceManagement
import SwiftUI

/// The Settings page, shown in place of the list (gear button or ⌘,).
struct SettingsView: View {
    @ObservedObject var store: PortStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section("Layout") {
                    row("Panel position", "Where the open panel sits on the right edge.") {
                        Picker("", selection: $store.panelPosition) {
                            ForEach(PanelPosition.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 300)
                    }
                    row("Width", nil) {
                        slider($store.panelWidth, 520...1400, step: 20) { "\(Int($0)) pt" }
                    }
                    row("Length", "The tallest the panel gets.") {
                        slider($store.panelLength, 320...1100, step: 20) { "\(Int($0)) pt" }
                    }
                    row("Fit to rows", "Shrink to the list when there are only a few rows.") {
                        Toggle("", isOn: $store.fitToContent).labelsHidden().toggleStyle(.switch)
                    }
                    row("Tab position", "Where the tab sits on the edge. You can also drag it.") {
                        // Stored 0 = bottom; shown top → bottom, like the screen.
                        slider(Binding(get: { 1 - store.tabPosition }, set: { store.tabPosition = 1 - $0 }),
                               0...1, step: 0.01) { v in
                            v < 0.03 ? "Top" : v > 0.97 ? "Bottom" : abs(v - 0.5) < 0.02 ? "Middle" : "\(Int(v * 100))%"
                        }
                    }
                    HStack {
                        Spacer().frame(width: 170)
                        PillButton(title: "Reset layout", symbol: "arrow.counterclockwise") {
                            withAnimation(.smooth(duration: 0.25)) { store.resetLayout() }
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
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
                .frame(width: 240)
            Text(verbatim: label(value.wrappedValue))
                .font(Theme.mono(11, .medium))
                .foregroundStyle(Theme.text2)
                .frame(width: 64, alignment: .leading)
        }
    }
}
