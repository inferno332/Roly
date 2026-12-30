// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension Array where Element: Sendable {
    /// The results of `work` in the order of the elements, with a few of them worked on at once.
    /// Empty when the search was cancelled, so half a list is never taken for a whole one.
    func concurrentMap<Value: Sendable>(_ work: @escaping @Sendable (Element) -> Value) async -> [Value] {
        // As `FileSize.measure`: more than four wait for the same disk.
        let limit = Swift.max(1, Swift.min(4, ProcessInfo.processInfo.activeProcessorCount / 2))
        var values = [Value?](repeating: nil, count: count)
        await withTaskGroup(of: (Int, Value).self) { group in
            var waiting = indices[...]
            for index in waiting.prefix(limit) { group.addTask { (index, work(self[index])) } }
            waiting = waiting.dropFirst(limit)
            while let (index, value) = await group.next() {
                values[index] = value
                if !Task.isCancelled, let next = waiting.popFirst() { group.addTask { (next, work(self[next])) } }
            }
        }
        return Task.isCancelled ? [] : values.compactMap(\.self)
    }
}
