import AppKit
import Metal
import SceneKit
import simd

typealias Point = SIMD2<Float>
typealias V = SIMD3<Float>

let width = 255, height = 258, columns = 15, rows = 10
let outfit = ProcessInfo.processInfo.environment["AURORA_SLEEP_OUTFIT"] ?? "classic"
let isCloud = ProcessInfo.processInfo.environment["AURORA_SLEEP_CHARACTER"] == "cloud"

func vector(_ p: V) -> SCNVector3 { SCNVector3(p.x, p.y, p.z) }
func clamp(_ x: Float) -> Float { min(1, max(0, x)) }
func ease(_ start: Float, _ end: Float, _ x: Float) -> Float {
    let t = clamp((x - start) / (end - start))
    return t * t * (3 - 2 * t)
}
func interpolate(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func interpolate(_ a: Point, _ b: Point, _ t: Float) -> Point { a + (b - a) * t }
func interpolate(_ a: V, _ b: V, _ t: Float) -> V { a + (b - a) * t }
func stage(_ p: Point, depth: Float) -> V { V(p.x - Float(width) / 2, Float(height) / 2 - p.y, depth) }

func material(red: CGFloat, green: CGFloat, blue: CGFloat, sheen: CGFloat = 0) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = sheen > 0 ? .blinn : .lambert
    material.diffuse.contents = NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    material.ambient.contents = NSColor.white
    material.specular.contents = NSColor(srgbRed: sheen, green: sheen, blue: sheen, alpha: 1)
    material.shininess = 0.093
    return material
}

func material(gray: CGFloat, sheen: CGFloat = 0) -> SCNMaterial {
    material(red: gray, green: gray, blue: gray, sheen: sheen)
}

func material(_ hex: UInt32, sheen: CGFloat = 0) -> SCNMaterial {
    material(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
             blue: CGFloat(hex & 255) / 255, sheen: sheen)
}

let white = isCloud ? material(0xead7c8) : material(gray: 0.975)
let tailMaterial = material(gray: 0.925)
let rubber = isCloud ? material(0x5b4755, sheen: 0.15) : material(gray: 0.075, sheen: 0.25)
let noseMaterial = material(gray: 0.10, sheen: 0.36)
let mouthMaterial = material(gray: 0.145)

func ball(_ root: SCNNode, material: SCNMaterial) -> SCNNode {
    let sphere = SCNSphere(radius: 1)
    sphere.segmentCount = 40
    sphere.firstMaterial = material
    let node = SCNNode(geometry: sphere)
    root.addChildNode(node)
    return node
}

// The outline is sculpted from the approved three-quarter view. Each point
// belongs to the same spot on the mesh in standing and resting poses.
let dogProfiles: [(standing: Point, curled: Point)] = [
    (Point(82,134), Point(71,166)),
    (Point(86,109), Point(75,148)),
    (Point(87,82), Point(88,134)),
    (Point(90,63), Point(106,125)),
    (Point(94,49), Point(115,123)),
    (Point(102,40), Point(125,109)),
    (Point(108,39), Point(132,106)),
    (Point(115,44), Point(138,111)),
    (Point(123,56), Point(145,124)),
    (Point(130,64), Point(151,134)),
    (Point(139,51), Point(161,123)),
    (Point(147,45), Point(170,116)),
    (Point(153,48), Point(176,118)),
    (Point(157,59), Point(179,127)),
    (Point(161,74), Point(182,145)),
    (Point(166,85), Point(183.8,165)),
    (Point(171,96), Point(187,177)),
    (Point(166,113), Point(186.1,187)),
    (Point(164,136), Point(180.5,196)),
    (Point(161,159), Point(167,202)),
    (Point(149,173), Point(150,206)),
    (Point(124,178), Point(127,207)),
    (Point(102,176), Point(101,205)),
    (Point(88,167), Point(85,201)),
    (Point(82,153), Point(76,191)),
    (Point(81,143), Point(71,178))
]

