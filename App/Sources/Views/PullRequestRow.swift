import MaintenanceCore
import SwiftUI

/// One line per pull request. Titles and package names are untrusted input and are shown verbatim.
struct PullRequestRow: View {
    let pullRequest: UpdatePullRequest

    var body: some View {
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

            Spacer(minLength: 4)

            if pullRequest.isSecurity {
                Badge(text: "security", symbolName: "exclamationmark.shield", tint: .red)
            }
            if pullRequest.isDraft {
                Badge(text: "draft")
            }
            Badge(text: pullRequest.updateType.label)
            Badge(text: pullRequest.origin.label)

            Text(pullRequest.createdAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 52, alignment: .trailing)
        }
        .font(.callout)
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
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
    }
}

#Preview("Every mock row") {
    VStack(alignment: .leading, spacing: 0) {
        ForEach(PreviewData.pullRequests) { pullRequest in
            PullRequestRow(pullRequest: pullRequest)
        }
    }
    .padding()
    .frame(width: 440)
}
