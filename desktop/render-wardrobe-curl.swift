import CoreGraphics
import Foundation
import ImageIO

private typealias Point = SIMD2<Float>
private let width = 255
private let height = 258
private let artworkSize = 360
private let columns = 15
private let frameCount = 150
private let spacing = 9
private let gridSize = artworkSize / spacing

private func mix(_ a: Float, _ b: Float, _ amount: Float) -> Float { a + (b - a) * amount }
private func clamp(_ x: Float) -> Float { min(1, max(0, x)) }
private func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}

private func cross(_ a: Point, _ b: Point) -> Float { a.x * b.y - a.y * b.x }

private struct Vertex {
    let source: Point
    let target: Point
}

private struct Rig {
    let cloud: Bool
    let eyes: [Point]
    let neck: Float
    let hem: Float
    let supportsCloudLanding: Bool

    init(file: URL) {
        let name = file.deletingPathExtension().lastPathComponent
        cloud = name.hasPrefix("cloud-")
        let outfit = String(name.dropFirst(cloud ? 6 : 8))
        supportsCloudLanding = cloud && outfit != "classic" && outfit != "halloween"
        let cloudEyes: [String: (Point, Point)] = [
            "christmas": (Point(194, 166), Point(234, 160)),
            "halloween": (Point(189, 166), Point(229, 160)),
            "hoodie": (Point(192, 163), Point(232, 158)),
            "mid-autumn": (Point(194, 161), Point(234, 155)),
            "new-year": (Point(192, 160), Point(233, 154)),
            "pajamas": (Point(193, 160), Point(232, 154)),
            "raincoat": (Point(192, 165), Point(233, 160)),
            "scarf": (Point(191, 162), Point(231, 156)),
        ]
        let dogEyes: [String: Point] = [
            "christmas": Point(176, 114),
            "halloween": Point(172, 114),
            "hoodie": Point(171, 116),
            "mid-autumn": Point(172, 102),
            "new-year": Point(172, 101),
            "pajamas": Point(172, 102),
            "raincoat": Point(172, 115),
            "scarf": Point(171, 103),
        ]
        if cloud {
            let pair = cloudEyes[outfit] ?? (Point(192, 165), Point(232, 159))
            eyes = [pair.0, pair.1]
            neck = 204
            hem = outfit == "pajamas" ? 307 : 301
        } else {
            let eye = dogEyes[outfit] ?? Point(172, 116)
            eyes = [eye]
            neck = 158 + (eye.y - 114) * 0.55
            hem = outfit == "pajamas" ? 282 : 272
        }
    }
}

private struct Pose {
    let rig: Rig
    let lowering: Float
    let tucking: Float
    let closing: Float
    let nod: Float
    let landing: Float

    init(_ time: Float, rig: Rig) {
        self.rig = rig
        lowering = ease(0.13, 0.91, time)
        tucking = ease(0.36, 0.91, time)
        let firstBlink = ease(0.035, 0.15, time) * (1 - ease(0.15, 0.25, time))
        closing = max(firstBlink * 0.86, ease(0.63, 0.93, time))
        nod = ease(0.04, 0.17, time) * (1 - ease(0.17, 0.38, time))
        landing = rig.supportsCloudLanding ? ease(0.38, 0.88, time) : 0
    }

    // Accessories, ears and face stay on the same upper part of the original drawing.
    private func head(_ p: Point, amount: Float) -> Point {
        let center = rig.cloud ? Point(180, 177) : Point(181, 149)
        let offset = p - center
        let angle = (rig.cloud ? 0.25 : 0.669) * amount + 0.045 * nod
        let rotated = Point(offset.x * cos(angle) - offset.y * sin(angle),
                            offset.x * sin(angle) + offset.y * cos(angle))
        let down = rig.cloud ? Float(81) : Float(110)
        return center + rotated + Point(8 * amount, down * amount + 4.5 * nod)
    }

