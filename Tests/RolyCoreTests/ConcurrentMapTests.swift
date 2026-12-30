// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import RolyCore

struct ConcurrentMapTests {
    @Test func keepsTheOrder() async {
        let numbers = Array(0..<200)
        // The first ones take the longest.
        let doubled = await numbers.concurrentMap { number in
            usleep(UInt32(number < 8 ? 5_000 : 10))
            return number * 2
        }
        #expect(doubled == numbers.map { $0 * 2 })
        #expect(await [Int]().concurrentMap { $0 }.isEmpty)
    }

    @Test func aCancelledSearchGivesNothing() async {
        let search = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await Array(0..<50).concurrentMap { $0 }
        }
        #expect(await search.value.isEmpty)
    }
}
