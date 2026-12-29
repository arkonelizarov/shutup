import ShutupCore
import SwiftUI

enum FooterItem { case add, claude, launch, update, quit }

struct PanelView: View {
    @ObservedObject var model: AppModel
    /// The footer icon under the pointer.
    @State var hovered: FooterItem?
    /// The robot was just clicked: its tip waits until the pointer leaves and comes back, so it does not cover the strip.
    @State var tipWaits = false
    /// The exception under the pointer.
    @State var hoveredApp: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let choices = model.choices { AppPicker(model: model, apps: choices) } else { main }
        }
        .padding(14)
        .frame(width: 290)
        // Opaque, so the desktop does not show through (also in screenshots).
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }

    @ViewBuilder private var main: some View {
        header
        if model.exceptions.isEmpty {
            Text("All apps start hidden. Add exceptions with +.").font(.callout).foregroundStyle(.secondary).frame(height: 18)
        } else if model.exceptions.count > 8 {
            ScrollViewReader { scroll in
                ScrollView { rows.padding(.horizontal, 8) }
                    .frame(height: 300)
                    .padding(.horizontal, -8)
                    .onChange(of: model.selected) { if let id = model.selected { scroll.scrollTo(id) } }
            }
        } else {
            rows
        }
        // Right above the icons, after the robot was turned on. The window grows by its height; nothing is covered.
        if model.showsConnect { connect }
        footer
    }

    /// The one switch: after a restart all apps start hidden, except the ones below.
    /// A message takes the place of the title, so the window does not jump.
    private var header: some View {
        HStack {
            if let message = model.message {
                Text(message).font(.caption).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(model.isOn ? "Quiet after restart" : "Noisy after restart").font(.headline).accessibilityHidden(true)
            }
            Spacer(minLength: 8)
            Toggle("Quiet after restart", isOn: Binding(get: { model.isOn }, set: { model.setOn($0) }))
                .toggleStyle(.switch).controlSize(.small).tint(.green).labelsHidden()
        }
        .frame(height: 19)
    }

    /// After Claude access is turned on: what to do next, with the way to the help. The same strip in every Superdone app.
    private var connect: some View {
        HStack(spacing: 8) {
            Text(ConnectHint.title).font(.callout)
            Spacer(minLength: 0)
            Button(ConnectHint.button) { model.showConnectHelp() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityHint("Opens the instructions on superdone.co")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
    }

    /// While the switch is off, the rows are paler but still work, so their text stays easy to read.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Open as usual").font(.caption).foregroundStyle(.primary.opacity(0.68)).accessibilityAddTraits(.isHeader)
            ForEach(model.exceptions) { app in
                HStack(spacing: 8) {
                    Image(nsImage: AppList.icon(app.id)).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                        .opacity(model.isOn ? 1 : 0.45)
                    Text(app.name).lineLimit(1).foregroundStyle(.primary.opacity(model.isOn ? 1 : 0.68))
                    Spacer(minLength: 0)
                    // Always has its place, so nothing moves when it appears.
                    SymbolButton(name: "xmark") { model.remove(app) }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .opacity(hoveredApp == app.id || model.selected == app.id ? 1 : 0)
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 8)
                .background(.primary.opacity(model.selected == app.id ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
                .onHover { hoveredApp = $0 ? app.id : (hoveredApp == app.id ? nil : hoveredApp) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(app.name)
                .accessibilityAddTraits(model.selected == app.id ? .isSelected : [])
                .contextMenu { Button("Delete", role: .destructive) { model.remove(app) } }
                .accessibilityAction(named: "Delete") { model.remove(app) }
                // Into the margin of the window, so that the cross has enough room to click.
                .padding(.horizontal, -8)
            }
        }
    }

    /// Written as Apple does: "1.0.2 (12)", the build number in brackets.
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "", number = info["CFBundleVersion"] as? String ?? ""
        return Build(version: short, number: number)?.description ?? short
    }

    private var footer: some View {
        HStack(spacing: 14) {
            SymbolButton(name: "plus") { model.openList() }
                .foregroundStyle(.primary)
                .onHover { hover(.add, $0) }
                .accessibilityLabel("Add an exception")
            // A long tip grows upwards, over the list, and never past the bottom of the window.
            Spacer().frame(height: 16).overlay(alignment: hovered == .add ? .bottomLeading : .bottomTrailing) { tip }
            // 16 points between the icons: each has 5 more on every side to click.
            HStack(spacing: 6) {
                button(.claude, model.claudeAccess ? .claudeOn : .claudeOff, isOn: model.claudeAccess) { tipWaits = true; model.setClaudeAccess(!model.claudeAccess) }
                    .accessibilityLabel("Claude access")
                    .accessibilityValue(model.claudeAccess ? "On" : "Off")
                button(.launch, model.autoLaunch ? .launchOn : .launchOff, isOn: model.autoLaunch) { model.setAutoLaunch(!model.autoLaunch) }
                    .accessibilityLabel("Auto-launch")
                    .accessibilityValue(model.autoLaunch ? "On" : "Off")
                button(.update, model.autoUpdate ? .updateOn : .updateOff, isOn: model.autoUpdate) { model.autoUpdate.toggle() }
                    .accessibilityLabel("Auto-update")
                    .accessibilityValue(model.autoUpdate ? "On" : "Off")
                    .accessibilityHint([model.updateNote, "Version \(version)"].compactMap { $0 }.joined(separator: ". "))
                button(.quit, .quit) { NSApp.terminate(nil) }
                    .accessibilityLabel("Quit Shutup")
            }
            // The space to click around the icons takes no room in the window.
            .padding(.horizontal, -5)
            .padding(.vertical, -6.5)
        }
        .font(.system(size: 13, weight: .medium))
        .onDisappear { hovered = nil }
    }

    private func button(_ item: FooterItem, _ icon: FooterIcon, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon.image.frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? Color.accentColor : .primary.opacity(hovered == item ? 1 : 0.68))
        .onHover { hover(item, $0) }
    }

    /// Shown at once, unlike the system tooltip, which waits. It uses the free space next to the icons, so it covers nothing.
    @ViewBuilder private var tip: some View {
        if let tipText {
            Text(tipText)
                .font(.caption)
                // The longest one needs several lines beside the icons.
                .lineLimit(5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)))
                .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var tipText: String? {
        if tipWaits, hovered == .claude { return nil }
        return switch hovered {
        case .add: "Add an exception"
        case .claude: model.claudeAccess ? "Claude access on" : ConnectHint.offTip
        case .launch: "Auto-launch \(model.autoLaunch ? "on" : "off")"
        case .update where model.autoUpdate && model.updateNote != nil: model.updateNote
        case .update: "Auto-update \(model.autoUpdate ? "on" : "off"), \(version)"
        case .quit: "Quit"
        case nil: nil
        }
    }

    private func hover(_ icon: FooterItem, _ inside: Bool) {
        if inside { hovered = icon } else if hovered == icon { hovered = nil }
        if !inside, icon == .claude { tipWaits = false }
    }
}