let cloudProfiles: [(standing: Point, curled: Point)] = [
    (Point(84,134), Point(76,172)), (Point(73,120), Point(65,162)), (Point(64,105), Point(62,148)),
    (Point(62,90), Point(69,137)), (Point(69,78), Point(82,130)), (Point(85,73), Point(96,130)),
    (Point(100,69), Point(109,115)), (Point(108,50), Point(123,104)), (Point(122,41), Point(139,103)),
    (Point(139,42), Point(152,110)), (Point(152,52), Point(163,124)), (Point(161,69), Point(176,127)),
    (Point(175,69), Point(191,132)), (Point(187,78), Point(199,143)), (Point(193,92), Point(201,155)),
    (Point(190,107), Point(198,166)), (Point(179,122), Point(190,174)), (Point(163,134), Point(188,187)),
    (Point(167,152), Point(174,198)), (Point(168,173), Point(150,204)), (Point(157,186), Point(122,207)),
    (Point(130,192), Point(98,205)), (Point(103,189), Point(80,201)), (Point(86,180), Point(67,193)),
    (Point(81,162), Point(66,181)), (Point(85,147), Point(71,176)),
]

let profiles = isCloud ? cloudProfiles : dogProfiles

func spline(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ t: Float) -> Point {
    let start = (c - a) * 0.5
    let end = (d - b) * 0.5
    let t2 = t * t, t3 = t2 * t
    return b * (2*t3 - 3*t2 + 1) + start * (t3 - 2*t2 + t)
        + c * (-2*t3 + 3*t2) + end * (t3 - t2)
}

func cross2D(_ a: Point, _ b: Point) -> Float { a.x * b.y - a.y * b.x }

struct VolumeLobe {
    let center: Point
    let spread: Point
    let offset: Float
    let thickness: Float

    func weight(at p: Point) -> Float {
        exp(-simd_length_squared((p - center) / spread))
    }

    func depth(at p: Point, fraction: Float) -> Float {
        (offset + thickness * fraction) * weight(at: p)
    }

    func slope(at p: Point, fraction: Float) -> Point {
        let gradient = -2 * (p - center) / (spread * spread)
        return gradient * depth(at: p, fraction: fraction)
    }
}

struct BodyPose {
    static let subdivisions = 5
    let outline: [Point]
    let center: Point
    let curl: Float
    let settle: Float
    let nearEar: VolumeLobe
    let farEar: VolumeLobe
    let back: VolumeLobe

    init(curl: Float, yawn: Float, settle: Float) {
        self.curl = curl
        self.settle = settle
        let lift = Point(yawn * 3.8, settle - yawn * 7)
        nearEar = VolumeLobe(center: interpolate(Point(105,54), Point(132,124), curl) + lift,
                            spread: Point(15,24), offset: interpolate(Float(13), 23, curl), thickness: 8)
        farEar = VolumeLobe(center: interpolate(Point(149,58), Point(172,127), curl) + lift,
                            spread: Point(14,21), offset: interpolate(Float(-11), -17, curl), thickness: 10)
        back = VolumeLobe(center: interpolate(Point(106,125), Point(105,157), curl) + Point(0, settle),
                          spread: Point(34,39), offset: 0, thickness: interpolate(Float(9), 19, curl))
        center = interpolate(Point(123,113), Point(132,169), curl) + Point(0, settle)
        let controls = profiles.map { knot in
            var p = interpolate(knot.standing, knot.curled, curl)
            let head = 1 - ease(57, 145, knot.standing.y)
            p.x += head * yawn * 3.8
            p.y += settle - head * yawn * 8.3
            return p
        }
        let count = controls.count
        outline = (0..<(count * Self.subdivisions)).map { i in
            let j = i / Self.subdivisions
            return spline(controls[(j + count - 1) % count], controls[j], controls[(j + 1) % count], controls[(j + 2) % count],
                          Float(i % Self.subdivisions) / Float(Self.subdivisions))
        }
    }

    func depth(at p: Point, fraction: Float) -> Float {
        let top = interpolate(Float(44), 105, curl) + settle
        let bottom = interpolate(Float(178), 207, curl) + settle
        let height = clamp((p.y - top) / (bottom - top))
        let rounded = interpolate(Float(20), 53 + 4 * curl, ease(0.06, 0.49, height))
        let muzzle = interpolate(Point(159,100), Point(176,178), curl)
        let muzzleOffset = (p - muzzle) / Point(14,16)
        let cheek = 7 * exp(-simd_length_squared(muzzleOffset))
        let base = fraction * (rounded + cheek) * (fraction >= 0 ? 1 : 0.86)
        return base + back.depth(at: p, fraction: fraction)
            + nearEar.depth(at: p, fraction: fraction) + farEar.depth(at: p, fraction: fraction)
    }

