import AppKit
import MaintenanceCore
import SwiftUI

/// The whole product in one popover: header, grouped list, and the empty and error states.
struct PopoverView: View {
    let model: PullRequestListModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let error = model.error {
                errorLine(error)
                Divider()
            }
            content
            Divider()
            footer
        }
        .frame(width: 440)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.totalCount) open updates, \(model.counter) to review")
                    .font(.headline)
                if let lastRefresh = model.lastRefresh {
                    Text("Last refresh \(lastRefresh, format: .dateTime.hour().minute())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not refreshed yet")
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
            .help("Refresh")
        }
        .padding(10)
    }

    private func errorLine(_ error: AdapterError) -> some View {
        Label {
            Text(verbatim: error.message)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var content: some View {
        if model.groups.isEmpty {
            // After a failed first refresh the error line above already explains the empty list.
            Text(model.lastRefresh == nil ? "No data yet." : "No open dependency updates.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(model.groups) { group in
                        RepositorySection(group: group)
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: 420)
        }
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
    let group: RepositoryGroup
    @State private var isExpanded = true

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(group.pullRequests) { pullRequest in
                PullRequestRow(pullRequest: pullRequest)
            }
        } label: {
            HStack {
                Text(verbatim: group.repository.fullName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(verbatim: "\(group.pullRequests.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("\(group.pullRequests.count) open updates")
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

#Preview("Not refreshed yet") {
    PopoverView(model: PullRequestListModel(adapter: MockAdapter(), isMock: true))
}
