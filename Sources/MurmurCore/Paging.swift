/// Which part of a long list is on screen.
public struct Paging: Equatable, Sendable {
    public static let sizes = [10, 20, 50, 100]

    public let total: Int
    public let size: Int
    /// From 0, and never past the end.
    public let page: Int

    public init(total: Int, size: Int, page: Int) {
        self.total = total
        self.size = Self.choices(for: total).last { $0 <= size } ?? Self.sizes[0]
        self.page = min(max(page, 0), max((total - 1) / self.size, 0))
    }

    /// The sizes that make a difference: 50 only once there are more than 20.
    public static func choices(for total: Int) -> [Int] {
        sizes.indices.filter { $0 == 0 || total > sizes[$0 - 1] }.map { sizes[$0] }
    }

    public var pages: Int { max((total + size - 1) / size, 1) }
    public var range: Range<Int> { min(page * size, total)..<min((page + 1) * size, total) }

    /// The page numbers to offer, with nil for a gap: 0 … 4 5 6 … 11
    public var numbers: [Int?] {
        guard pages > 7 else { return Array(0..<pages) }
        let near = max(1, min(page - 1, pages - 5))...min(pages - 2, max(page + 1, 4))
        return [0] + (near.lowerBound > 1 ? [nil] : []) + near.map { $0 } + (near.upperBound < pages - 2 ? [nil] : []) + [pages - 1]
    }
}