/// A small symbol with at least 28 by 28 points to click. It takes no more room than the symbol itself.
private struct SymbolButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: name).padding(10).contentShape(Rectangle()) }
            .buttonStyle(.borderless)
            .padding(-10)
    }
}

/// Every installed app, with a search. The arrow keys choose, Return adds, Escape goes back.
private struct AppPicker: View {
    @ObservedObject var model: AppModel
    let apps: [AppInfo]
    @State private var text = ""
    @State private var hovered: String?
    /// Chosen with the arrow keys; otherwise Return takes the first one.
    @State private var chosen: String?

    private var found: [AppInfo] { Search.filter(apps, text) { $0.name } }
    private var next: AppInfo? { found.first { $0.id == chosen } ?? found.first }

    private func move(_ step: Int, _ scroll: ScrollViewProxy) {
        let found = found
        guard !found.isEmpty else { return }
        let index = found.firstIndex { $0.id == chosen } ?? (text.isEmpty ? -1 : 0)
        chosen = found[min(max(index + step, 0), found.count - 1)].id
        hovered = nil
        scroll.scrollTo(chosen)
    }

    var body: some View {
        ScrollViewReader { scroll in VStack(alignment: .leading, spacing: 12) { content(scroll) } }
    }

    @ViewBuilder private func content(_ scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            SymbolButton(name: "chevron.left") { model.closeList() }
                .font(.system(size: 13, weight: .medium))
                .accessibilityLabel("Back")
            SearchField(text: $text, move: { move($0, scroll) }, submit: { if let next { model.add(next) } }, cancel: { model.closeList() })
                .onChange(of: text) { chosen = nil }
        }
        ScrollView {
            LazyVStack(spacing: 0) {
                rows(found)
            }
        }
        .frame(height: 300)
        .padding(.horizontal, -8)
        .overlay { if found.isEmpty, !apps.isEmpty { Text("No such app").font(.callout).foregroundStyle(.secondary) } }
        Button { model.chooseApp() } label: {
            // Higher than the text to click, but it takes no more room.
            Text("Not in the list? Choose a file…").padding(.vertical, 7).contentShape(Rectangle())
        }
            .buttonStyle(.borderless)
            .padding(.vertical, -7)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func rows(_ apps: [AppInfo]) -> some View {
        ForEach(apps) { app in
            Button { model.add(app) } label: { row(app) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isNext(app) ? .isSelected : [])
                .onHover { hovered = $0 ? app.id : (hovered == app.id ? nil : hovered) }
        }
    }

    /// What Return adds is marked once the search or the arrow keys are used.
    private func isNext(_ app: AppInfo) -> Bool { (chosen != nil || !text.isEmpty) && app == next }

    private func row(_ app: AppInfo) -> some View {
        let isMarked = hovered == app.id || (hovered == nil && isNext(app))
        return HStack(spacing: 8) {
            Image(nsImage: AppList.icon(app.id, path: app.path)).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
            Text(app.name).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isMarked ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }
}
