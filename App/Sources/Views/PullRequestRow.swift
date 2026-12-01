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
        let replaced = model.superseded[pullRequest.id] ?? []
        let hasDetails = pullRequest.agent?.hasDetails == true || !replaced.isEmpty
        let isExpanded = model.isExpanded(pullRequest)
        let showKey: L10n = hasDetails ? .rowShowDetails : .rowShowPackages
        let hideKey: L10n = hasDetails ? .rowHideDetails : .rowHidePackages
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

                if isGrouped || hasDetails {
                    Button {
                        model.toggleExpanded(pullRequest)
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up.circle" : "chevron.down.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(strings(isExpanded ? hideKey : showKey))
                    .accessibilityLabel(strings(isExpanded ? hideKey : showKey))
                }

                Spacer(minLength: 4)

                if pullRequest.isSecurity {
                    Badge(text: strings(.badgeSecurity), symbolName: "exclamationmark.shield", tint: .red)
                }
                // The agent's warning: never by colour alone, the symbol and the words say it.
                if let warning = pullRequest.agent?.warningKey {
                    Badge(text: strings(warning), symbolName: "exclamationmark.triangle", tint: .orange)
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
            if hasDetails && isExpanded {
                AgentDetails(controller: controller, agent: pullRequest.agent, replaced: replaced)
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

/// What the agent's status comment says, and the pull requests it replaces that are still open.
/// Everything here is untrusted text from a repository and is shown verbatim, as plain text.
private struct AgentDetails: View {
    let controller: AppController
    let agent: AgentInfo?
    let replaced: [UpdatePullRequest]

    private var strings: Strings { controller.strings }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let summary = agent?.summary {
                Text(verbatim: summary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let duration = agent?.durationText(strings) {
                Text(verbatim: strings(.agentRun, duration))
            }
            if let cost = agent?.costText {
                Text(verbatim: strings(.agentCost, cost))
            }
            if !replaced.isEmpty {
                Text(verbatim: strings(.agentReplaces, replaced.count))
                    .padding(.top, 2)
                ForEach(replaced) { pullRequest in
                    Button {
                        controller.model.open(pullRequest)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: pullRequest.ci.symbolName)
                                .accessibilityLabel(strings(pullRequest.ci.key))
                            if pullRequest.isSecurity {
                                Image(systemName: "exclamationmark.shield")
                                    .accessibilityLabel(strings(.badgeSecurity))
                            }
                            Text(verbatim: "#\(pullRequest.number) \(pullRequest.summary(strings))")
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(pullRequest.title)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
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

#Preview("Agent: ready, needs attention, failed") {
    PreviewHost(adapter: MockAdapter(pullRequests: PreviewData.agentStates))
}

#Preview("Agent: status and replaced pull requests") {
    PreviewHost(adapter: MockAdapter(pullRequests: PreviewData.agentStates), expandsAgentRows: true)
}

#Preview("Agent: status and replaced pull requests, German") {
    PreviewHost(adapter: MockAdapter(pullRequests: PreviewData.agentStates), language: .de, expandsAgentRows: true)
}
