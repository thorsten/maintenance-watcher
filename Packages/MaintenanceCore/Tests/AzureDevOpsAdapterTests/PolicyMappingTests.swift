import Foundation
import MaintenanceCore
import Testing

@testable import AzureDevOpsAdapter

@Suite("Azure DevOps adapter: policies and votes")
struct PolicyMappingTests {
    static let viewerID = TestIDs.viewerID
    static let buildType = TestIDs.buildType
    static let countType = TestIDs.countType
    static let requiredType = TestIDs.requiredType

    private func record(_ status: String?, _ type: String?) -> PolicyEvaluation {
        PolicyEvaluation(status: status, typeID: type)
    }

    // MARK: CI

    @Test("a rejected or broken build or status record fails the change first")
    func ciFailing() {
        for status in ["rejected", "broken"] {
            let records = [
                record("approved", Self.buildType), record("running", Self.buildType), record(status, Self.buildType),
            ]
            #expect(Mapping.ci(records) == .failing)
        }
    }

    @Test("queued or running is pending")
    func ciPending() {
        for status in ["queued", "running"] {
            #expect(Mapping.ci([record("approved", Self.buildType), record(status, Self.buildType)]) == .pending)
        }
    }

    @Test("one approved record passes")
    func ciPassing() {
        #expect(Mapping.ci([record("notApplicable", Self.buildType), record("approved", Self.buildType)]) == .passing)
    }

    @Test("the type id is compared without case")
    func ciCase() {
        #expect(Mapping.ci([record("approved", Self.buildType.uppercased())]) == .passing)
    }

    @Test("nothing that says anything about a build is none")
    func ciNone() {
        #expect(Mapping.ci([]) == .none)
        #expect(Mapping.ci([record("notApplicable", Self.buildType)]) == .none)
        #expect(Mapping.ci([record("rejected", Self.countType), record("approved", Self.requiredType)]) == .none)
        #expect(Mapping.ci([record("rejected", "unknown-type"), record("approved", nil)]) == .none)
    }

    @Test("the status check policy is not known; its type set is empty")
    func statusTypesEmpty() {
        #expect(PolicyTypes.status.isEmpty)
        #expect(PolicyTypes.build == [Self.buildType])
        #expect(PolicyTypes.reviewers == [Self.countType, Self.requiredType])
    }

    // MARK: Review

    private func reviewer(_ id: String?, _ vote: Int?) -> Reviewer { Reviewer(id: id, vote: vote) }

    @Test(
        "my own vote",
        arguments: [
            (10, ReviewState.approved), (5, .approved), (-5, .changesRequested), (-10, .changesRequested),
            (0, .none),
        ] as [(Int, ReviewState)])
    func ownVote(_ vote: Int, _ expected: ReviewState) {
        let result = Mapping.review(reviewers: [reviewer(Self.viewerID, vote)], me: Self.viewerID, records: [])
        #expect(result == expected)
    }

    @Test("my id is compared without case")
    func reviewCase() {
        let result = Mapping.review(
            reviewers: [reviewer(Self.viewerID.uppercased(), 10)], me: Self.viewerID, records: [])
        #expect(result == .approved)
    }

    @Test("another reviewer's approval is not mine")
    func otherReviewer() {
        let reviewers = [reviewer("other", 10), reviewer(Self.viewerID, 0)]
        #expect(Mapping.review(reviewers: reviewers, me: Self.viewerID, records: []) == .none)
    }

    @Test("an empty id is never approved")
    func emptyMe() {
        #expect(Mapping.review(reviewers: [reviewer("", 10), reviewer(nil, 10)], me: "", records: []) == .none)
    }

    @Test(
        "a reviewer policy that waits or fails requires a review",
        arguments: ["queued", "running", "rejected", "broken"])
    func reviewRequired(_ status: String) {
        for type in [Self.countType, Self.requiredType] {
            #expect(
                Mapping.review(reviewers: [], me: Self.viewerID, records: [record(status, type)]) == .reviewRequired)
        }
    }

    @Test("a fulfilled or not applicable reviewer policy, or none, is none")
    func reviewNone() {
        #expect(
            Mapping.review(reviewers: [], me: Self.viewerID, records: [record("approved", Self.countType)]) == .none)
        #expect(
            Mapping.review(reviewers: [], me: Self.viewerID, records: [record("notApplicable", Self.requiredType)])
                == .none)
        #expect(Mapping.review(reviewers: [], me: Self.viewerID, records: [record("queued", Self.buildType)]) == .none)
        #expect(Mapping.review(reviewers: [], me: Self.viewerID, records: []) == .none)
    }

    @Test("my vote wins over a policy that waits")
    func voteBeforePolicy() {
        let records = [record("queued", Self.countType)]
        #expect(
            Mapping.review(reviewers: [reviewer(Self.viewerID, -10)], me: Self.viewerID, records: records)
                == .changesRequested)
        #expect(
            Mapping.review(reviewers: [reviewer(Self.viewerID, 10)], me: Self.viewerID, records: records) == .approved)
    }
}
