/// Overlap independent network waits while limiting the number of outstanding reads.
@MainActor
func concurrentReads<Input: Sendable, Output: Sendable>(
    _ inputs: [Input],
    read: @escaping @MainActor @Sendable (Input) async throws -> Output,
    consume: (Output) -> Void
) async throws {
    try await withThrowingTaskGroup(of: Output.self) { group in
        var remaining = inputs.makeIterator()
        for _ in 0..<4 {
            guard let input = remaining.next() else { break }
            group.addTask { try await read(input) }
        }
        while let output = try await group.next() {
            try Task.checkCancellation()
            consume(output)
            if let input = remaining.next() {
                group.addTask { try await read(input) }
            }
        }
    }
}
