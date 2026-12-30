// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Bounded, thread-safe rasterized icon cache. Icons are fetched from `NSWorkspace` and rasterized
/// into concrete 64×64 `@2x` `CGImage`s strictly off the main thread so SwiftUI never triggers
/// synchronous `IconServices` XPC (`NSISIconImageRepGetCGImage`) during layout or scrolling.
final class AppIconStore: @unchecked Sendable {
    static let shared = AppIconStore()
    private let cache: NSCache<NSString, CGImage> = {
        let store = NSCache<NSString, CGImage>()
        store.countLimit = 320
        return store
    }()
    private let lock = NSLock()
    private var inflight: [String: Task<CGImage?, Never>] = [:]
    /// macOS registers an app that is new to it before it gives the icon, and sometimes never answers. Each such question
    /// keeps its thread. On the threads of Swift's tasks, of which there is one for each core, a few would stop the whole app.
    private let questions: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = AppIconStore.places
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private static let places = 4, mostPlaces = 16
    /// An icon takes some milliseconds. A question that takes longer than this is stuck, and gives its place to another one.
    private let patience: TimeInterval
    /// The questions that are not answered yet and not stuck.
    private var asked: Set<String> = []
    private var stuck = 0 { didSet { questions.maxConcurrentOperationCount = min(Self.places + stuck, Self.mostPlaces) } }
    private let read: @Sendable (String) -> CGImage?

    init(patience: TimeInterval = 5, read: @escaping @Sendable (String) -> CGImage? = AppIconStore.finderIcon) {
        (self.patience, self.read) = (patience, read)
    }

    private static func finderIcon(_ path: String) -> CGImage? {
        var rect = NSRect(x: 0, y: 0, width: 64, height: 64)
        return NSWorkspace.shared.icon(forFile: path).cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    /// Fast lock-free synchronous lookup; returns `nil` on cold miss without blocking the main thread.
    func cached(forPath path: String) -> CGImage? {
        cache.object(forKey: path as NSString)
    }

    /// Loads and rasterizes the Finder icon off the main thread, deduplicating concurrent requests.
    func load(forPath path: String) async -> CGImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        let task: Task<CGImage?, Never> = lock.withLock {
            if let existing = inflight[path] { return existing }
            let created = Task.detached(priority: .userInitiated) { [self] in
                await withCheckedContinuation { (answer: CheckedContinuation<CGImage?, Never>) in
                    questions.addOperation { [self] in
                        let icon = ask(path)
                        if let icon { cache.setObject(icon, forKey: path as NSString) }
                        answer.resume(returning: icon)
                    }
                }
            }
            inflight[path] = created
            return created
        }
        let result = await task.value
        lock.withLock { _ = inflight.removeValue(forKey: path) }
        return result
    }

    private func ask(_ path: String) -> CGImage? {
        lock.withLock { _ = asked.insert(path) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + patience) { [self] in
            lock.withLock { if asked.remove(path) != nil { stuck += 1 } }
        }
        let icon = read(path)
        lock.withLock { if asked.remove(path) == nil { stuck -= 1 } }
        return icon
    }

    /// Pre-warms concrete icons in bounded background concurrency so scrolling feels instant.
    func prewarm(_ paths: [String]) {
        var unique: [String] = []
        var seen: Set<String> = []
        for path in paths where seen.insert(path).inserted {
            if cache.object(forKey: path as NSString) == nil { unique.append(path) }
        }
        guard !unique.isEmpty else { return }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                let limit = 6
                var next = 0
                for _ in 0..<min(limit, unique.count) {
                    let path = unique[next]; next += 1
                    group.addTask { _ = await self.load(forPath: path) }
                }
                while await group.next() != nil, next < unique.count {
                    let path = unique[next]; next += 1
                    group.addTask { _ = await self.load(forPath: path) }
                }
            }
        }
    }
}

/// A file's Finder icon loaded and rasterized off the main thread, or a symbol fallback.
struct AppIcon: View {
    let url: URL?
    let fallback: String
    var size: CGFloat = 32
    @State private var loaded: (path: String, image: CGImage)?

    var body: some View {
        let path = url?.path
        let image = path.flatMap { p in
            (loaded?.path == p ? loaded?.image : nil) ?? AppIconStore.shared.cached(forPath: p)
        }
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable()
            } else {
                Image(systemName: fallback).font(.system(size: size * 0.7)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: path) {
            guard let path else { return }
            if let hit = AppIconStore.shared.cached(forPath: path) {
                if loaded?.path != path { loaded = (path, hit) }
                return
            }
            if let cg = await AppIconStore.shared.load(forPath: path), !Task.isCancelled {
                loaded = (path, cg)
            }
        }
    }
}
