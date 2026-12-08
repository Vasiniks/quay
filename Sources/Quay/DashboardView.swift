import ServiceManagement
import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: PortStore
    @ObservedObject var edge: EdgeModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar(store: store, edge: edge)
            StatStrip(store: store)
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            HStack(spacing: 0) {
                PortList(store: store)
                    .frame(maxWidth: .infinity)
                Rectangle().fill(Theme.hairline).frame(width: 0.5)
                InspectorView(store: store)
                    .frame(width: 318)
            }
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            FooterBar(store: store)
        }
        .background(Color.clear)
    }
}

// MARK: - Header

private struct HeaderBar: View {
    @ObservedObject var store: PortStore
    @ObservedObject var edge: EdgeModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                QuayMark(size: 17)
                Text("Quay")
                    .font(Theme.sans(15, .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Theme.text)
            }
            LiveBadge(store: store)
            Spacer(minLength: 8)
            searchField
            HStack(spacing: 2) {
                IconButton(symbol: store.paused ? "play.fill" : "pause.fill", active: store.paused,
                           help: store.paused ? "Resume live updates" : "Freeze the table") {
                    store.paused.toggle()
                    if !store.paused { store.refresh() }
                }
                IconButton(symbol: store.pinned ? "pin.fill" : "pin", active: store.pinned,
                           help: "Pin open (⌘P) — don't collapse when the pointer leaves") {
                    store.pinned.toggle()
                }
                SettingsMenu(store: store)
                IconButton(symbol: "chevron.right.2", help: "Tuck away (esc)") { edge.collapse() }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: 52)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(searchFocused ? Theme.sodium : Theme.text3)
            TextField("", text: $store.query, prompt: Text("Port, process, address…").foregroundColor(Theme.text3))
                .textFieldStyle(.plain)
                .font(Theme.sans(12.5))
                .foregroundStyle(Theme.text)
                .focused($searchFocused)
                .onSubmit { store.moveSelection(0) }
            if store.query.isEmpty {
                Text("⌘F").font(Theme.mono(10)).foregroundStyle(Theme.text4)
            } else {
                Button { store.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.text3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 270, height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(searchFocused ? 0.07 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(searchFocused ? Theme.sodium.opacity(0.45) : Theme.hairline, lineWidth: 0.75)
        )
        .animation(Motion.fade, value: searchFocused)
        .onChange(of: edge.focusSearchToken) { _, _ in searchFocused = true }
    }
}

private struct LiveBadge: View {
    @ObservedObject var store: PortStore
    var body: some View {
        HStack(spacing: 5) {
            PulseDot(color: store.paused ? Theme.text3 : Theme.mint, size: 4.5, animate: !store.paused)
                .id(store.paused)
            Text(store.paused ? "PAUSED" : "LIVE")
                .font(Theme.mono(9, .semibold))
                .tracking(1)
                .foregroundStyle(store.paused ? Theme.text3 : Theme.mint.opacity(0.9))
        }
        .padding(.trailing, 7)
        .padding(.leading, 2)
        .frame(height: 20)
        .background(Capsule().fill(Color.white.opacity(0.04)))
    }
}

private struct SettingsMenu: View {
    @ObservedObject var store: PortStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Menu {
            Picker("Refresh every", selection: $store.refreshInterval) {
                Text("1 second").tag(1.0)
                Text("1.5 seconds").tag(1.5)
                Text("3 seconds").tag(3.0)
                Text("5 seconds").tag(5.0)
            }
            Toggle("Toast when ports open/close", isOn: $store.toastsEnabled)
            Toggle("Hide system processes", isOn: $store.hideSystem)
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {}
                    launchAtLogin = SMAppService.mainApp.status == .enabled
                }))
            Divider()
            Text("Toggle anywhere: ⌥⌘P")
            Divider()
            Button("Quit Quay") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.text2)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .help("Settings")
    }
}

// MARK: - Stat strip (stats are the filters)

private struct StatStrip: View {
    @ObservedObject var store: PortStore

