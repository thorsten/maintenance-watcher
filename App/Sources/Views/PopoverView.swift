import AppKit
import MaintenanceCore
import SwiftUI

/// The whole product in one popover: header, grouped list, and the empty, error and offline states.
struct PopoverView: View {
    let model: PullRequestListModel
    /// Closes the popover (Esc).
    var close: () -> Void = {}

    @FocusState private var listHasFocus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let error = model.error {
                noteLine(error.message, symbolName: "exclamationmark.triangle")
                Divider()
            } else if model.isScheduleStretched {
                noteLine("GitHub's rate limit is low. Refreshing less often.", symbolName: "tortoise")
                Divider()
            }
            content
            Divider()
            footer
        }
        .frame(width: 460)
        .focusable()
        .focusEffectDisabled()
        .focused($listHasFocus)
        .onAppear { listHasFocus = true }
        .onKeyPress(.downArrow) {
            model.moveSelection(by: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            model.moveSelection(by: -1)
            return .handled
        }
        .onKeyPress(.return) {
            model.openSelection() ? .handled : .ignored
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.totalCount) open updates, \(model.counter) to review")
                    .font(.headline)
                // Redrawn every half minute so the age stays true while the popover is open.
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(verbatim: refreshLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.isRefreshing {
                ProgressView().controlSize(.small)
            }
            Button {
                Task { await model.refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .keyboardShortcut("r")
            .disabled(model.isRefreshing)
            .help("Refresh (⌘R)")
        }
        .padding(10)
    }

    /// "Last refresh 3 min ago", or how old the list on screen is when the last refresh failed.
    private var refreshLine: String {
        guard let lastRefresh = model.lastRefresh else {
            return model.isRefreshing ? "Refreshing…" : "Not refreshed yet"
        }
        let age = RefreshAge.text(since: lastRefresh)
        return model.error == nil ? "Last refresh \(age)" : "List from \(age)"
    }

    private func noteLine(_ text: String, symbolName: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: symbolName)
        }
        .font(.callout)
        .lineLimit(2)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var content: some View {
        if model.groups.isEmpty {
            // After a failed first refresh the error line above already explains the empty list.
            Text(verbatim: emptyLine)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(model.groups) { group in
                            RepositorySection(model: model, group: group)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .onChange(of: model.selection) { _, selection in
                    if let selection {
                        proxy.scrollTo(selection)
                    }
                }
            }
            // About ten rows without scrolling.
            .frame(maxHeight: 400)
        }
    }

    private var emptyLine: String {
        if model.lastRefresh != nil { return "No open dependency updates." }
        return model.isRefreshing ? "Loading…" : "No data yet."
    }

    private var footer: some View {
        HStack {
            if model.isMock {
                Label("Mock data", systemImage: "theatermasks")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(10)
    }
}

/// One repository with its pull requests, collapsible.
private struct RepositorySection: View {
    let model: PullRequestListModel
    let group: RepositoryGroup

    var body: some View {
        let isCollapsed = model.isCollapsed(group)
        Button {
            model.toggleCollapsed(group)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 12)
                Text(verbatim: group.repository.fullName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(verbatim: "\(group.pullRequests.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.repository.fullName), \(group.pullRequests.count) open updates")
        .accessibilityHint(isCollapsed ? "Expands the group" : "Collapses the group")

        if !isCollapsed {
            ForEach(group.pullRequests) { pullRequest in
                PullRequestRow(model: model, pullRequest: pullRequest)
                    .id(pullRequest.id)
            }
        }
    }
}

#Preview("List") {
    PreviewHost(adapter: MockAdapter())
}

#Preview("Empty") {
    PreviewHost(adapter: MockAdapter.empty)
}

#Preview("Error, no data") {
    PreviewHost(adapter: MockAdapter.failing(.network))
}

#Preview("Offline, last list kept") {
    PreviewHost(adapter: MockAdapter.failing(.network), cached: true)
}

#Preview("Rate limited, last list kept") {
    PreviewHost(adapter: MockAdapter.failing(.rateLimited(resetAt: Date().addingTimeInterval(1800))), cached: true)
}

#Preview("Not refreshed yet") {
    PopoverView(model: PullRequestListModel(adapter: MockAdapter(), isMock: true))
}