    private func cloudLanding(_ p: Point, collar: Float) -> Point {
        let center = Point(180, 177)
        let angle = 0.23 * lowering + 0.045 * nod
        let shift = Point(35 * lowering, 67 * lowering + 4.5 * nod)
        func rotate(_ point: Point) -> Point {
            let offset = point - center
            return center + shift + Point(offset.x * cos(angle) - offset.y * sin(angle),
                                          offset.x * sin(angle) + offset.y * cos(angle))
        }
        guard p.y > collar else { return rotate(p) }
        let shoulder = rotate(Point(p.x, collar))
        let torso = clamp((p.y - collar) / (rig.hem - collar))
        let side = clamp((p.x - 90) / 184)
        let floor = 316 - 7 * pow(2 * (side - 0.48), 2)
        let hem = max(shoulder.y + 32, mix(rig.hem, floor, lowering))
        let hips = ease(0.06, 0.97, torso)
        let x = mix(rotate(p).x, shoulder.x, ease(0.0, 0.4, torso)) - (52 - 16 * side) * lowering * hips
        let drape = torso - 0.32 * (1 - side) * lowering * torso * (1 - torso)
        let foot = max(0, p.y - rig.hem)
        let y = mix(shoulder.y, hem, drape) + foot * (1 - 1.04 * lowering)
        let near = exp(-pow((p.x - 115) / 36, 2) - pow((p.y - 260) / 33, 2))
        let far = exp(-pow((p.x - 258) / 31, 2) - pow((p.y - 255) / 29, 2))
        let reach = lowering * hips
        let pawDepth = (p.y - 260) * (0.33 * near + 0.29 * far)
        return Point(x + reach * (26 * near - 15 * far), y + reach * (12 * near + 9 * far + pawDepth))
    }

    func vertex(_ p: Point) -> Vertex {
        let collar = rig.neck + (rig.cloud ? 6 : 13) * exp(-pow((p.x - 194) / 45, 2))
        var position = head(p, amount: lowering)
        if p.y > collar {
            let root = head(Point(p.x, collar), amount: lowering)
            let restingRoot = head(Point(p.x, collar), amount: 1)
            let torso = clamp((p.y - collar) / (rig.hem - collar))
            let feet = clamp((p.y - rig.hem) / (328 - rig.hem))
            let fullness = sin(torso * .pi / 2)
            let flank = clamp((p.x - 93) / 172)
            let edgeLift = 12 * pow(abs(flank - 0.44) * 1.8, 2)
            let floor = max(restingRoot.y + 3, 315 - edgeLift)
            let hemY = max(root.y + 3, mix(rig.hem, floor, lowering))
            let feetY = max(hemY + 2, mix(328, 326, lowering))
            let low = mix(root.y, hemY, torso) + feet * (feetY - hemY) + max(0, p.y - 328)
            let shift = (flank - 0.66) * (rig.cloud ? 60 : 49) * fullness + 19 * feet * (0.60 - flank)
            let link = ease(collar, collar + 37, p.y)
            position = Point(
                mix(position.x, root.x + (shift - 9 * fullness) * lowering, link),
                low
            )
        }
        // The haunches sit up behind the lowered head. Let the coat follow that
        // curve and settle around a rounded belly instead of flattening it.
        let rear = 1 - ease(132, 204, p.x)
        let back = ease(rig.neck - (rig.cloud ? 102 : 75), rig.neck + 12, p.y) *
            (1 - ease(rig.neck + 21, rig.hem, p.y))
        position.y -= (rig.cloud ? 56 : 32) * rear * back * lowering
        if landing > 0 { position += (cloudLanding(p, collar: collar) - position) * landing }
        // Same 146-point image and placement as BuddyView's standing wardrobe sprite.
        return Vertex(source: p, target: Point(18, 1.5) + position * (219.0 / 360.0))
    }
}

private struct Artwork {
    let bytes: [UInt8]
    let rig: Rig

