import MaintenanceCore
import SwiftUI

/// One line per pull request. A click opens it in the browser; the context menu copies its link.
/// Titles and package names are untrusted input and are shown verbatim.
struct PullRequestRow: View {
    let model: PullRequestListModel
    let pullRequest: UpdatePullRequest

    var body: some View {
        let isGrouped = pullRequest.updates.count > 1
        let isExpanded = model.isExpanded(pullRequest)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                // Status is never shown by colour alone: the symbol differs and carries a label.
                Image(systemName: pullRequest.ci.symbolName)
                    .foregroundStyle(ciColor)
                    .help(pullRequest.ci.label)
                    .accessibilityLabel(pullRequest.ci.label)

                Text(verbatim: pullRequest.summary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                    .help(pullRequest.title)

                if isGrouped {
                    Button {
                        model.toggleExpanded(pullRequest)
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up.circle" : "chevron.down.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(isExpanded ? "Hide packages" : "Show packages")
                    .accessibilityLabel(isExpanded ? "Hide packages" : "Show packages")
                }

                Spacer(minLength: 4)

                if pullRequest.isSecurity {
                    Badge(text: "security", symbolName: "exclamationmark.shield", tint: .red)
                }
                if pullRequest.isDraft {
                    Badge(text: "draft")
                }
                Badge(text: pullRequest.updateType.label)
                Badge(text: pullRequest.origin.label)

                Text(verbatim: pullRequest.age())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 30, alignment: .trailing)
            }
            .padding(.vertical, 4)

            if isGrouped && isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(pullRequest.updates.enumerated()), id: \.offset) { _, update in
                        Text(verbatim: update.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                .padding(.leading, 24)
                .padding(.bottom, 4)
            }
        }
        .font(.callout)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(model.selection == pullRequest.id ? Color.accentColor.opacity(0.22) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.select(pullRequest)
            model.open(pullRequest)
        }
        .contextMenu {
            Button("Open in Browser") { model.open(pullRequest) }
            Button("Copy Link") { model.copyLink(of: pullRequest) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isLink)
        .accessibilityAction { model.open(pullRequest) }
    }

    private var ciColor: Color {
        switch pullRequest.ci {
        case .passing: .green
        case .failing: .red
        case .pending: .orange
        case .none: .secondary
        }
    }
}

private struct Badge: View {
    let text: String
    var symbolName: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 2) {
            if let symbolName {
                Image(systemName: symbolName)
            }
            Text(verbatim: text)
        }
        .font(.caption2)
        .foregroundStyle(tint)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .overlay(Capsule().strokeBorder(tint.opacity(0.5)))
        .fixedSize()
    }
}

#Preview("Every mock row") {
    let model = PullRequestListModel(adapter: MockAdapter(), isMock: true)
    VStack(alignment: .leading, spacing: 0) {
        ForEach(PreviewData.pullRequests) { pullRequest in
            PullRequestRow(model: model, pullRequest: pullRequest)
        }
    }
    .padding()
    .frame(width: 460)
}
