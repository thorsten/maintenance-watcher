import Foundation
import MaintenanceCore

// The requests of a refresh: the identity, the pages of a project's pull requests, one pull request with its
// policy evaluations, and the threads of an agent-prepared pull request. Every one is a GET through `client`.
extension AzureDevOpsAdapter {
    // MARK: Identity

    func identity() async throws -> ConnectionData.AuthenticatedUser {
        try await client.get(Endpoints.identity(), as: ConnectionData.self).authenticatedUser
    }

    /// A failure of one request that costs that request's data only: a 403 (the token may not read it) or a 404.
    /// Anything else (another status, an answer that does not decode) ends the refresh, so the app keeps its
    /// last list instead of showing a transient failure as a smaller one. A rejected token (401, 203, a
    /// redirect), a rate limit and a lost connection end the refresh as well.
    private static func isTolerable(_ error: any Error) -> Bool {
        if error is RESTClient.ForbiddenError { return true }
        if let error = error as? AdapterError { return RESTClient.isNotFound(error) }
        return false
    }

    /// The error a refresh reports when it has to end because of a tolerated failure.
    private static func reported(_ error: any Error) -> AdapterError {
        (error as? AdapterError) ?? .auth
    }

    /// A request whose 403 is tolerated by the caller.
    private func read<Payload: Decodable & Sendable>(_ endpoint: Endpoint, as type: Payload.Type) async throws
        -> Payload
    {
        try await client.get(endpoint, as: type, readsForbidden: true)
    }

    // MARK: Pull requests of a project

    struct ProjectRead: Sendable {
        var project: String
        var pulls: [PullRequest] = []
        /// Entries of the list that were malformed.
        var skipped = 0
        var partialErrors: [String] = []
        /// Why the project could not be read, when it could not.
        var failure: AdapterError?
    }

    /// The active pull requests of a project, page by page until a page is not full or adds nothing new. A
    /// project that keeps answering new full pages ends at the bound and is named in the partial errors. A
    /// project the token cannot read is a partial error too.
    func pullRequests(of project: String) async throws -> ProjectRead {
        var read = ProjectRead(project: project)
        var seen: Set<Int> = []
        let size = limits.pullRequestPageSize
        for page in 0..<limits.maxPagesPerProject {
            let answer: ListEnvelope<PullRequest>
            do {
                let endpoint = Endpoints.pullRequests(project: project, top: size, skip: page * size)
                answer = try await self.read(endpoint, as: ListEnvelope<PullRequest>.self)
            } catch  where Self.isTolerable(error) {
                read.partialErrors.append("\(project) could not be read.")
                read.failure = Self.reported(error)
                return read
            }
            var added = 0
            for entry in answer.value {
                guard let pull = entry.value else {
                    read.skipped += 1
                    continue
                }
                if seen.insert(pull.pullRequestId).inserted {
                    added += 1
                    read.pulls.append(pull)
                }
            }
            if answer.value.count < size || added == 0 { return read }
        }
        read.partialErrors.append("\(project) has more than \(limits.maxPagesPerProject) pages of pull requests.")
        return read
    }

    // MARK: Detail and policy evaluations

    struct DetailRead: Sendable {
        var snapshot: PullRequestSnapshot?
        /// The single pull request; `nil` when it could not be read.
        var detail: PullRequest?
        /// The pull request disappeared between the list and its detail.
        var vanished = false
        var partialErrors: [String] = []
    }

    /// The pull request itself (the list cuts the description) and its policy evaluations. Without the
    /// evaluations CI is none and the review comes from the votes only.
    func detail(of candidate: Candidate, viewer: String) async throws -> DetailRead {
        let pull = candidate.pull
        let known = candidate.known
        let label = "\(known.projectName)/\(known.repository.name)!\(pull.pullRequestId)"
        var read = DetailRead()
        var full: PullRequest?
        do {
            let endpoint = Endpoints.pullRequest(
                project: known.projectName, repositoryID: known.repository.id, id: pull.pullRequestId)
            full = try await self.read(endpoint, as: PullRequest.self)
        } catch let error as AdapterError where RESTClient.isNotFound(error) {
            read.vanished = true
            return read
        } catch  where Self.isTolerable(error) {
            // Shown from the list's data (a 403), without threads: whether it comes from a fork is not known.
            read.partialErrors.append("\(label) could not be read in full.")
        }
        read.detail = full

        var records: [PolicyEvaluation] = []
        do {
            let endpoint = Endpoints.policyEvaluations(projectID: known.projectID, pullRequestID: pull.pullRequestId)
            records = try await self.read(endpoint, as: ListEnvelope<PolicyEvaluation>.self).value.compactMap(\.value)
        } catch  where Self.isTolerable(error) {
            read.partialErrors.append("The checks of \(label) could not be read.")
        }
        read.snapshot = Mapping.snapshot(
            list: pull, detail: full, repository: known.ref, organization: organization, me: viewer,
            records: records, threads: [])
        return read
    }

