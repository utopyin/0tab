import SwiftUI

/// The live disk on the left, the settings on the right.
struct SettingsView: View {
    @Bindable var preferences: Preferences
    let preview: LivePreview
    let chooseApplications: () -> Void
    let quit: () -> Void

    static let previewSize: CGFloat = 460
    static let paneWidth: CGFloat = 290

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                DesktopBackdrop()
                DiskView(model: preview.model, backdropBlending: .withinWindow)
                DiskInteraction(preview: preview)
            }
            .frame(width: Self.previewSize, height: Self.previewSize)
            .clipped()

            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    SettingRow("Open at login", isOn: $preferences.opensAtLogin)
                    Divider().padding(.horizontal, 12)
                    SettingRow("Open on the previous app", isOn: $preferences.opensOnPreviousApp)
                    Divider().padding(.horizontal, 12)
                    SettingRow("Animate opening and closing", isOn: $preferences.animatesOpenAndClose)
                }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quinary))

                Text("Ignored Apps")
                    .font(.headline)
                    .padding(.leading, 4)

                IgnoredList(preferences: preferences)

                HStack {
                    AddAppMenu(preferences: preferences, chooseApplications: chooseApplications)
                    Spacer()
                    Button("Quit", action: quit)
                }
            }
            .padding(18)
            .frame(width: Self.paneWidth, height: Self.previewSize)
        }
        .ignoresSafeArea()
        .onChange(of: preferences.ignoredBundleIDs) { preview.refresh() }
        .onAppear { preferences.refreshOpensAtLogin() }
    }
}

private struct SettingRow: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// Apps dropped here from the live disk are ignored. Dragged out, they come back.
private struct IgnoredList: View {
    let preferences: Preferences
    @State private var isTargeted = false

    private var drag: AppDragState { .shared }

    private var apps: [IgnoredApp] {
        preferences.ignoredBundleIDs
            .map { IgnoredApp(bundleID: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let apps = apps
        let isReceiving = isTargeted && drag.origin == .disk

        Group {
            if apps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 20, weight: .light))
                    Text("Drag apps here")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(apps) { app in
                            IgnoredAppRow(
                                app: app,
                                isLifted: drag.origin == .ignoredList && drag.bundleID == app.bundleID
                            ) {
                                withAnimation(.snappy) { preferences.stopIgnoring(app.bundleID) }
                            }
                        }
                    }
                    .padding(4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quinary))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(isReceiving ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.12), value: isReceiving)
        .overlay {
            AppDropTarget(onTargetChange: { isTargeted = $0 }) {
                guard let bundleID = drag.bundleID else { return false }
                if drag.origin == .disk {
                    withAnimation(.snappy) { preferences.ignore(bundleID) }
                }
                // Accepting a row dropped back on the list is what keeps it there.
                return true
            }
        }
    }
}

private struct IgnoredAppRow: View {
    let app: IgnoredApp
    let isLifted: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(nsImage: app.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 24, height: 24)
                Text(app.name)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .overlay(IgnoredAppDragSource(bundleID: app.bundleID, icon: app.icon, onRemove: onRemove))

            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop ignoring \(app.name)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .opacity(isLifted ? 0.3 : 1)
    }
}

/// Offers the running apps first, since those are the ones the user just saw on the disk.
private struct AddAppMenu: View {
    let preferences: Preferences
    let chooseApplications: () -> Void
    @State private var candidates: [Candidate] = []

    private struct Candidate: Identifiable {
        let bundleID: String
        let name: String
        let icon: NSImage
        var id: String { bundleID }
    }

    var body: some View {
        Menu {
            ForEach(candidates) { candidate in
                Button {
                    withAnimation(.snappy) { preferences.ignore(candidate.bundleID) }
                } label: {
                    Label {
                        Text(candidate.name)
                    } icon: {
                        Image(nsImage: candidate.icon)
                    }
                }
            }
            if !candidates.isEmpty { Divider() }
            Button("Choose from Applications…", action: chooseApplications)
        } label: {
            Label("Add App", systemImage: "plus")
        }
        .menuStyle(.button)
        .fixedSize()
        .onAppear(perform: reload)
        .onChange(of: preferences.ignoredBundleIDs) { reload() }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)
        ) { _ in reload() }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
        ) { _ in reload() }
    }

    private func reload() {
        let ownBundleID = Bundle.main.bundleIdentifier
        var seen = Set<String>()
        candidates = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> Candidate? in
                guard
                    let bundleID = app.bundleIdentifier,
                    bundleID != ownBundleID,
                    !preferences.ignoredBundleIDs.contains(bundleID),
                    seen.insert(bundleID).inserted
                else { return nil }
                return Candidate(bundleID: bundleID, name: app.localizedName ?? bundleID, icon: menuIcon(app.icon))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func menuIcon(_ icon: NSImage?) -> NSImage {
        let source = icon ?? NSWorkspace.shared.icon(for: .applicationBundle)
        let copy = source.copy() as? NSImage ?? source
        copy.size = NSSize(width: 18, height: 18)
        return copy
    }
}