    var body: some View {
        let s = store.stats
        HStack(spacing: 6) {
            StatTile(label: "Listening", value: s.listening, color: Theme.sodium,
                     selected: store.filter == .listening, shortcut: "1") { store.filter = .listening }
            StatTile(label: "Connections", value: s.connections, color: Theme.cyan,
                     selected: store.filter == .established, shortcut: "2") { store.filter = .established }
            StatTile(label: "UDP", value: s.udp, color: Theme.violet,
                     selected: store.filter == .udp, shortcut: "3") { store.filter = .udp }
            StatTile(label: "All", value: s.total, color: Theme.text, valueSuffix: " · \(s.processes) procs",
                     selected: store.filter == .all, shortcut: "4") { store.filter = .all }
            ExposedTile(count: s.exposed) {
                store.filter = .listening
                store.query = ""
                store.sortKey = .port
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                ModeSwitch(store: store)
                SystemChip(store: store)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 2)
    }
}

private struct StatTile: View {
    let label: String
    let value: Int
    let color: Color
    var valueSuffix: String = ""
    let selected: Bool
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 5, height: 5)
                        .opacity(selected ? 1 : 0.55)
                    Text(label.uppercased())
                        .font(Theme.sans(9, .semibold))
                        .tracking(0.8)
                        .foregroundStyle(selected ? Theme.text2 : Theme.text3)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .trailing) {
                    Text(verbatim: "⌘\(shortcut)").font(Theme.mono(8.5)).foregroundStyle(Theme.text3)
                        .opacity(hovering ? 1 : 0)
                }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "\(value)")
                        .font(Theme.mono(21, .semibold))
                        .foregroundStyle(selected ? color : Theme.text)
                        .contentTransition(.numericText(value: Double(value)))
                    if !valueSuffix.isEmpty {
                        Text(valueSuffix).font(Theme.sans(10.5)).foregroundStyle(Theme.text3)
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(width: 128, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? color.opacity(0.075) : (hovering ? Color.white.opacity(0.04) : Color.white.opacity(0.02)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? color.opacity(0.35) : Theme.hairline, lineWidth: selected ? 0.9 : 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.fade) { hovering = h } }
        .animation(Motion.snappy, value: selected)
        .animation(Motion.row, value: value)
    }
}

private struct ExposedTile: View {
    let count: Int
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: count > 0 ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(count > 0 ? Theme.sodium : Theme.mint.opacity(0.8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(count > 0 ? "\(count) exposed" : "Local only")
                        .font(Theme.sans(11.5, .semibold))
                        .foregroundStyle(count > 0 ? Theme.text : Theme.text2)
                    Text(count > 0 ? "reachable on LAN" : "no LAN listeners")
                        .font(Theme.sans(9.5))
                        .foregroundStyle(Theme.text3)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 50)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(count > 0 ? Theme.sodium.opacity(0.06) : Color.white.opacity(0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help("Listeners bound to all interfaces or a LAN address can be reached by other machines on your network. Search \"all interfaces\" to list them.")
    }
}

private struct ModeSwitch: View {
    @ObservedObject var store: PortStore
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ViewMode.allCases) { m in
                Button {
                    withAnimation(Motion.snappy) { store.mode = m }
                } label: {
                    Text(m.rawValue)
                        .font(Theme.sans(11, .medium))
                        .foregroundStyle(store.mode == m ? Theme.text : Theme.text3)
                        .frame(width: 72, height: 22)
                        .background {
                            if store.mode == m {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.09))
                                    .matchedGeometryEffect(id: "mode", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }
}

private struct SystemChip: View {
    @ObservedObject var store: PortStore
    var body: some View {
        Button { withAnimation(Motion.snappy) { store.hideSystem.toggle() } } label: {
            HStack(spacing: 5) {
                Image(systemName: store.hideSystem ? "eye.slash" : "eye")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(store.hideSystem ? "System hidden" : "System shown")
                    .font(Theme.sans(10.5, .medium))
            }
            .foregroundStyle(store.hideSystem ? Theme.text2 : Theme.text3)
            .frame(width: 148, height: 20)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.03)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Hide root and macOS system daemons")
    }
}

// MARK: - Footer

private struct FooterBar: View {
    @ObservedObject var store: PortStore

    var body: some View {
        HStack(spacing: 14) {
            Text("\(store.snapshot.sockets.count) sockets · scanned in \(Int(store.snapshot.scanMillis.rounded())) ms")
                .font(Theme.mono(9.5))
                .foregroundStyle(Theme.text3)
            Spacer()
            hint("↑↓", "select")
            hint("⏎", "open")
            hint("⌘⌫", "terminate")
            hint("⌘C", "copy")
            hint("esc", "close")
            hint("⌥⌘P", "toggle")
        }
        .padding(.horizontal, 18)
        .frame(height: 26)
    }

    private func hint(_ k: String, _ v: String) -> some View {
        HStack(spacing: 4) {
            Text(k).font(Theme.mono(9.5, .medium)).foregroundStyle(Theme.text2)
            Text(v).font(Theme.sans(9.5)).foregroundStyle(Theme.text3)
        }
    }
}
