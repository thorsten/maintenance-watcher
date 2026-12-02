/// Runs `work` for every input, a few at a time, and returns the results in the order of the inputs.
/// A `limit` below 1 counts as 1.
package func concurrently<Input: Sendable, Output: Sendable>(
    _ inputs: [Input],
    limit: Int,
    _ work: @escaping @Sendable (Input) async throws -> Output
) async throws -> [Output] {
    let limit = max(limit, 1)
    var results: [Int: Output] = [:]
    for start in stride(from: 0, to: inputs.count, by: limit) {
        let indices = start..<min(start + limit, inputs.count)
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