    func surfaceNormal(at p: Point, fraction: Float) -> V {
        let bulkCenter = interpolate(Point(123,115), Point(133,161), curl)
        let bulkSize = interpolate(Point(45,72), Point(54,48), curl)
        let bulk = (p - bulkCenter) / bulkSize
        let depth = fraction * 1.06
        let earSlope = nearEar.slope(at: p, fraction: fraction) + farEar.slope(at: p, fraction: fraction)
        let slope = earSlope + back.slope(at: p, fraction: fraction) * 0.54
        let relief = slope * (0.58 * max(0.20, abs(depth)))
        return simd_normalize(V(bulk.x - relief.x, -bulk.y + relief.y, depth))
    }

    // Contact and ear occlusion are kept local so the lit coat still reads as white.
    func coatTone(at p: Point) -> SIMD4<Float> {
        let bottom = interpolate(Float(178), 207, curl) + settle
        let contact = 0.29 * ease(bottom - 13, bottom + 1, p.y) * (0.14 + 0.86 * curl)
        let root = nearEar.center + Point(-8,10)
        let earRoot = (p - root) / Point(12,17)
        let behind = (p - farEar.center + Point(9,-5)) / Point(12,16)
        let occlusion = 0.090 * exp(-simd_length_squared(earRoot))
            + 0.080 * exp(-simd_length_squared(behind))
        let tone = pow(1 - contact - occlusion, 2)
        return SIMD4(tone, tone, tone, 1)
    }

    func frontDepth(at point: Point, front: Bool = true) -> Float {
        let ray = point - center
        guard simd_length_squared(ray) > 0.001 else { return depth(at: point, fraction: front ? 1 : -1) }
        var edgeRatio = Float.infinity
        for i in outline.indices {
            let a = outline[i] - center
            let edge = outline[(i + 1) % outline.count] - outline[i]
            let denominator = cross2D(ray, edge)
            guard abs(denominator) > 0.0001 else { continue }
            let along = cross2D(a, ray) / denominator
            let ratio = cross2D(a, edge) / denominator
            if (0...1).contains(along), ratio > 0 { edgeRatio = min(edgeRatio, ratio) }
        }
        let fraction = sqrt(max(0.0, 1 - 1 / (edgeRatio * edgeRatio)))
        return depth(at: point, fraction: front ? fraction : -fraction)
    }
}

struct BodySurface {
    private static let rings = 38
    private let faces: SCNGeometryElement

    init(segments: Int) {
        var indices: [UInt16] = []
        for ring in 0..<Self.rings {
            for step in 0..<segments {
                let a = UInt16(ring * segments + step)
                let b = UInt16(ring * segments + (step + 1) % segments)
                let stride = UInt16(segments)
                indices.append(contentsOf: [a,b,a + stride,b,b + stride,a + stride])
            }
        }
        let data = indices.withUnsafeBytes { Data($0) }
        faces = SCNGeometryElement(data: data, primitiveType: .triangles,
                                   primitiveCount: indices.count / 3, bytesPerIndex: 2)
    }

    func geometry(at pose: BodyPose) -> SCNGeometry {
        let count = pose.outline.count
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = []
        var tones: [SIMD4<Float>] = []
        vertices.reserveCapacity((Self.rings + 1) * count)
        tones.reserveCapacity(vertices.capacity)
        normals.reserveCapacity(vertices.capacity)
        for ring in 0...Self.rings {
            let angle = interpolate(Float(0.0003), Float.pi - 0.0003, Float(ring) / Float(Self.rings))
            let spread = sin(angle)
            let side = cos(angle)
            for edge in pose.outline {
                let p = interpolate(pose.center, edge, spread)
                let depth = pose.depth(at: p, fraction: side)
                vertices.append(vector(stage(p, depth: depth)))
                normals.append(vector(pose.surfaceNormal(at: p, fraction: side)))
                tones.append(pose.coatTone(at: p))
            }
        }
        let tint = tones.withUnsafeBytes { Data($0) }
        let colorSource = SCNGeometrySource(data: tint, semantic: .color, vectorCount: tones.count, usesFloatComponents: true,
                                            componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals), colorSource],
                                   elements: [faces])
        geometry.firstMaterial = white
        return geometry
    }
}

final class Eye {
    private let node = SCNNode()
    init(_ root: SCNNode) {
        root.addChildNode(node)
    }

