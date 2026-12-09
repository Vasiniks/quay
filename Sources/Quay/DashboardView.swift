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
                        .frame(width: 290)
                }
            }
        }
    }
}

private struct TopBar: View {
    @ObservedObject var store: PortStore
    @ObservedObject var edge: EdgeModel
    @FocusState private var searchFocused: Bool
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 16) {
                ForEach(SocketFilter.allCases) { f in
                    Button {
                        store.filter = f
                        store.selectedID = nil
                    } label: {
                        HStack(spacing: 5) {
                            Text(f.rawValue)
                                .font(Theme.sans(12.5, store.filter == f ? .semibold : .regular))
                                .foregroundStyle(store.filter == f ? Theme.text : Theme.text3)
                            Text(verbatim: "\(store.count(f))")
                                .font(Theme.mono(11))
                                .foregroundStyle(Theme.text3)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 8)

            TextField("", text: $store.query, prompt: Text("Search").foregroundColor(Theme.text3))
                .textFieldStyle(.plain)
                .font(Theme.sans(12.5))
                .foregroundStyle(Theme.text)
                .focused($searchFocused)
                .frame(width: 180)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                .onChange(of: edge.focusSearchToken) { _, _ in searchFocused = true }

            Menu {
                Toggle("Pin open", isOn: $store.pinned)
                Toggle("Notify when a site starts or stops", isOn: $store.toastsEnabled)
                Toggle("Hide system processes", isOn: $store.hideSystem)
                Picker("Refresh", selection: $store.refreshInterval) {
                    Text("1s").tag(1.0)
                    Text("1.5s").tag(1.5)
                    Text("3s").tag(3.0)
                }
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        _ = try? (on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister())
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                Divider()
                Button("Quit Quay") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: store.pinned ? "pin.fill" : "ellipsis")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text2)
                    .frame(width: 20, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 22)
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 46)
    }
}
