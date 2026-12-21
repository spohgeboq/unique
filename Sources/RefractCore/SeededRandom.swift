import Foundation

/// Deterministic SplitMix64 generator for reproducible, well-distributed transformation recipes.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    public mutating func nextUnit() -> Double {
        Double(next() >> 11) * (1.0 / Double(1 << 53))
    }

    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnit()
    }

    public mutating func nextSigned(magnitude: ClosedRange<Double>, preferredSign: Double? = nil) -> Double {
        let sign = preferredSign ?? (nextUnit() < 0.5 ? -1.0 : 1.0)
        return sign * nextDouble(in: magnitude)
    }

    public mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(next() % span)
    }

    public mutating func shuffledIndices(count: Int) -> [Int] {
        var arr = Array(0..<count)
        guard count > 1 else { return arr }
        for i in stride(from: count - 1, through: 1, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            arr.swapAt(i, j)
        }
        return arr
    }
}