    func place(at center: Point, closing: Float, on coat: BodyPose) {
        let radius = interpolate(Float(3.25), 7.75, closing)
        let thickness = interpolate(Float(3.65), 1.52, closing)
        let bend: Float = 3.0 * closing
        let segments = 38, rings = 15
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = []
        func surface(_ ring: Float, _ angle: Float) -> V {
            let x = cos(ring)
            let span = sin(ring)
            let xy = center + Point(x * radius, sin(angle) * span * thickness - bend * x * x)
            let surfaceZ = coat.frontDepth(at: xy)
            return stage(xy, depth: surfaceZ + 0.38 + cos(angle) * span * 1.30)
        }
        for ring in 0...rings {
            let latitude = interpolate(Float(0.001), Float.pi - 0.001, Float(ring) / Float(rings))
            for step in 0..<segments {
                let angle = Float(step) * 2 * Float.pi / Float(segments)
                let right = surface(latitude + 0.0003, angle) - surface(latitude - 0.0003, angle)
                let around = surface(latitude, angle + 0.006) - surface(latitude, angle - 0.006)
                vertices.append(vector(surface(latitude, angle)))
                normals.append(vector(simd_normalize(simd_cross(right, around))))
            }
        }
        var indices: [UInt16] = []
        for ring in 0..<rings {
            for step in 0..<segments {
                let a = UInt16(ring * segments + step)
                let b = UInt16(ring * segments + (step+1) % segments)
                let stride = UInt16(segments)
                indices.append(contentsOf: [a,a + stride,b,b,a + stride,b + stride])
            }
        }
        let data = indices.withUnsafeBytes { Data($0) }
        let element = SCNGeometryElement(data: data, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: 2)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
                                   elements: [element])
        geometry.firstMaterial = rubber
        node.geometry = geometry
    }
}

final class Paw {
    private let node = SCNNode()
    private let radius: Float
    private let toeLength: Float

    init(_ root: SCNNode, radius: Float, toeLength: Float = 0) {
        self.radius = radius
        self.toeLength = toeLength
        root.addChildNode(node)
    }

    func place(start: V, joint: V, end: V, thickness: Float, roll: Float) {
        let tubeRadius = radius * thickness
        let startDirection = simd_normalize(joint - start)
        let tipDirection = simd_normalize(end - joint)
        let shoulder = start - startDirection * tubeRadius * 0.47
        let reach = toeLength == 0 ? tubeRadius * 0.73 : 0
        let tip = end + simd_quatf(angle: roll, axis: V(0,0,1)).act(tipDirection) * reach
        let control = joint * 1.60 - (shoulder + tip) * 0.30
        let rings = 22
        let sides = 24
        func surface(_ t: Float, _ angle: Float) -> V {
            let w = 1 - t
            let toes = V(toeLength * thickness, 0, 0)
            let stretch = ease(0.54, 1.0, t)
            let center = shoulder * (w * w) + control * (2 * w * t) + tip * (t * t) + toes * stretch
            let u = clamp((t - 0.54) / 0.46)
            let toeTangent = toes * (3 * u * (1 - u) / 0.46)
            let curveTangent = 2 * ((control - shoulder) * w + (tip - control) * t)
            let tangent = simd_normalize(curveTangent + toeTangent)
            let across = simd_normalize(simd_cross(tangent, V(0,0,1)))
            let depth = simd_cross(across, tangent)
            let cap = min(clamp(t / 0.12), clamp((1 - t) / 0.20))
            let pillow = sqrt(max(0.0001, cap * (2 - cap)))
            let pad = ease(0.60, 0.86, t)
            let crossSection = across * (cos(angle) * (1 + 0.06 * pad))
                + depth * (sin(angle) * (1 + 0.34 * pad))
            return center + crossSection * (pillow * tubeRadius)
        }
        var positions: [SCNVector3] = []
        var normals: [SCNVector3] = []
        for ring in 0...rings {
            let t = Float(ring) / Float(rings)
            for side in 0..<sides {
                let angle = 2 * Float.pi * Float(side) / Float(sides)
                let along = surface(clamp(t + 0.002), angle) - surface(clamp(t - 0.002), angle)
                let around = surface(t, angle + 0.02) - surface(t, angle - 0.02)
                positions.append(vector(surface(t, angle)))
                normals.append(vector(simd_normalize(simd_cross(along, around))))
            }
        }
        var indices: [UInt16] = []
        for ring in 0..<rings {
            for side in 0..<sides {
                let a = UInt16(ring * sides + side)
                let b = UInt16(ring * sides + (side + 1) % sides)
                let stride = UInt16(sides)
                indices.append(contentsOf: [a, a + stride, b, b, a + stride, b + stride])
            }
        }
        let data = indices.withUnsafeBytes { Data($0) }
        let element = SCNGeometryElement(data: data, primitiveType: .triangles,
                                         primitiveCount: indices.count / 3, bytesPerIndex: 2)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: positions), SCNGeometrySource(normals: normals)],
                                   elements: [element])
        geometry.firstMaterial = rubber
        node.geometry = geometry
    }
}

