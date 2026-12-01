/// Something worth a notification (F9).
public struct NotificationEvent: Hashable, Codable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case securityUpdate
        case ciFailed
        case agentPrepared

        /// When several kinds apply to one pull request in one refresh, the most important one is reported.
        var priority: Int {
            switch self {
            case .securityUpdate: 0
            case .ciFailed: 1
            case .agentPrepared: 2
            }
        }
    }

    public let kind: Kind
    public let pullRequest: UpdatePullRequest

    public init(kind: Kind, pullRequest: UpdatePullRequest) {
        self.kind = kind
        self.pullRequest = pullRequest
    }
}

/// What the app remembers between refreshes and across restarts, so that each event notifies once.
///
/// It holds pull request identities and states only; no titles, no bodies.
public struct NotificationLedger: Hashable, Codable, Sendable {
    struct Entry: Hashable, Codable, Sendable {
        var id: PullRequestID
        var ci: CIStatus
        var seenAsSecurity: Bool
        var seenAsAgent: Bool
    }

    /// False until the first successful refresh. That refresh notifies nothing.
    public private(set) var isPrimed: Bool
    var entries: [Entry]

    public init() {
        isPrimed = false
        entries = []
    }

    init(isPrimed: Bool, entries: [Entry]) {
        self.isPrimed = isPrimed
        self.entries = entries
    }
}

/// Compares the current list with what was seen before and returns the events to notify.
///
/// Pure: the same ledger and list always give the same result. Call it only after a successful refresh.
public enum ChangeDetector {
    public struct Result: Hashable, Sendable {
        /// At most one event per pull request, in list order.
        public let events: [NotificationEvent]
        /// Store this and pass it to the next call.
        public let ledger: NotificationLedger
    }

    /// - Parameters:
    ///   - current: The visible pull requests of this refresh. Hidden ones must not be passed in.
    ///   - ledger: The ledger returned by the previous call, or `NotificationLedger()` on first start.
    ///   - enabledKinds: Kinds that are switched on. A switched-off kind is still recorded as seen,
    ///     so switching it on later does not report old events.
    ///   - silent: Pull requests that are recorded like any other but never reported in this call, for
    ///     example those of an account that delivered its first list.
    public static func detect(
        current: [UpdatePullRequest],
        ledger: NotificationLedger,
        enabledKinds: Set<NotificationEvent.Kind> = Set(NotificationEvent.Kind.allCases),
        silent: Set<PullRequestID> = []
    ) -> Result {
        let known = Dictionary(ledger.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var events: [NotificationEvent] = []
        var entries: [NotificationLedger.Entry] = []

        for pullRequest in PullRequestOrder.sorted(current) {
            let previous = known[pullRequest.id]
            let isAgent = pullRequest.origin == .agent
            entries.append(
                NotificationLedger.Entry(
                    id: pullRequest.id,
                    ci: pullRequest.ci,
                    seenAsSecurity: pullRequest.isSecurity || previous?.seenAsSecurity == true,
                    seenAsAgent: isAgent || previous?.seenAsAgent == true
                )
            )
            guard ledger.isPrimed, !silent.contains(pullRequest.id) else { continue }

            var kinds: [NotificationEvent.Kind] = []
            if pullRequest.isSecurity, previous?.seenAsSecurity != true {
                kinds.append(.securityUpdate)
            }
            // Only a change on a known pull request counts. One that is already red when first seen does not.
            if pullRequest.ci == .failing, let previous, previous.ci != .failing {
                kinds.append(.ciFailed)
            }
            if isAgent, previous?.seenAsAgent != true {
                kinds.append(.agentPrepared)
            }
            let reported = kinds.filter(enabledKinds.contains).min { $0.priority < $1.priority }
            if let reported {
                events.append(NotificationEvent(kind: reported, pullRequest: pullRequest))
            }
        }
        // Pull requests that are gone (merged or closed) leave the ledger.
        return Result(events: events, ledger: NotificationLedger(isPrimed: true, entries: entries))
    }
}
