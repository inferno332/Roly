// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import RolyCore

/// What maintenance can find that the user may remove. Nothing starts selected.
@MainActor @Observable
final class MaintenanceFindsModel {
    private(set) var savedStates: [MaintenanceFind]?
    private(set) var preferences: [MaintenanceFind]?
    private(set) var images: [MountedImage]?
    private(set) var isScanning = false
    private(set) var isWorking = false
    private(set) var result: RemovalResult?
    private(set) var imageErrors: [String] = []
    var chosenFiles: Set<MaintenanceFind.ID> = []
    var chosenImages: Set<MountedImage.ID> = []

    /// Files that moved, for when they are put back.
    @ObservationIgnored private var moved: Set<String> = []
    /// Asked for while a search ran, which may have looked there before.
    @ObservationIgnored private var needsSearch = false
    @ObservationIgnored private let library: URL
    @ObservationIgnored private let runner: DiskImages.Runner

    init(library: URL = .homeDirectory.appending(path: "Library"),
         runner: @escaping DiskImages.Runner = { try await CommandRunner.run($0, $1) }) {
        // What moved is known by its real path.
        self.library = PathGuard.canonical(library.path).map { URL(filePath: $0) } ?? library
        self.runner = runner
    }

    var chosen: [MaintenanceFind] { ((savedStates ?? []) + (preferences ?? [])).filter { chosenFiles.contains($0.id) } }
    /// The search ran and every group came back empty.
    var foundNothing: Bool {
        !isScanning && imageErrors.isEmpty && savedStates?.isEmpty == true && preferences?.isEmpty == true && images?.isEmpty == true
    }
    var chosenSize: Int64 { chosen.reduce(0) { $0 + $1.size } }

    func scan() async {
        needsSearch = true
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        while needsSearch {
            needsSearch = false
            await search()
        }
    }

    private func search() async {
        let found = await Task.detached { [library] in
            (MaintenanceFinds.staleSavedStates(library: library), MaintenanceFinds.brokenPreferences(library: library))
        }.value
        (savedStates, preferences) = found
        chosenFiles = []
        imageErrors = []
        await scanImages()
    }

    func trash(using history: HistoryStore) async {
        let moving = chosen
        guard !moving.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let title = String(localized: "\(moving.count) items from Maintenance")
        let outcome = await OperationGate.shared.run(title) {
            await history.remove(moving.map(\.request), title: title) {
                // An app may have opened after the files were chosen.
                OpenApps.running().owner(of: $0)?.name
            }
        }
        guard let outcome else { return }
        result = outcome
        let gone = Set(outcome.moved.map(\.original.path))
        savedStates?.removeAll { gone.contains($0.path) }
        preferences?.removeAll { gone.contains($0.path) }
        chosenFiles.subtract(gone)
        moved.formUnion(gone)
    }

    /// Searches again when something found here was put back.
    func relist(_ restored: Set<String>) async {
        if result?.isUndone(by: restored) == true { result = nil }
        guard !moved.isDisjoint(with: restored) else { return }
        moved.subtract(restored)
        await scan()
    }

    func eject() async {
        isWorking = true
        defer { isWorking = false }
        imageErrors = []
        for image in images ?? [] where chosenImages.contains(image.id) {
            do { try await DiskImages.eject(image, using: runner) } catch { imageErrors.append("\(image.name): \(error.localizedDescription)") }
        }
        await scanImages()
    }

    func dismissResult() { result = nil }

    /// Forgets the ticks: a number such as `/dev/disk4` goes to another image once the first is ejected.
    private func scanImages() async {
        defer { chosenImages = [] }
        do {
            images = try await DiskImages.idle(using: runner)
        } catch {
            images = []
            imageErrors.append(error.localizedDescription)
        }
    }
}