struct OutfitStyle {
    let cloth: UInt32
    let edging: UInt32
    var length: Float = 1
    var flare: Float = 1.5
    var fasteners: Int = 3
    var headwear = false
    var details = false

    static let wardrobe: [String: Self] = [
        "hoodie": Self(cloth: 0x829270, edging: 0x687858, fasteners: 0),
        "scarf": Self(cloth: 0xd9a144, edging: 0xbd762b, length: 0.30, flare: 1.8, fasteners: 0),
        "pajamas": Self(cloth: 0x89a6c8, edging: 0xefe2be, fasteners: 2, headwear: true, details: true),
        "raincoat": Self(cloth: 0xe2aa32, edging: 0xf5c85d, flare: 2.7),
        "christmas": Self(cloth: 0xa02f40, edging: 0xffedce, fasteners: 0, headwear: true, details: true),
        "halloween": Self(cloth: 0x43274f, edging: 0xe49a55, length: 0.87, flare: 4.1, fasteners: 1, headwear: true),
        "new-year": Self(cloth: 0xb54036, edging: 0xecc06c, fasteners: 3),
        "mid-autumn": Self(cloth: 0xa190bd, edging: 0xe5d5db, length: 0.65, flare: 3.5, fasteners: 1, details: true),
    ]
}

final class SleepCostume {
    private let style: OutfitStyle
    private let shell = SCNNode()
    private let hat = SCNNode()
    private let edges: SCNMaterial
    private let fabric: SCNMaterial
    private let buttons: [SCNNode]
    private let decorations: [SCNNode]
    private let rings = 18
    private let steps = 68

    init(root: SCNNode, style: OutfitStyle) {
        self.style = style
        fabric = material(style.cloth, sheen: outfit == "raincoat" ? 0.15 : 0.06)
        let edging = material(style.edging, sheen: 0.13)
        edges = edging
        fabric.isDoubleSided = true
        edges.isDoubleSided = true
        buttons = (0..<style.fasteners).map { _ in ball(root, material: edging) }
        decorations = (0..<(style.details ? 11 : 0)).map { _ in ball(root, material: edging) }
        root.addChildNode(shell)
        if style.headwear { addHat(to: root) }
    }

    // Follow the same continuous body surface that carries the closed eyes and tucked paws.
    private func sample(_ fraction: Float, angle: Float, pose: BodyPose) -> V {
        let side = cos(angle), face = sin(angle)
        let standingTop: Float = isCloud ? 137 : 124
        let curledTop = 154 + (isCloud ? 32 : 34) * ease(-0.75, 0.55, side)
        let top = interpolate(standingTop + 5 * side, curledTop, pose.curl)
        let bottom = interpolate(isCloud ? 185 : 174, 201.5, pose.curl) + 1.4 * cos(angle * 5)
        let parted = outfit == "halloween" || outfit == "mid-autumn"
        let opening = parted ? 0.83 * exp(-pow((angle - 0.93) / 0.37, 2)) : 0
        let length = style.length * (bottom - top) * (1 - opening)
        let y = top + length * fraction + pose.settle
        var left = Float.infinity, right = -Float.infinity
        for i in pose.outline.indices {
            let a = pose.outline[i], b = pose.outline[(i + 1) % pose.outline.count]
            if (a.y <= y && b.y > y) || (b.y <= y && a.y > y) {
                let x = interpolate(a.x, b.x, (y - a.y) / (b.y - a.y))
                left = min(left, x)
                right = max(right, x)
            }
        }
        let x = (left + right) * 0.5 + (right - left) * 0.5 * side
        let p = Point(x, y)
        let flare = 1.15 + style.flare * fraction * fraction
        let depth = pose.frontDepth(at: p, front: face >= 0)
        return stage(p + Point(flare * side, 0), depth: depth + flare * face)
    }

