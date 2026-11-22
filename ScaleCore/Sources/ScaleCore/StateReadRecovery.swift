/// A missing read reply is safe to request again. A control is never retried.
public struct StateReadRecovery: Sendable {
    private var retries: [StateQuery: Int] = [:]

    public init() {}

    public mutating func retry(after request: ScaleRequest) -> ScaleRequest? {
        guard case .read(let query) = request, retries[query, default: 0] < 2 else { return nil }
        retries[query, default: 0] += 1
        return .read(query)
    }

    public mutating func reset(_ query: StateQuery) { retries[query] = nil }
}
