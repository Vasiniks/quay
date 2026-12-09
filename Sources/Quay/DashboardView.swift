import ServiceManagement
import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: PortStore
    @ObservedObject var edge: EdgeModel

    var body: some View {
        VStack(spacing: 0) {
            TopBar(store: store, edge: edge)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            HStack(spacing: 0) {
                PortList(store: store)
                    .frame(maxWidth: .infinity)
                if store.selectedPID != nil {
                    Rectangle().fill(Theme.hairline).frame(width: 0.5)
                    InspectorView(store: store)
                        .frame(width: 300)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.25), value: store.selectedPID != nil)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            StatusBar(store: store)
        }
    }
}

// MARK: - Top bar

private struct TopBar: View {
    @ObservedObject var store: PortStore
    @ObservedObject var edge: EdgeModel
    @FocusState private var searchFocused: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 20) {
            HStack(spacing: 7) {
                QuayMark(size: 17)
                Text("Quay").font(Theme.sans(13.5, .semibold)).foregroundStyle(Theme.text)
            }

            HStack(spacing: 2) {
                ForEach(SocketFilter.allCases) { f in tab(f) }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(searchFocused ? Theme.yellowText : Theme.text3)
                TextField("", text: $store.query, prompt: Text("Port, name, folder…").foregroundColor(Theme.text3))
                    .textFieldStyle(.plain)
                    .font(Theme.sans(12))
                    .foregroundStyle(Theme.text)
                    .focused($searchFocused)
                if !store.query.isEmpty {
                    Button { store.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 10.5)).foregroundStyle(Theme.text3)
                    }.buttonStyle(.plain)
                } else {
                    Text("⌘F").font(Theme.mono(9.5)).foregroundStyle(Theme.text3)
                }
            }
            .padding(.horizontal, 9)
            .frame(width: 210, height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(searchFocused ? Theme.yellow.opacity(0.7) : .clear, lineWidth: 1))
            .onChange(of: edge.focusSearchToken) { _, _ in searchFocused = true }

            HStack(spacing: 2) {
                IconButton(symbol: store.pinned ? "pin.fill" : "pin",
                           color: store.pinned ? Theme.yellowText : Theme.text3,
                           help: "Pin open (⌘P)") { store.pinned.toggle() }
                settings
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 46)
    }

    private func tab(_ f: SocketFilter) -> some View {
        let on = store.filter == f
        return Button {
            withAnimation(.smooth(duration: 0.22)) {
                store.filter = f
                store.selectedID = nil
            }
        } label: {
            HStack(spacing: 5) {
                Text(f.rawValue)
                    .font(Theme.sans(12, on ? .semibold : .regular))
                    .foregroundStyle(on ? Theme.text : Theme.text2)
                Text(verbatim: "\(store.count(f))")
                    .font(Theme.mono(10.5, .medium))
                    .foregroundStyle(on ? Theme.yellowText : Theme.text3)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.field)
                        .matchedGeometryEffect(id: "tab", in: ns)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(f == .sites ? "Local dev servers: vite, next, astro, python http…" : "")
    }

    private var settings: some View {
        Menu {
            Toggle("Refresh only while open", isOn: $store.refreshOnlyWhenOpen)
            Picker("Refresh every", selection: $store.refreshInterval) {
                Text("1 second").tag(1.0)
                Text("1.5 seconds").tag(1.5)
                Text("3 seconds").tag(3.0)
                Text("5 seconds").tag(5.0)
            }
            Divider()
            Toggle("Notify when a site starts or stops", isOn: $store.toastsEnabled)
                .disabled(store.refreshOnlyWhenOpen)
            Toggle("Hide system processes", isOn: $store.hideSystem)
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    _ = try? (on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister())
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }))
            Divider()
            Button("Quit Quay") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.text3)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 24)
        .help("Settings")
    }
}

// MARK: - Status bar

private struct StatusBar: View {
    @ObservedObject var store: PortStore

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(store.paused ? Theme.text3 : Theme.yellow)
                .frame(width: 5, height: 5)
            Text(statusText)
                .font(Theme.sans(10.5))
                .foregroundStyle(Theme.text3)
            Spacer()
            Text("↑↓ select   ⏎ open   ⌘⌫ stop   esc close   ⌥⌘P toggle")
                .font(Theme.sans(10.5))
                .foregroundStyle(Theme.text3)
        }
        .padding(.horizontal, 16)
        .frame(height: 24)
    }

    private var statusText: String {
        let every = store.refreshInterval == 1 ? "1s" : String(format: "%gs", store.refreshInterval)
        let n = store.snapshot.sockets.count
        let mode = store.refreshOnlyWhenOpen ? "live while open" : "live"
        return "\(n) sockets · \(mode), every \(every)"
    }
}