    func place(on pose: BodyPose, yawn: Float) {
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = []
        var cloth: [UInt16] = [], trim: [UInt16] = []
        for ring in 0...rings {
            let fraction = Float(ring) / Float(rings)
            for j in 0..<steps {
                let angle = 2 * Float.pi * Float(j) / Float(steps)
                vertices.append(vector(sample(fraction, angle: angle, pose: pose)))
                normals.append(vector(simd_normalize(V(cos(angle), 0.13 - fraction * 0.22, sin(angle)))))
                if ring == rings { continue }
                let a = UInt16(ring * steps + j)
                let b = UInt16(ring * steps + (j + 1) % steps)
                let stride = UInt16(steps)
                let cell = [a,b,a + stride,b,b + stride,a + stride]
                if ring == 0 || ring >= rings - 1 { trim += cell }
                else { cloth += cell }
            }
        }
        let elements = [cloth, trim].map { indices in
            SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                               primitiveCount: indices.count / 3, bytesPerIndex: 2)
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)],
                                   elements: elements)
        geometry.materials = [fabric, edges]
        shell.geometry = geometry
        for (index, button) in buttons.enumerated() {
            let fraction = 0.20 + Float(index) * 0.26
            let clasp = outfit == "halloween" || outfit == "mid-autumn"
            button.simdPosition = sample(fraction, angle: 0.91, pose: pose) + V(0, 0, 0.95)
            button.simdScale = clasp ? V(3.7, 3.7, 2.05) : V(2.4, 2.4, 1.7)
        }
        for (index, dot) in decorations.enumerated() {
            dot.simdPosition = sample(0.27 + Float(index % 3) * 0.22, angle: 0.40 + Float(index / 3) * 0.66,
                                      pose: pose) + V(0, 0, 0.62)
            let scale: Float = index % 2 == 0 ? 1.45 : 1.05
            dot.simdScale = V(scale, scale, 0.9)
        }
        if style.headwear {
            let start = isCloud ? Point(105, 55) : Point(107, 54)
            let rest = isCloud ? Point(125, 117) : Point(131, 120)
            let spot = interpolate(start, rest, pose.curl) + Point(0, pose.settle - 6 * yawn)
            hat.simdPosition = stage(spot, depth: pose.frontDepth(at: spot) * 0.50 + 6)
            hat.simdEulerAngles = V(-0.04, 0, interpolate(0.17, 0.40, pose.curl) - 0.10 * yawn)
        }
    }

    private func addHat(to root: SCNNode) {
        root.addChildNode(hat)
        let witch = outfit == "halloween"
        let brim = ball(hat, material: witch ? fabric : edges)
        brim.simdScale = witch ? V(22.5, 2.5, 14) : V(17, 3.3, 13.5)
        let cone = SCNNode()
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], indices: [UInt16] = []
        let levels = 19, sections = 36
        for level in 0...levels {
            let t = Float(level) / Float(levels)
            let radius = 14.3 * pow(1 - t, 0.83) + 0.28
            let droop = t * t * t
            for index in 0..<sections {
                let angle = 2 * Float.pi * Float(index) / Float(sections)
                vertices.append(vector(V(cos(angle) * radius - 18 * droop, 1 + 34 * t - 8 * droop, sin(angle) * radius)))
                normals.append(vector(simd_normalize(V(cos(angle), 0.42, sin(angle)))))
                if level == levels { continue }
                let a = UInt16(level * sections + index)
                let b = UInt16(level * sections + (index + 1) % sections)
                let stride = UInt16(sections)
                indices += [a,a + stride,b,b,a + stride,b + stride]
            }
        }
        let faces = SCNGeometryElement(data: indices.withUnsafeBytes { Data($0) }, primitiveType: .triangles,
                                       primitiveCount: indices.count / 3, bytesPerIndex: 2)
        let mesh = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)], elements: [faces])
        mesh.firstMaterial = fabric
        cone.geometry = mesh
        hat.addChildNode(cone)
        if witch {
            let band = SCNCylinder(radius: 13.0, height: 3.3)
            band.firstMaterial = edges
            let ribbon = SCNNode(geometry: band)
            ribbon.simdPosition = V(0, 4.6, 0)
            hat.addChildNode(ribbon)
            let clasp = SCNBox(width: 5.7, height: 4.7, length: 1.3, chamferRadius: 0.9)
            clasp.firstMaterial = material(0xffc876)
            let buckle = SCNNode(geometry: clasp)
            buckle.simdPosition = V(3.5, 4.6, 13)
            hat.addChildNode(buckle)
        } else {
            let pom = ball(hat, material: edges)
            pom.simdPosition = V(-18, 26, 0)
            pom.simdScale = V(5.2, 5.0, 4.9)
        }
    }
}

