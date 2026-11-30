import MaintenanceCore
import SwiftUI

/// One line per pull request. A click opens it in the browser; the context menu copies its link.
/// Titles and package names are untrusted input and are shown verbatim.
struct PullRequestRow: View {
    let controller: AppController
    let pullRequest: UpdatePullRequest

    private var model: PullRequestListModel { controller.model }
    private var strings: Strings { controller.strings }

    var body: some View {
        let isGrouped = pullRequest.updates.count > 1
        let isExpanded = model.isExpanded(pullRequest)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                // Status is never shown by colour alone: the symbol differs and carries a label.
                Image(systemName: pullRequest.ci.symbolName)
                    .foregroundStyle(ciColor)
                    .help(strings(pullRequest.ci.key))
                    .accessibilityLabel(strings(pullRequest.ci.key))

                Text(verbatim: pullRequest.summary(strings))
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
                    .help(strings(isExpanded ? .rowHidePackages : .rowShowPackages))
                    .accessibilityLabel(strings(isExpanded ? .rowHidePackages : .rowShowPackages))
                }

                Spacer(minLength: 4)

                if pullRequest.isSecurity {
                    Badge(text: strings(.badgeSecurity), symbolName: "exclamationmark.shield", tint: .red)
                }
                if pullRequest.isDraft {
                    Badge(text: strings(.badgeDraft))
                }
                Badge(text: strings(pullRequest.updateType.key))
                Badge(text: strings(pullRequest.origin.key))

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
            Button {
                model.open(pullRequest)
            } label: {
                Text(verbatim: strings(.rowOpen))
            }
            Button {
                model.copyLink(of: pullRequest)
            } label: {
                Text(verbatim: strings(.rowCopy))
            }
            Divider()
            Button {
                controller.ignoreRepository(of: pullRequest)
            } label: {
                Text(verbatim: strings(.rowIgnoreRepository))
            }
            // A grouped update is only hidden when every package in it is ignored, so the offer is made
            // for single packages.
            if pullRequest.updates.count == 1, let package = pullRequest.updates.first {
                Button {
                    controller.ignorePackage(package.name)
                } label: {
                    Text(verbatim: strings(.rowIgnorePackage, package.name))
                }
            }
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
    PreviewHost(adapter: MockAdapter())
}