    init(url: URL) throws {
        rig = Rig(file: url)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == artworkSize, image.height == artworkSize else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var result = [UInt8](repeating: 0, count: artworkSize * artworkSize * 4)
        result.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: artworkSize, height: artworkSize,
                                    bitsPerComponent: 8, bytesPerRow: artworkSize * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: artworkSize, height: artworkSize))
        }
        bytes = result
    }

    func eyelid(_ closing: Float) -> [UInt8] {
        guard closing > 0 else { return bytes }
        var texture = bytes
        let radiusX = rig.cloud ? 10 : 14
        let radiusY = rig.cloud ? 8 : 11
        for eye in rig.eyes {
            let cx = Int(eye.x), cy = Int(eye.y)
            for dy in -radiusY...radiusY {
                for dx in -radiusX...radiusX {
                    let x = cx + dx, y = cy + dy
                    let p = Point(Float(dx), Float(dy))
                    let distance = sqrt(pow(p.x / Float(radiusX), 2) + pow(p.y / Float(radiusY), 2))
                    let mask = (1 - ease(0.62, 1, distance)) * ease(0, 0.52, closing)
                    let width = rig.cloud ? mix(3.0, 5.9, closing) : mix(4.3, 8.0, closing)
                    let curve = 2.3 - pow(p.x / width, 2) * 3.2
                    let edge = clamp(1 - abs(p.x) / width)
                    let vertical = (p.y - curve * closing) / mix(rig.cloud ? 3.6 : 6.0, 0.9, closing)
                    let ink = clamp(1.7 - sqrt(pow(p.x / width, 2) + vertical * vertical) * 1.6)
                        * ease(0, 0.2, edge)
                    let offset = (y * artworkSize + x) * 4
                    let left = (y * artworkSize + cx - radiusX - 1) * 4
                    let right = (y * artworkSize + cx + radiusX + 1) * 4
                    for channel in 0..<3 {
                        let between = Float(dx + radiusX + 1) / Float(2 * radiusX + 2)
                        let skin = mix(Float(bytes[left + channel]), Float(bytes[right + channel]), between)
                        let inkColor = rig.cloud ? Float([72, 54, 55][channel]) : 29 + Float(channel) * 1.5
                        let closed = mix(skin, inkColor, ink * 0.94)
                        texture[offset + channel] = UInt8(mix(Float(bytes[offset + channel]), closed, mask).rounded())
                    }
                }
            }
        }
        return texture
    }
}

private func rasterize(
    _ a: Vertex, _ b: Vertex, _ c: Vertex,
    texture: [UInt8], tucked: Float, hem: Float, protectCloth: Bool, frame: inout [UInt8]
) {
    let v = b.target - a.target, w = c.target - a.target
    let det = cross(v, w)
    guard (protectCloth ? det : abs(det)) > 0.00001 else { return }
    let left = max(0, Int(floor(min(a.target.x, b.target.x, c.target.x))))
    let right = min(width - 1, Int(ceil(max(a.target.x, b.target.x, c.target.x))))
    let top = max(0, Int(floor(min(a.target.y, b.target.y, c.target.y))))
    let bottom = min(height - 1, Int(ceil(max(a.target.y, b.target.y, c.target.y))))
    guard left <= right && top <= bottom else { return }
    for y in top...bottom {
        for x in left...right {
            let p = Point(Float(x) + 0.5, Float(y) + 0.5) - a.target
            let beta = cross(p, w) / det, gamma = cross(v, p) / det
            let alpha = 1 - beta - gamma
            guard min(alpha, beta, gamma) >= -0.00002 else { continue }
            let source = a.source * alpha + b.source * beta + c.source * gamma - Point(repeating: 0.5)
            let sx = min(Float(artworkSize - 1), max(0, source.x))
            let sy = min(Float(artworkSize - 1), max(0, source.y))
            let x0 = Int(sx), y0 = Int(sy)
            let x1 = min(x0 + 1, artworkSize - 1), y1 = min(y0 + 1, artworkSize - 1)
            let fx = sx - Float(x0), fy = sy - Float(y0)
            let i00 = (y0 * artworkSize + x0) * 4, i10 = (y0 * artworkSize + x1) * 4
            let i01 = (y1 * artworkSize + x0) * 4, i11 = (y1 * artworkSize + x1) * 4
            let hidden = 1 - tucked * ease(hem - 2, hem + 14, sy)
            let output = (y * width + x) * 4
            if protectCloth {
                let upper = mix(Float(texture[i00 + 3]), Float(texture[i10 + 3]), fx)
                let lower = mix(Float(texture[i01 + 3]), Float(texture[i11 + 3]), fx)
                guard mix(upper, lower, fy) * hidden > Float(frame[output + 3]) else { continue }
            }
            for channel in 0..<4 {
                let upper = mix(Float(texture[i00 + channel]), Float(texture[i10 + channel]), fx)
                let lower = mix(Float(texture[i01 + channel]), Float(texture[i11 + channel]), fx)
                frame[output + channel] = UInt8((mix(upper, lower, fy) * hidden).rounded())
            }
        }
    }
}

