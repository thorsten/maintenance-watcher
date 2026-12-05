import Foundation
import MaintenanceCore

// What a refresh reads and which pull requests are worth a detail request: the repositories as the
// organisation lists them, the projects that are switched on, and the early filter.
extension AzureDevOpsAdapter {
    /// A repository of the organisation that passed the checks of `Mapping.repositoryRef`.
    struct Known: Sendable {
        var repository: Repository
        var ref: RepositoryRef
        var projectName: String
        var projectID: String
    }

    struct Catalog: Sendable {
        var known: [Known] = []
        /// Entries that were malformed, had no project or an address that is not the organisation's.
        var skipped = 0
        /// The ids of the repositories among them, lowercased, so that their pull requests are not counted twice.
        var skippedIDs: Set<String> = []

        var byID: [String: Known] {
            Dictionary(known.map { ($0.repository.id.lowercased(), $0) }) { first, _ in first }
        }
    }

    /// What a refresh asks for: the projects in their order and the repositories whose pull requests count.
    struct Plan: Sendable {
        var owners: [String] = []
        var projects: [String] = []
        /// Repository ids, lowercased.
        var keep: Set<String> = []
        var partialErrors: [String] = []
    }

    /// A pull request the early filter let through.
    struct Candidate: Sendable {
        var pull: PullRequest
        var known: Known
        var origin: Origin

        /// The threads carry the agent's status. Anyone can open a pull request from a fork under an agent's
        /// branch name, so only a branch of the repository itself gets its threads read, and only when the
        /// creator has an id to compare the comments' authors with.
        var wantsThreads: Bool {
            origin == .agent && !Mapping.isFromFork(pull) && pull.createdBy?.id?.isEmpty == false
        }
    }

    // MARK: Repositories

    /// Every Git repository of the organisation the token can read, one request.
    func readRepositories() async throws -> Catalog {
        let answer = try await client.get(Endpoints.repositories(), as: ListEnvelope<Repository>.self)
        var catalog = Catalog()
        for entry in answer.value {
            guard let repository = entry.value else {
                catalog.skipped += 1
                continue
            }
            guard let project = repository.project,
                let ref = Mapping.repositoryRef(repository, organization: organization)
            else {
                catalog.skipped += 1
                catalog.skippedIDs.insert(repository.id.lowercased())
                continue
            }
            catalog.known.append(
                Known(repository: repository, ref: ref, projectName: project.name, projectID: project.id))
        }
        return catalog
    }

    /// The project names of these repositories, each once, sorted without regard to case.
    static func owners(of known: [Known]) -> [String] {
        var seen: Set<String> = []
        let names = known.map(\.projectName).filter { seen.insert($0.lowercased()).inserted }
        return names.sorted { $0.lowercased() < $1.lowercased() }
    }

    // MARK: Plan

    func plan(for scope: Scope, catalog: Catalog) -> Plan {
        var plan = Plan()
        let excluded = Set(scope.excludedOwners.map { $0.lowercased() })
        let owners = scope.owners.isEmpty ? Self.owners(of: catalog.known) : scope.owners
        plan.owners = owners.filter { !excluded.contains($0.lowercased()) }
        let selected = Set(plan.owners.map { $0.lowercased() })

        var asked: [String: String] = [:]
        for known in catalog.known where selected.contains(known.projectName.lowercased()) {
            guard Self.isWanted(known, scope: scope) else { continue }
            plan.keep.insert(known.repository.id.lowercased())
            asked[known.projectName.lowercased()] = known.projectName
        }
        plan.projects = asked.values.sorted { $0.lowercased() < $1.lowercased() }

        for repository in scope.extraRepositories where repository.host.lowercased() == Self.host {
            guard let project = project(ofExtra: repository.owner) else { continue }
            guard
                let known = catalog.known.first(where: {
                    $0.projectName.lowercased() == project.lowercased()
                        && $0.repository.name.lowercased() == repository.name.lowercased()
                })
            else {
                plan.partialErrors.append("\(project)/\(repository.name) could not be read.")
                continue
            }
            guard Self.isWanted(known, scope: scope) else { continue }
            plan.keep.insert(known.repository.id.lowercased())
            if asked.updateValue(known.projectName, forKey: known.projectName.lowercased()) == nil {
                plan.projects.append(known.projectName)
            }
        }
        return plan
    }

    /// The project of an extra repository's owner `<organisation>/<project>`; nil for another organisation.
    private func project(ofExtra owner: String) -> String? {
        let parts = owner.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].lowercased() == organization.lowercased(), !parts[1].isEmpty else {
            return nil
        }
        return String(parts[1])
    }

    /// A fork and a disabled repository (what "archived" means here) are left out unless the scope asks.
    private static func isWanted(_ known: Known, scope: Scope) -> Bool {
        (scope.includeForks || known.repository.isFork != true)
            && (scope.includeArchived || known.repository.isDisabled != true)
    }

    // MARK: Early filter

    /// The dependency updates among the pull requests read. The others are dropped here, before any detail
    /// is read. The list may not carry labels (an unconfirmed assumption); the filter runs with what it has.
    func candidates(
        in reads: [ProjectRead], plan: Plan, catalog: Catalog, diagnostics: inout Diagnostics
    ) -> [Candidate] {
        let byID = catalog.byID
        var found: [Candidate] = []
        var seen: Set<Int> = []
        for read in reads {
            diagnostics.skippedPullRequests += read.skipped
            diagnostics.partialErrors += read.partialErrors
            for pull in read.pulls where seen.insert(pull.pullRequestId).inserted {
                diagnostics.fetchedPullRequests += 1
                guard let id = pull.repository?.id.lowercased(), let known = byID[id] else {
                    if pull.repository.map({ catalog.skippedIDs.contains($0.id.lowercased()) }) != true {
                        diagnostics.skippedPullRequests += 1
                    }
                    continue
                }
                guard plan.keep.contains(id),
                    let origin = OriginClassifier.origin(
                        author: pull.createdBy?.displayName ?? "", headBranch: Mapping.headBranch(pull.sourceRefName),
                        labels: (pull.labels ?? []).map(\.name), title: pull.title, rules: rules,
                        isFromFork: Mapping.isFromFork(pull))
                else { continue }
                found.append(Candidate(pull: pull, known: known, origin: origin))
            }
        }
        return found
    }
}