let scene = SCNScene()
scene.background.contents = NSColor.clear
let body = SCNNode()
scene.rootNode.addChildNode(body)
let coat = BodySurface(segments: profiles.count * BodyPose.subdivisions)
let tail = ball(scene.rootNode, material: tailMaterial)
let nose = ball(scene.rootNode, material: noseMaterial)
let mouth = ball(scene.rootNode, material: mouthMaterial)
let eye = Eye(scene.rootNode)
let secondEye = isCloud ? Eye(scene.rootNode) : nil
let smile = isCloud ? Eye(scene.rootNode) : nil
let nearArm = Paw(scene.rootNode, radius: 4.8)
let farArm = Paw(scene.rootNode, radius: 4.3)
let nearFoot = Paw(scene.rootNode, radius: 5.0, toeLength: 10.5)
let farFoot = Paw(scene.rootNode, radius: 4.8, toeLength: 9.4)
let costume = OutfitStyle.wardrobe[outfit].map { SleepCostume(root: scene.rootNode, style: $0) }

func light(_ kind: SCNLight.LightType, position: V, intensity: CGFloat) {
    let source = SCNLight()
    source.type = kind
    source.color = NSColor.white
    source.intensity = intensity
    let node = SCNNode()
    node.light = source
    node.simdPosition = position
    if kind != .ambient { node.look(at: SCNVector3Zero) }
    scene.rootNode.addChildNode(node)
}

light(.ambient, position: .zero, intensity: 535)
light(.directional, position: V(60,114,129), intensity: 450)
light(.directional, position: V(-87,50,165), intensity: 135)

let camera = SCNNode()
camera.camera = SCNCamera()
camera.camera?.usesOrthographicProjection = true
camera.camera?.orthographicScale = Double(height) / 2
camera.camera?.zNear = 1
camera.camera?.zFar = 2000
camera.position = SCNVector3(0,0,820)
scene.rootNode.addChildNode(camera)