    struct Agent: Sendable {
        var index: Int
        var candidate: Candidate
        var snapshot: PullRequestSnapshot
    }

    /// The snapshots of the candidates, in their order, and which of them have threads to read. A pull
    /// request that vanished is left out; one that cannot be mapped is counted as skipped.
    func snapshots(
        of found: [Candidate], viewer: String, diagnostics: inout Diagnostics
    ) async throws -> (snapshots: [PullRequestSnapshot], agents: [Agent]) {
        let details = try await concurrently(found) { try await detail(of: $0, viewer: viewer) }
        var snapshots: [PullRequestSnapshot] = []
        var agents: [Agent] = []
        for (candidate, read) in zip(found, details) {
            diagnostics.partialErrors += read.partialErrors
            guard !read.vanished else { continue }
            guard let snapshot = read.snapshot else {
                diagnostics.skippedPullRequests += 1
                continue
            }
            if candidate.wantsThreads, read.detail.map({ !Mapping.isFromFork($0) }) == true {
                agents.append(Agent(index: snapshots.count, candidate: candidate, snapshot: snapshot))
            }
            snapshots.append(snapshot)
        }
        return (snapshots, agents)
    }

    /// Reads the threads of the agent-prepared pull requests and sets the comments of their snapshots.
    func addComments(
        of agents: [Agent], to snapshots: inout [PullRequestSnapshot], diagnostics: inout Diagnostics
    ) async throws {
        let reads = try await concurrently(agents) { try await comments(of: $0.candidate, $0.snapshot) }
        for (agent, read) in zip(agents, reads) {
            snapshots[agent.index].comments = read.comments
            diagnostics.partialErrors += read.partialErrors
            diagnostics.agentCommentsReadable = (diagnostics.agentCommentsReadable ?? true) && read.readable
        }
    }

    // MARK: Threads

    struct ThreadsRead: Sendable {
        var comments: [PullRequestComment] = []
        var readable = true
        var partialErrors: [String] = []
    }

    /// The creator's comments of an agent-prepared pull request. Never fails a refresh over a missing
    /// thread: without its comments the pull request is shown without a status (agent convention, level 1).
    func comments(of candidate: Candidate, _ snapshot: PullRequestSnapshot) async throws -> ThreadsRead {
        let known = candidate.known
        let endpoint = Endpoints.threads(
            project: known.projectName, repositoryID: known.repository.id, id: candidate.pull.pullRequestId)
        do {
            let threads = try await self.read(endpoint, as: ListEnvelope<CommentThread>.self).value.compactMap(\.value)
            let comments = Mapping.comments(
                threads, creatorID: candidate.pull.createdBy?.id, author: snapshot.author)
            return ThreadsRead(comments: comments)
        } catch  where Self.isTolerable(error) {
            let label = "\(known.projectName)/\(known.repository.name)!\(candidate.pull.pullRequestId)"
            return ThreadsRead(readable: false, partialErrors: ["The comments of \(label) could not be read."])
        }
    }

    // MARK: Concurrency

    /// Runs `work` for every input, a few at a time, and returns the results in the order of the inputs.
    func concurrently<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        _ work: @escaping @Sendable (Input) async throws -> Output
    ) async throws -> [Output] {
        var results: [Int: Output] = [:]
        for start in stride(from: 0, to: inputs.count, by: limits.maxConcurrentRequests) {
            let indices = start..<min(start + limits.maxConcurrentRequests, inputs.count)
            try await withThrowingTaskGroup(of: (Int, Output).self) { group in
                for index in indices {
                    group.addTask { (index, try await work(inputs[index])) }
                }
                for try await (index, result) in group {
                    results[index] = result
                }
            }
        }
        return inputs.indices.compactMap { results[$0] }
    }
}
