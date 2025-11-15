//
//  SwiftExtensions.swift
//
//  Copyright © 2025 Nick Nallick. Licensed under the MIT License.
//

#if canImport(FoundationExtensions)
import FoundationExtensions
#else
import Foundation
#endif

/// Duration maintains attoseconds as Int128.
/// UInt isn't large enough for a general Duration solution here, but it's large enough for our needs for debounce time and timestamps.
///
extension Duration {

    internal var microseconds: UInt { UInt(attoseconds/1_000_000_000_000) }
    internal var nanoseconds: UInt64 { UInt64(attoseconds/1_000_000_000) }
}

extension Dictionary where Key == GPIO.Line.Value, Value == [GPIO.Line.Index] {

    /// Creates a Dictionary from arrays of line indices, and the line values to associate with the cooresponding index.
    /// The resulting dictionary keys are the unique line values present. The dictionary values are arrays of the associated line indices.
    ///
    /// - Parameters:
    ///   - values: The array of line values.
    ///   - indices: The array of line cooresponding line indices.
    ///
    /// - Note: The two arrays must be the same size, or this will fail.
    ///
    internal init?(values: [GPIO.Line.Value], at indices: [GPIO.Line.Index]) {
        guard values.count == indices.count else { return nil }
        self = zip(values, indices)
            .reduce(into: [Key: Value]()) { partial, pair in
                let currentIndices = partial[pair.0] ?? []
                partial.updateValue(currentIndices + [pair.1], forKey: pair.0)
            }
    }
}