func pose(_ time: Float) {
    let yawn = ease(0.04, 0.16, time) * (1 - ease(0.20, 0.34, time))
    let down = ease(0.25, 0.93, time)
    let lean = 0.08 * ease(0.25, 0.46, time) * (1 - down)
    let tuck = ease(0.59, 0.94, time)
    let settle = 0.8 * ease(0.91, 1, time)
    let shape = BodyPose(curl: down + lean, yawn: yawn, settle: settle)
    body.geometry = coat.geometry(at: shape)
    costume?.place(on: shape, yawn: yawn)

    func face(_ start: Point, _ end: Point, lift: Float) -> Point {
        interpolate(start, end, shape.curl) + Point(yawn * 3, settle - yawn * lift)
    }
    let snout = face(Point(165.5,96.5), Point(177.4,181.3), lift: 7.4)
    let noseSize = interpolate(V(13.7,14.6,9.6), V(9.95,8.3,6.7), shape.curl)
    let noseDepth = max(shape.frontDepth(at: snout),
                        shape.frontDepth(at: snout - Point(noseSize.x * 0.79, noseSize.y * 0.12))) + 1.0
    nose.simdPosition = stage(snout, depth: noseDepth)
    nose.simdScale = noseSize
    nose.isHidden = isCloud

    let eyePosition = isCloud ? face(Point(150,99), Point(157,157), lift: 6.5)
        : face(Point(125.5,99), Point(148.8,171.0), lift: 6.5)
    let blink = ease(0.50, 0.76, time)
    eye.place(at: eyePosition, closing: max(yawn * 0.65, blink), on: shape)
    secondEye?.place(at: face(Point(175,95), Point(183,151), lift: 6.5), closing: max(yawn * 0.65, blink), on: shape)
    smile?.place(at: face(Point(162,107), Point(169,163), lift: 6.4), closing: 0.57 + blink * 0.12, on: shape)

    let tailPosition = interpolate(Point(82,164), Point(75.4,189.9), shape.curl) + Point(-0.5 * tuck, settle)
    tail.simdPosition = stage(tailPosition, depth: -11)
    tail.simdScale = interpolate(V(12.5,13.5,14), V(11.7,11.75,12.3), shape.curl)
    tail.isHidden = isCloud

    let mouthPosition = face(Point(151,121), Point(163,195), lift: 5)
    mouth.isHidden = yawn < 0.02
    mouth.simdPosition = stage(mouthPosition, depth: shape.frontDepth(at: mouthPosition) + 0.25)
    mouth.simdScale = V(5.0 * yawn, 6.3 * yawn, 2.0 * yawn)

    func frontPaw(_ paw: Paw, far: Bool) {
        let reach = far ? ease(0.27, 0.53, time) : ease(0.24, 0.48, time)
        var shoulder = far
            ? interpolate(V(161,129,-4), V(153,174,1), shape.curl)
            : interpolate(V(87,126,15), V(105,178,10), shape.curl)
        if !far {
            let coatDepth = shape.frontDepth(at: Point(shoulder.x, shoulder.y))
            shoulder.z = interpolate(coatDepth - 2, 8, tuck)
        }
        let hanging = far
            ? V(170,168,-4)
            : V(81,170,18)
        let planted = far ? V(173,201,-10) : V(137,203,39)
        let tucked = far ? V(150,195,-10) : V(128,196,9)
        let wrist = interpolate(interpolate(hanging, planted, reach), tucked, tuck)
        let elbowCurve = far ? V(3,-4,-1) : V(-7,-3,7 + 3 * reach)
        let elbow = (shoulder + wrist) * 0.5 + elbowCurve * (1 - 0.5 * tuck)
        paw.place(start: stage(Point(shoulder.x, shoulder.y), depth: shoulder.z),
                  joint: stage(Point(elbow.x, elbow.y), depth: elbow.z),
                  end: stage(Point(wrist.x, wrist.y), depth: wrist.z),
                  thickness: 1 - 0.15 * tuck, roll: 0.24 * reach)
    }
    frontPaw(nearArm, far: false)
    frontPaw(farArm, far: true)

    func hindPaw(_ paw: Paw, far: Bool) {
        let hip = far
            ? interpolate(V(139,172,-8), V(143,198,-8), shape.curl)
            : interpolate(V(105,173,9), V(110,199,4), shape.curl)
        let foot = far
            ? interpolate(V(139,206,-9), V(135,198,-8), tuck)
            : interpolate(V(105,207,11), V(111,198,7), tuck)
        let knee = (hip + foot) * 0.5 + V(4 * down, -1, 2 * down)
        paw.place(start: stage(Point(hip.x, hip.y), depth: hip.z),
                  joint: stage(Point(knee.x, knee.y), depth: knee.z),
                  end: stage(Point(foot.x, foot.y), depth: foot.z),
                  thickness: 1 - 0.10 * tuck, roll: 0)
    }
    hindPaw(nearFoot, far: false)
    hindPaw(farFoot, far: true)
}

guard CommandLine.arguments.count == 2, let device = MTLCreateSystemDefaultDevice() else {
    fatalError("Usage: swift -O render-sleep.swift <output-atlas.png> (requires Metal)")
}

let renderer = SCNRenderer(device: device, options: nil)
renderer.scene = scene
renderer.pointOfView = camera
let preview = ProcessInfo.processInfo.environment["AURORA_SLEEP_PREVIEW"] == "1"
let times: [Float] = preview ? [0,0.16,0.34,0.48,0.60,0.73,0.85,1] : (0..<(rows * columns)).map {
    Float($0) / Float(rows * columns - 1)
}
let sheetColumns = preview ? times.count : columns
let sheetRows = preview ? 1 : rows
let sheetSize = CGSize(width: width * sheetColumns, height: height * sheetRows)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(sheetSize.width), pixelsHigh: Int(sheetSize.height),
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.current = graphics
graphics.cgContext.clear(CGRect(origin: .zero, size: sheetSize))
for (index, time) in times.enumerated() {
    pose(time)
    let origin = CGPoint(x: index % sheetColumns * width, y: (sheetRows - 1 - index / sheetColumns) * height)
    let tile = CGRect(origin: origin, size: CGSize(width: width, height: height))
    let picture = renderer.snapshot(atTime: Double(time) * 2.5, with: tile.size, antialiasingMode: .multisampling4X)
    picture.draw(in: tile)
}
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