private func sealClothGaps(_ frame: inout [UInt8], landing: Float) {
    let strength = ease(0.33, 0.82, landing)
    guard strength > 0 else { return }
    let original = frame
    let directions = [1, width - 1, width, width + 1].map { $0 * 4 }
    for y in 153..<209 {
        for x in 48..<208 {
            let pixel = (y * width + x) * 4
            guard original[pixel + 3] < 153 else { continue }
            for step in directions {
                let a = pixel - step, b = pixel + step
                guard original[a + 3] > 171, original[b + 3] > 171 else { continue }
                // Only seal a raster gap with painted fabric on both sides.
                for channel in 0..<4 {
                    let fabric = (Float(original[a + channel]) + Float(original[b + channel])) * 0.5
                    frame[pixel + channel] = UInt8(mix(Float(original[pixel + channel]), fabric, strength).rounded())
                }
                break
            }
        }
    }
}

private func render(_ time: Float, artwork: Artwork) -> [UInt8] {
    let pose = Pose(time, rig: artwork.rig)
    let texture = artwork.eyelid(pose.closing)
    let line = gridSize + 1
    let grid = (0..<(line * line)).map {
        pose.vertex(Point(Float($0 % line * spacing), Float($0 / line * spacing)))
    }
    var frame = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<gridSize {
        for x in 0..<gridSize {
            let i = y * line + x
            rasterize(grid[i], grid[i + 1], grid[i + line], texture: texture,
                      tucked: pose.tucking, hem: artwork.rig.hem, protectCloth: pose.landing > 0, frame: &frame)
            rasterize(grid[i + 1], grid[i + line + 1], grid[i + line], texture: texture,
                      tucked: pose.tucking, hem: artwork.rig.hem, protectCloth: pose.landing > 0, frame: &frame)
        }
    }
    sealClothGaps(&frame, landing: pose.landing)
    return frame
}

private func writeAtlas(artwork: Artwork, to url: URL, preview: Bool) throws {
    let times: [Float] = preview ? [0, 0.12, 0.27, 0.41, 0.55, 0.69, 0.83, 1] : (0..<frameCount).map { Float($0) / Float(frameCount - 1) }
    let atlasColumns = preview ? times.count : columns
    let atlasWidth = atlasColumns * width
    let atlasHeight = times.count / atlasColumns * height
    var pixels = [UInt8](repeating: 0, count: atlasWidth * atlasHeight * 4)
    for (index, time) in times.enumerated() {
        let frame = render(time, artwork: artwork)
        for row in 0..<height {
            let begin = ((index / atlasColumns * height + row) * atlasWidth + index % atlasColumns * width) * 4
            pixels[begin..<(begin + width * 4)] = frame[(row * width * 4)..<((row + 1) * width * 4)]
        }
    }
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    let image = CGImage(width: atlasWidth, height: atlasHeight, bitsPerComponent: 8, bitsPerPixel: 32,
                        bytesPerRow: atlasWidth * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    guard let writer = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else { throw CocoaError(.fileWriteUnknown) }
}

guard CommandLine.arguments.count == 3 else {
    fatalError("Usage: render-wardrobe-curl <wardrobe.webp> <atlas.png>")
}
let preview = ProcessInfo.processInfo.environment["AURORA_SLEEP_PREVIEW"] == "1"
try writeAtlas(artwork: Artwork(url: URL(fileURLWithPath: CommandLine.arguments[1])),
               to: URL(fileURLWithPath: CommandLine.arguments[2]), preview: preview)
