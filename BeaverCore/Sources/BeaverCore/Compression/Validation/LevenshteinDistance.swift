import Foundation

public enum LevenshteinDistance {
    public static func distance(_ a: String, _ b: String) -> Int {
        let s = Array(a)
        let t = Array(b)
        if s.isEmpty { return t.count }
        if t.isEmpty { return s.count }
        var previous = Array(0...t.count)
        var current = [Int](repeating: 0, count: t.count + 1)
        for i in 1...s.count {
            current[0] = i
            for j in 1...t.count {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + cost
                )
            }
            swap(&previous, &current)
        }
        return previous[t.count]
    }

    /// CER = (substitutions + deletions + insertions) / referenceCharacterCount.
    /// Empty reference is not defined; returns nil.
    public static func characterErrorRate(reference: String, hypothesis: String) -> Double? {
        guard !reference.isEmpty else { return nil }
        return Double(distance(reference, hypothesis)) / Double(reference.count)
    }
}
