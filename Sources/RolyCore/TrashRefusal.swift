// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Tells before the user confirms whether the Trash would refuse an item.
public enum TrashRefusal {
    public static func reason(
        for path: String, pathGuard: PathGuard = PathGuard(), protected: [String] = ProtectedPaths().load()
    ) -> PathRejection? {
        do {
            _ = try pathGuard.check(path, for: .userFile, protected: ProtectedPaths.withTargets(protected))
            return nil
        } catch {
            return error as? PathRejection
        }
    }

    /// Those of `paths` that the Trash would take. Asks on all cores, because a folder can hold thousands of items
    /// and the page waits for the answer.
    public static func movable(
        _ paths: [String], pathGuard: PathGuard = PathGuard(), protected: [String] = ProtectedPaths().load()
    ) -> Set<String> {
        let protected = ProtectedPaths.withTargets(protected)
        var isMovable = [Bool](repeating: false, count: paths.count)
        isMovable.withUnsafeMutableBufferPointer { answers in
            // Each turn writes its own place.
            nonisolated(unsafe) let answers = answers
            DispatchQueue.concurrentPerform(iterations: paths.count) { index in
                answers[index] = (try? pathGuard.check(paths[index], for: .userFile, protected: protected)) != nil
            }
        }
        return Set(zip(paths, isMovable).lazy.filter(\.1).map(\.0))
    }
}
