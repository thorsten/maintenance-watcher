import Foundation
import MaintenanceCore

// The requests of a refresh: the account, the member projects, the merge requests of a batch of projects page
// by page, and the notes of agent-prepared merge requests.
extension GitLabAdapter {
    // MARK: Account and projects

    /// The account of the token. GitLab answers `null` for a token it does not accept: an auth error.
    func currentUser() async throws -> (user: CurrentUserPayload.CurrentUser, partialErrors: [String]) {
        let result = try await client.run(Queries.currentUser, as: CurrentUserPayload.self)
        guard let user = result.payload.currentUser else { throw AdapterError.auth }
        return (user, result.partialErrors)
    }

    /// Every page of the projects the account is a member of.
    func memberProjects() async throws -> (projects: [ProjectNode], partialErrors: [String]) {
        var projects: [ProjectNode] = []
        var partialErrors: [String] = []
        var cursor: String?
        for _ in 0..<Self.maxPages {
            let variables: [String: GraphQLValue] = [
                "first": .int(limits.projectPageSize), "after": cursor.map(GraphQLValue.string) ?? .null,
            ]
            let page = try await client.run(Queries.projects, variables: variables, as: ProjectsPayload.self)
            partialErrors += page.partialErrors
            guard let connection = page.payload.projects else { break }
            projects += (connection.nodes ?? []).compactMap { $0?.value }
            guard connection.pageInfo.hasNextPage, let next = connection.pageInfo.endCursor, next != cursor else {
                break
            }
            cursor = next
        }
        return (projects, partialErrors)
    }

    // MARK: Merge requests

    /// A project as GitLab answered for it, and its open merge requests of all pages.
    struct ProjectRead: Sendable {
        var path: String
        /// `nil` when GitLab answered `null`: the project is gone or the token cannot read it.
        var project: ProjectNode?
        var nodes: [Lenient<MergeRequestNode>?] = []
    }

    struct MergeRequestRead: Sendable {
        var projects: [ProjectRead] = []
        var partialErrors: [String] = []
        /// Whether GitLab refused a document as too complex and smaller requests were used.
        var reduced = false
    }

    /// The open merge requests of these projects, `projectsPerRequest` projects per request, in their order.
    func mergeRequests(of paths: [String]) async throws -> MergeRequestRead {
        let batches = Self.chunks(paths, of: limits.projectsPerRequest)
        var all = MergeRequestRead()
        for batch in try await concurrently(batches, { try await read($0) }) {
            all.projects += batch.projects
            all.partialErrors += batch.partialErrors
            all.reduced = all.reduced || batch.reduced
        }
        return all
    }

    /// One batch. When GitLab refuses the document as too complex, the batch is read once more, one project
    /// at a time with half the page; the limit of an instance can be lower than gitlab.com's. A second
    /// refusal fails the refresh.
    private func read(_ batch: [String]) async throws -> MergeRequestRead {
        do {
            return try await allPages(of: batch, pageSize: limits.mergeRequestPageSize)
        } catch let AdapterError.unexpected(message) where message == GraphQLClient.tooComplexMessage {
            let pageSize = max(limits.mergeRequestPageSize / 2, 1)
            var all = MergeRequestRead(reduced: true)
            for single in try await concurrently(batch, { try await allPages(of: [$0], pageSize: pageSize) }) {
                all.projects += single.projects
                all.partialErrors += single.partialErrors
            }
            return all
        }
    }

    /// Every page of the merge requests of these projects. A project with a further page is asked again with
    /// its cursor; the others are left out of that request. Nothing is returned unless every page arrived.
    private func allPages(of paths: [String], pageSize: Int) async throws -> MergeRequestRead {
        var result = MergeRequestRead(projects: paths.map { ProjectRead(path: $0) })
        // The projects still to ask for, by their index in `paths`, with the cursor of their next page.
        var pending: [(index: Int, cursor: String?)] = paths.indices.map { ($0, nil) }
        for _ in 0..<Self.maxPages where !pending.isEmpty {
            var variables: [String: GraphQLValue] = ["first": .int(pageSize)]
            for (slot, entry) in pending.enumerated() {
                variables["path\(slot)"] = .string(paths[entry.index])
                variables["after\(slot)"] = entry.cursor.map(GraphQLValue.string) ?? .null
            }
            let page = try await client.run(
                Queries.mergeRequests(count: pending.count), variables: variables, as: MergeRequestsPayload.self)
            result.partialErrors += page.partialErrors
            var next: [(index: Int, cursor: String?)] = []
            for (slot, entry) in pending.enumerated() {
                guard let answer = page.payload.projects[slot] else { continue }
                result.projects[entry.index].project = result.projects[entry.index].project ?? answer.project
                guard let connection = answer.mergeRequests else { continue }
                result.projects[entry.index].nodes += connection.nodes ?? []
                if connection.pageInfo.hasNextPage, let cursor = connection.pageInfo.endCursor, cursor != entry.cursor {
                    next.append((entry.index, cursor))
                }
            }
            pending = next
        }
        return result
    }

    // MARK: Notes

    /// Merge requests of one project whose notes share one request.
    struct NotesBatch: Sendable {
        var path: String
        var iids: [String]
    }

    struct AgentNotes: Sendable {
        /// The notes as comments, by `key(path, iid)`.
        var comments: [String: [PullRequestComment]] = [:]
        /// `nil` when there was nothing to read.
        var readable: Bool?
        var partialErrors: [String] = []
    }

    /// The notes of agent-prepared merge requests. Never fails a refresh: without its notes an agent merge
    /// request is shown without a status (agent convention, level 1).
    func agentNotes(of batches: [NotesBatch]) async -> AgentNotes {
        guard !batches.isEmpty else { return AgentNotes() }
        let results = try? await concurrently(batches) { await notes(of: $0) }
        var all = AgentNotes(readable: results != nil)
        for batch in results ?? [] {
            all.comments.merge(batch.comments) { first, _ in first }
            all.readable = all.readable == true && batch.readable == true
            all.partialErrors += batch.partialErrors
        }
        return all
    }

    private func notes(of batch: NotesBatch) async -> AgentNotes {
        // `$iids` is never empty: a request without iids would read the notes of any merge request.
        guard !batch.iids.isEmpty else { return AgentNotes() }
        let variables: [String: GraphQLValue] = [
            "path": .string(batch.path), "iids": .strings(batch.iids), "first": .int(batch.iids.count),
        ]
        guard let result = try? await client.run(Queries.notes, variables: variables, as: NotesPayload.self) else {
            return AgentNotes(readable: false)
        }
        var notes = AgentNotes(readable: result.payload.project != nil, partialErrors: result.partialErrors)
        for node in (result.payload.project?.mergeRequests?.nodes ?? []).compactMap({ $0?.value }) {
            guard let iid = Int(node.iid), let entries = node.notes?.nodes else {
                // The merge request is there, its notes are not: the token may not read them.
                notes.readable = false
                continue
            }
            notes.comments[Self.key(batch.path, iid)] = Mapping.comments(from: entries.compactMap { $0?.value })
        }
        return notes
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
