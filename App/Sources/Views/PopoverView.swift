import AppKit
import MaintenanceCore
import SwiftUI

/// The whole product in one popover: the list, and Settings as a panel inside it.
struct PopoverView: View {
    let controller: AppController
    /// Closes the popover (Esc).
    var close: () -> Void = {}

    var body: some View {
        Group {
            switch controller.screen {
            case .list: ListScreen(controller: controller, close: close)
            case .settings: SettingsScreen(controller: controller)
            }
        }
        .frame(width: PopoverLayout.width)
    }
}

/// Header, filter, grouped list, and the empty, error and offline states.
private struct ListScreen: View {
    let controller: AppController
    let close: () -> Void

    @FocusState private var focus: Focus?

    private enum Focus {
        case list, filter
    }

    private var model: PullRequestListModel { controller.model }
    private var strings: Strings { controller.strings }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let problem = controller.settingsProblem {
                noteLine(problem.message(strings), symbolName: "exclamationmark.triangle")
                Divider()
            }
            if model.accounts.isEmpty {
                // No usable account: the empty list below must not look healthy.
                noteLine(AdapterError.auth.message(strings), symbolName: "exclamationmark.triangle")
                Divider()
            } else if !model.failures.isEmpty {
                ForEach(model.failures, id: \.account) { failure in
                    noteLine(
                        failure.line(
                            name: model.displayName(of: failure.account) ?? failure.account.rawValue,
                            strings: strings, now: Date()),
                        symbolName: "exclamationmark.triangle")
                }
                Divider()
            } else if model.isScheduleStretched {
                noteLine(strings(.noteRateLimit), symbolName: "tortoise")
                Divider()
            }
            if controller.showsFilter {
                FilterBar(controller: controller, focus: $focus, filterFocus: .filter)
                Divider()
            }
            content
            Divider()
            footer
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focus, equals: .list)
        .onAppear { focus = .list }
        .onKeyPress(.downArrow) {
            model.moveSelection(by: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            model.moveSelection(by: -1)
            return .handled
        }
        .onKeyPress(.return) {
            focus == .list && model.openSelection() ? .handled : .ignored
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: strings(.headerSummary, model.totalCount, model.counter))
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
            iconButton(
                strings(.actionFilter) + " (⌘F)",
                controller.showsFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
            ) {
                controller.showsFilter.toggle()
                focus = controller.showsFilter ? .filter : .list
            }
            .keyboardShortcut("f")
            iconButton(strings(.actionSettings), "gearshape") {
                controller.screen = .settings
            }
            .keyboardShortcut(",")
            iconButton(strings(.actionRefresh) + " (⌘R)", "arrow.clockwise") {
                Task { await model.refresh() }
            }
            .keyboardShortcut("r")
            .disabled(model.isRefreshing)
        }
        .padding(10)
    }

    private func iconButton(_ label: String, _ symbolName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(verbatim: label)
            } icon: {
                Image(systemName: symbolName)
            }
            .labelStyle(.iconOnly)
        }
        .help(label)
    }

    /// "Last refresh 3 min ago", or how old the list on screen is when the last refresh failed. With a
    /// filter it also says how much of the list is shown.
    private var refreshLine: String {
        var parts: [String] = []
        if let lastRefresh = model.lastRefresh {
            let age = RefreshAge.text(since: lastRefresh, strings: strings)
            parts.append(strings(model.failures.isEmpty ? .headerLastRefresh : .headerListFrom, age))
        } else {
            parts.append(strings(model.isRefreshing ? .headerRefreshing : .headerNever))
        }
        if !model.filter.isEmpty {
            parts.append(strings(.headerShown, model.shownCount, model.totalCount))
        }
        return parts.joined(separator: " · ")
    }

    private func noteLine(_ text: String, symbolName: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: symbolName)
        }
        .font(.callout)
        .lineLimit(3)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var content: some View {
        let ambiguous = RepositoryGroup.ambiguous(model.groups)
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
                            RepositorySection(
                                controller: controller, group: group, showsHost: ambiguous.contains(group.repository))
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
            .frame(maxHeight: PopoverLayout.scrollHeight(screenHeight: controller.screenHeight))
        }
    }

    private var emptyLine: String {
        if model.totalCount > 0 { return strings(.emptyFiltered) }
        if model.lastRefresh != nil { return strings(.emptyNone) }
        return strings(model.isRefreshing ? .emptyLoading : .emptyNoData)
    }

    private var footer: some View {
        HStack {
            if model.isMock {
                Label {
                    Text(verbatim: strings(.footerMock))
                } icon: {
                    Image(systemName: "theatermasks")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text(verbatim: strings(.actionQuit))
            }
            .keyboardShortcut("q")
        }
        .padding(10)
    }
}

extension SettingsStore.Problem {
    func message(_ strings: Strings) -> String {
        switch self {
        case .unreadable: strings(.settingsProblemUnreadable)
        case .newerVersion(let version): strings(.settingsProblemNewer, version)
        }
    }
}

/// One repository with its pull requests, collapsible.
private struct RepositorySection: View {
    let controller: AppController
    let group: RepositoryGroup
    /// True when another host has a repository with the same `owner/name`.
    let showsHost: Bool

    private var title: String {
        group.repository.groupTitle(showsHost: showsHost)
    }

    var body: some View {
        let model = controller.model
        let isCollapsed = model.isCollapsed(group)
        Button {
            model.toggleCollapsed(group)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 12)
                Text(verbatim: title)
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
        .accessibilityLabel(controller.strings(.groupCount, title, group.pullRequests.count))

        if !isCollapsed {
            ForEach(group.pullRequests) { pullRequest in
                PullRequestRow(controller: controller, pullRequest: pullRequest)
                    .id(pullRequest.id)
            }
        }
    }
}

#Preview("List") {
    PreviewHost(adapter: MockAdapter())
}

#Preview("List, German") {
    PreviewHost(adapter: MockAdapter(), language: .de)
}

#Preview("Filtered") {
    PreviewHost(adapter: MockAdapter(), filter: ListFilter(ciStatuses: [.failing]))
}

#Preview("Filter matches nothing") {
    PreviewHost(adapter: MockAdapter(), filter: ListFilter(text: "no such package"))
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

#Preview("Two accounts") {
    PreviewHost(accounts: PreviewData.twoAccounts())
}

#Preview("Two accounts, one failed, list kept") {
    PreviewHost(
        accounts: PreviewData.twoAccounts(second: .failing(.network)),
        kept: [1: MockData.secondAccount(now: Date())])
}

#Preview("Two accounts, one failed, German") {
    PreviewHost(accounts: PreviewData.twoAccounts(second: .failing(.network)), language: .de)
}

#Preview("Popover with a GitLab account") {
    PreviewHost(accounts: PreviewData.withGitLab())
}

#Preview("GitLab account") {
    PreviewHost(accounts: PreviewData.withGitLab(), screen: .settings, selected: 1)
}

#Preview("All accounts failed") {
    PreviewHost(accounts: PreviewData.twoAccounts(first: .failing(.auth), second: .failing(.network)))
}

#Preview("No usable account") {
    PreviewHost(accounts: [])
}

#Preview("Settings") {
    PreviewHost(adapter: MockAdapter(), screen: .settings)
}

#Preview("Settings, German") {
    PreviewHost(adapter: MockAdapter(), language: .de, screen: .settings)
}
