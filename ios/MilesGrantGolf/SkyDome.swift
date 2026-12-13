import UIKit
import simd

/// The 3D course's sky: a cube map (so it turns with the camera, unlike a flat picture) with a blue gradient that
/// fades to the haze colour at the horizon, and soft fair-weather clouds. Built once per launch, 6 x 256 px (1.5 MB).
enum SkyDome {
    nonisolated(unsafe) static let faces: [UIImage] = (0..<6).map(face)

    static let zenith = SIMD3<Double>(0.27, 0.52, 0.85)
    static let horizon = SIMD3<Double>(0.80, 0.88, 0.94)
    /// The same colour as the scene's distance fog, so far ground melts into the sky.
    static let haze = SIMD3<Double>(0.84, 0.90, 0.93)

    private static let size = 256

    /// Faces in SceneKit's order: +X, -X, +Y, -Y, +Z, -Z.
    private static func direction(_ face: Int, _ u: Double, _ v: Double) -> SIMD3<Double> {
        switch face {
        case 0: return SIMD3(1, -v, -u)
        case 1: return SIMD3(-1, -v, u)
        case 2: return SIMD3(u, 1, v)
        case 3: return SIMD3(u, -1, -v)
        case 4: return SIMD3(u, -v, 1)
        default: return SIMD3(-u, -v, -1)
        }
    }

    private static func face(_ f: Int) -> UIImage {
        let n = size
        var px = [UInt8](repeating: 255, count: n * n * 4)
        for y in 0..<n {
            for x in 0..<n {
                let u = 2 * (Double(x) + 0.5) / Double(n) - 1, v = 2 * (Double(y) + 0.5) / Double(n) - 1
                let d = simd_normalize(direction(f, u, v))
                let c = color(d)
                let i = (y * n + x) * 4
                px[i] = UInt8(max(0, min(255, c.x * 255)))
                px[i + 1] = UInt8(max(0, min(255, c.y * 255)))
                px[i + 2] = UInt8(max(0, min(255, c.z * 255)))
            }
        }
        let data = Data(px)
        let provider = CGDataProvider(data: data as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }

    static func color(_ d: SIMD3<Double>) -> SIMD3<Double> {
        let up = d.y
        guard up > 0 else { return haze }
        // Blue overhead, paler toward the horizon, haze right at it.
        let t = pow(min(1, up / 0.55), 0.7)
        var sky = simd_mix(horizon, zenith, SIMD3(repeating: t))
        sky = simd_mix(haze, sky, SIMD3(repeating: smooth(0, 0.08, up)))
        // Clouds on a flat layer overhead, thinning toward the horizon (where they would bunch up).
        let k = 0.9 / max(up, 0.06)
        let p = SIMD2(d.x * k, d.z * k)
        let density = fbm(p * 1.3 + SIMD2(3.7, 1.9))
        let cover = smooth(0.52, 0.78, density) * smooth(0.03, 0.22, up)
        let shade = 0.93 - 0.12 * smooth(0.7, 0.95, density)   // a touch of grey under the thickest
        let cloud = SIMD3<Double>(repeating: shade) + SIMD3(0.02, 0.02, 0.04)
        return simd_mix(sky, cloud, SIMD3(repeating: cover * 0.9))
    }

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t)
    }

    private static func hash(_ i: Int, _ j: Int) -> Double {
        var h = UInt32(truncatingIfNeeded: i &* 374_761_393 &+ j &* 668_265_263)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double(h ^ (h >> 16)) / Double(UInt32.max)
    }

    private static func noise(_ p: SIMD2<Double>) -> Double {
        let i = Int(floor(p.x)), j = Int(floor(p.y))
        let fx = p.x - floor(p.x), fy = p.y - floor(p.y)
        let ux = fx * fx * (3 - 2 * fx), uy = fy * fy * (3 - 2 * fy)
        let a = hash(i, j), b = hash(i + 1, j), c = hash(i, j + 1), e = hash(i + 1, j + 1)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + e) * ux * uy
    }

    private static func fbm(_ p: SIMD2<Double>) -> Double {
        var sum = 0.0, amp = 0.5, q = p
        for _ in 0..<5 { sum += amp * noise(q); q = q * 2.03 + SIMD2(1.7, 9.2); amp *= 0.5 }
        return sum
    }
}
