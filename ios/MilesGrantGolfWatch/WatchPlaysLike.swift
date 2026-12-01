import Foundation
import Observation
import MGGKit

/// The 1 m LiDAR ground (`terrain.mggt`, the same 0.9 MB file as the iPhone's, linked into the Watch app),
/// decoded once off the main thread for the plays-like slope. About 3.8 MB in memory.
@MainActor
@Observable
final class WatchTerrain {
    static let shared = WatchTerrain()
    private(set) var grid: TerrainGrid?
    private var loading = false

    func load() async {
        guard grid == nil, !loading else { return }
        loading = true
        grid = await Task.detached(priority: .utility) { TerrainGrid.bundledFine() }.value
    }
}

extension WatchModel {
    /// "Plays like" to the middle (or today's pin) from where you are, or from the tee off the course:
    /// slope from the LiDAR ground, wind and temperature from the Watch's own Open-Meteo fetch.
    var playsLike: PlaysLike? {
        let spot = here.flatMap { Course.isOnCourse($0) ? $0 : nil } ?? hole.tee(tee).coordinate
        return PlaysLike.compute(from: spot, to: hole.green, terrain: WatchTerrain.shared.grid, wind: wind)
    }
}
