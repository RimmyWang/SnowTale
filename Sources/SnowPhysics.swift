import Cocoa
import SpriteKit

struct Layer {
    let size: ClosedRange<CGFloat>
    let speed: ClosedRange<CGFloat>
    let alpha: ClosedRange<CGFloat>
    let sway: ClosedRange<CGFloat>
    let wind: CGFloat
    let z: CGFloat
}

let layers: [Layer] = [
    Layer(size: 2.0...3.3, speed: 24...40,  alpha: 0.36...0.56, sway: 5...10,  wind: 0.5, z: 1),
    Layer(size: 3.4...5.2, speed: 44...70,  alpha: 0.65...0.85, sway: 9...16,  wind: 0.85, z: 2),
    Layer(size: 5.2...8.2, speed: 75...115, alpha: 0.88...1.00, sway: 14...24, wind: 1.15, z: 7),
]

@inline(__always) func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }

// Soft round flake texture: warm-white core with a faint golden halo (candle-lit snow)
@MainActor func makeFlakeTexture() -> SKTexture {
    let s: CGFloat = 64
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let colors = [
            CGColor(red: 1.00, green: 0.99, blue: 0.95, alpha: 1.0),
            CGColor(red: 1.00, green: 0.96, blue: 0.86, alpha: 0.72),
            CGColor(red: 1.00, green: 0.84, blue: 0.52, alpha: 0.22),
            CGColor(red: 1.00, green: 0.80, blue: 0.45, alpha: 0.0),
        ] as CFArray
        let locs: [CGFloat] = [0, 0.32, 0.62, 1]
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs) else { return false }
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
        return true
    }
    return SKTexture(image: img)
}

// Sparkling crystal flake: crisp six-arm ❄️ silhouette with double chevrons & warm-gold core
@MainActor func makeSparkleFlakeTexture() -> SKTexture {
    let s: CGFloat = 96
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let c = CGPoint(x: s / 2, y: s / 2)
        let space = CGColorSpaceCreateDeviceRGB()
        if let glow = CGGradient(colorsSpace: space, colors: [
            CGColor(red: 1.00, green: 0.88, blue: 0.56, alpha: 0.65),
            CGColor(red: 1.00, green: 0.80, blue: 0.42, alpha: 0.0),
        ] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.34, options: [])
        }
        ctx.setLineCap(.round)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 0.99, blue: 0.94, alpha: 0.98))
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3
            let dx = cos(a), dy = sin(a)
            ctx.setLineWidth(3.4)
            ctx.move(to: c)
            ctx.addLine(to: CGPoint(x: c.x + dx * s * 0.45, y: c.y + dy * s * 0.45))
            ctx.strokePath()
            // inner & outer V-chevrons per arm for a bold, unmistakable ❄️ silhouette
            ctx.setLineWidth(2.4)
            for (frac, len) in [(CGFloat(0.20), CGFloat(0.11)), (CGFloat(0.33), CGFloat(0.095))] {
                let bx = c.x + dx * s * frac, by = c.y + dy * s * frac
                for side in [CGFloat(-1), 1] {
                    let ba = a + side * (.pi / 3.4)
                    ctx.move(to: CGPoint(x: bx, y: by))
                    ctx.addLine(to: CGPoint(x: bx + cos(ba) * s * len, y: by + sin(ba) * s * len))
                }
            }
            ctx.strokePath()
        }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 0.97, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c.x - 5.2, y: c.y - 5.2, width: 10.4, height: 10.4))
        return true
    }
    return SKTexture(image: img)
}

// Snowball body: lit from the top-left, bluish shade at the bottom-right (this part never rotates)
@MainActor func makeSnowballTexture() -> SKTexture {
    let s: CGFloat = 128
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        ctx.addEllipse(in: CGRect(x: 1, y: 1, width: s - 2, height: s - 2))
        ctx.clip()
        let colors = [
            CGColor(red: 1.00, green: 1.00, blue: 1.00, alpha: 1),
            CGColor(red: 0.94, green: 0.96, blue: 1.00, alpha: 1),
            CGColor(red: 0.68, green: 0.75, blue: 0.88, alpha: 1),
        ] as CFArray
        let locs: [CGFloat] = [0, 0.55, 1]
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs) else { return false }
        ctx.drawRadialGradient(grad,
                               startCenter: CGPoint(x: s * 0.38, y: s * 0.64), startRadius: 0,
                               endCenter: CGPoint(x: s * 0.5, y: s * 0.5), endRadius: s * 0.55,
                               options: [.drawsAfterEndLocation])
        return true
    }
    return SKTexture(image: img)
}

// Little grey-blue specks on top of the body; this layer rotates so you can see the ball roll
@MainActor func makeSpeckTexture() -> SKTexture {
    let s: CGFloat = 128
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        ctx.addEllipse(in: CGRect(x: 6, y: 6, width: s - 12, height: s - 12))
        ctx.clip()
        for _ in 0..<30 {
            let d = rnd(3, 8)
            ctx.setFillColor(CGColor(red: 0.66, green: 0.73, blue: 0.87, alpha: rnd(0.25, 0.55)))
            ctx.fillEllipse(in: CGRect(x: rnd(6, s - 14), y: rnd(6, s - 14), width: d, height: d))
        }
        return true
    }
    return SKTexture(image: img)
}

@MainActor func makeBulbTexture() -> SKTexture {
    let s: CGFloat = 48
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        let colors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 1.0),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.72),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.18),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
        ] as CFArray
        let locs: [CGFloat] = [0, 0.24, 0.56, 1]
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs) else { return false }
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
        return true
    }
    return SKTexture(image: img)
}

// MARK: - 复用纹理的柔光精灵

/// 复用径向渐变纹理（bulbTex / softTex）的柔光精灵，用来替代 SKShapeNode.glowWidth。
/// glowWidth 会触发 SKRenderer 的离屏模糊；运行时新建带 glowWidth 的节点还曾导致同帧灯泡光晕丢纹理（整颗渲染成纯色方块闪屏）。
@MainActor func makeGlowSprite(texture: SKTexture, color: NSColor, size: CGSize, alpha: CGFloat = 1, additive: Bool = true) -> SKSpriteNode {
    let sp = SKSpriteNode(texture: texture)
    sp.size = size
    sp.color = color
    sp.colorBlendFactor = 1.0
    sp.blendMode = additive ? .add : .alpha
    sp.alpha = alpha
    return sp
}

// MARK: - Snowball

@MainActor final class Snowball {
    let node = SKNode()
    let body: SKSpriteNode
    let specks: SKSpriteNode
    var x: CGFloat = 0
    var y: CGFloat = 0
    var r: CGFloat = Cfg.ballStartRadius
    weak var pile: Pile?         // the surface it rests on (nil while falling, dragged or stacked)
    weak var below: Snowball?    // the ball it is stacked on (snowman), if any
    var falling = false
    var dragging = false
    var vel = CGVector.zero
    var slideVx: CGFloat = 0     // horizontal roll momentum carried onto a lower surface after landing
    var burstOnLand = false      // true for projectiles/shake; false for edge roll-offs/drops so they land intact
    var dropStartY: CGFloat = 0
    var markedForRemoval = false
    var decor: SKNode?           // snowman face / scarf / buttons drawn on this ball
    weak var shooter: SnowScene.SnowBuddy?
    var isProjectile = false     // 炮弹雪球（含跨屏接力过来的），落地即碎、可命中目标

    init(body bodyTex: SKTexture, specks speckTex: SKTexture) {
        body = SKSpriteNode(texture: bodyTex)
        specks = SKSpriteNode(texture: speckTex)
        specks.zPosition = 0.1
        specks.zRotation = rnd(0, 6.28)
        node.zPosition = 6.5
        node.addChild(body)
        node.addChild(specks)
    }

    func layout() {
        node.position = CGPoint(x: x, y: y)
        let d = CGSize(width: r * 2, height: r * 2)
        body.size = d
        specks.size = d
    }

    func drop(vel v: CGVector, keepStack: Bool = false, burst: Bool = false) {
        falling = true
        dragging = false
        pile = nil
        if !keepStack { below = nil }
        slideVx = 0
        burstOnLand = burst
        dropStartY = y
        markedForRemoval = false
        vel = v
    }
}

// MARK: - Flake

@MainActor final class Flake {
    let node: SKSpriteNode
    var vel = CGVector.zero
    var size: CGFloat = 4
    var swayAmp: CGFloat = 0
    var swayFreq: CGFloat = 1
    var phase: CGFloat = 0
    var windFactor: CGFloat = 1
    var inFront = false          // true = falls in front of windows (ignores them), lands on Dock / ground
    var isClump = false          // true = clump sliding off a surface (affected by gravity)
    var ignoreID = -1            // don't land right back on the surface it came from
    var ignoreUntil: CGFloat = 0
    var canSettle = false         // ledge clumps can pile below even during cleanup
    var settleBelowY = CGFloat.greatestFiniteMagnitude
    var discardOnLanding = false // cleanup bursts vanish instead of ever re-piling
    var sparkle = false          // crystal flake that twinkles and leaves a warm glint when it lands
    var baseAlpha: CGFloat = 1
    var baseVisualSize: CGFloat = 8

    init(texture: SKTexture) { node = SKSpriteNode(texture: texture) }
}

// MARK: - Snow pile (a height map drawn as a smooth white mound)

@MainActor final class Pile {
    var minX: CGFloat
    var topY: CGFloat
    let width: CGFloat
    var maxH: CGFloat
    var h: [CGFloat]
    var caps: [CGFloat]          // max height per column, tapering at both ends so it looks rounded
    var occ: [Bool]              // whether this column is hidden behind a window in front
    var allowMoundGrowth = false // 地面不清理时允许自然堆积隆起形成连绵雪丘
    var dockGapZone: (minX: CGFloat, maxX: CGFloat, maxH: CGFloat)? = nil
    let body = SKShapeNode()
    let shade = SKShapeNode()
    let rim = SKShapeNode()      // warm golden light catching the top edge of the snow
    var dirty = false

    init(minX: CGFloat, topY: CGFloat, width: CGFloat, maxH: CGFloat, parent: SKNode) {
        self.minX = minX
        self.topY = topY
        self.width = width
        self.maxH = maxH
        let n = max(1, Int((width / Cfg.colW).rounded(.up)))
        h = Array(repeating: 0, count: n)
        occ = Array(repeating: false, count: n)
        caps = Self.makeCaps(count: n, maxH: maxH)
        body.fillColor = NSColor(calibratedRed: 1.0, green: 0.985, blue: 0.955, alpha: 0.97)
        body.strokeColor = .clear
        body.lineWidth = 0
        body.zPosition = 5
        // deep night-blue layer underneath, like a moonlit shadow (contrasts the warm highlight)
        shade.fillColor = NSColor(calibratedRed: 0.52, green: 0.62, blue: 0.86, alpha: 0.9)
        shade.strokeColor = .clear
        shade.lineWidth = 0
        shade.zPosition = 4
        shade.position = CGPoint(x: 0, y: -1.5)
        rim.fillColor = .clear
        rim.strokeColor = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.52, alpha: 0.72)
        rim.blendMode = .add
        rim.lineWidth = 2.2
        rim.lineCap = .round
        rim.lineJoin = .round
        rim.zPosition = 5.1
        rim.position = CGPoint(x: 0, y: 0.6)
        parent.addChild(shade)
        parent.addChild(body)
        parent.addChild(rim)
    }

    private static func makeCaps(count n: Int, maxH: CGFloat) -> [CGFloat] {
        (0..<n).map { i in
            let edgeDist = min(CGFloat(i) + 0.5, CGFloat(n - i) - 0.5) * Cfg.colW
            let t = min(1, edgeDist / (maxH * 2.2))
            return maxH * t.squareRoot()
        }
    }

    func updateMaxH(_ newMaxH: CGFloat) {
        guard abs(newMaxH - maxH) > 0.2 else { return }
        maxH = newMaxH
        caps = Self.makeCaps(count: count, maxH: maxH)
        applyDockGapCap()
        var changed = false
        for i in 0..<count where h[i] > caps[i] {
            h[i] = caps[i]
            changed = true
        }
        if changed { dirty = true }
    }

    func applyDockGapCap() {
        guard let gap = dockGapZone else { return }
        var changed = false
        for i in 0..<count {
            let x = colX(i)
            if x >= gap.minX && x <= gap.maxX {
                if caps[i] > gap.maxH { caps[i] = gap.maxH; changed = true }
                if h[i] > caps[i] { h[i] = caps[i]; changed = true }
            }
        }
        if changed { dirty = true }
    }

    var count: Int { h.count }
    var total: CGFloat { h.reduce(0, +) }

    func col(at x: CGFloat) -> Int? {
        let c = Int((x - minX) / Cfg.colW)
        return (c >= 0 && c < count) ? c : nil
    }
    func colX(_ c: Int) -> CGFloat { minX + (CGFloat(c) + 0.5) * Cfg.colW }
    func surface(_ c: Int) -> CGFloat { topY + h[c] }

    func add(at c: Int, amount: CGFloat) {
        let spread: [(Int, CGFloat)] = [(0, 1), (-1, 0.75), (1, 0.75), (-2, 0.45), (2, 0.45), (-3, 0.2), (3, 0.2)]
        for (o, w) in spread {
            let i = c + o
            guard i >= 0, i < count, !occ[i] else { continue }
            var nextH = h[i] + amount * w
            let inGap = dockGapZone.map { let x = colX(i); return x >= $0.minX && x <= $0.maxX } ?? false
            if allowMoundGrowth && !inGap && nextH >= caps[i] * 0.94 {
                // 不清理底部积雪时，局部持续堆高形成起伏的大雪堆（最高达基础厚度的 2.3 倍）
                let wave = 0.72 + 0.28 * sin(CGFloat(i) * 0.045)
                let moundCeiling = maxH * (1.75 + 0.55 * wave)
                let edgeDist = min(CGFloat(i) + 0.5, CGFloat(count - i) - 0.5) * Cfg.colW
                let edgeT = min(1, edgeDist / (moundCeiling * 1.8))
                let maxCap = moundCeiling * edgeT.squareRoot()
                if caps[i] < maxCap {
                    caps[i] = min(maxCap, caps[i] + amount * w * 0.35)
                }
            }
            nextH = min(caps[i], nextH)
            h[i] = nextH
        }
        dirty = true
    }

    func copySnow(from old: Pile) {
        for i in 0..<count {
            let x = colX(i)
            if let oc = old.col(at: x) {
                h[i] = min(caps[i], old.h[oc])
            }
        }
        dirty = true
    }

    // let snow slump sideways where the slope is too steep
    func relax() -> Bool {
        guard count > 1 else { return false }
        var moved = false
        for i in 0..<(count - 1) where !occ[i] && !occ[i + 1] {
            let d = h[i] - h[i + 1]
            if abs(d) > 1.0 {
                let m = (abs(d) - 1.0) * 0.3 * (d > 0 ? 1 : -1)
                h[i] = max(0, min(caps[i], h[i] - m))
                h[i + 1] = max(0, min(caps[i + 1], h[i + 1] + m))
                if abs(m) > 0.02 { moved = true }
            }
        }
        return moved
    }

    func clear() {
        for i in 0..<count { h[i] = 0 }
        dirty = true
    }

    func redraw() {
        guard dirty else { return }
        dirty = relax()
        if total < 0.5 {
            body.path = nil
            shade.path = nil
            rim.path = nil
            return
        }
        let p = CGMutablePath()
        let top = CGMutablePath()
        var topStarted = false
        p.move(to: CGPoint(x: minX, y: topY))
        for c in 0..<count {
            let pt = CGPoint(x: colX(c), y: topY + h[c])
            p.addLine(to: pt)
            // rim only where there is real snow, so bare edges stay clean
            if h[c] > 0.6 {
                if topStarted { top.addLine(to: pt) } else { top.move(to: pt); topStarted = true }
            } else {
                topStarted = false
            }
        }
        p.addLine(to: CGPoint(x: minX + width, y: topY))
        p.closeSubpath()
        body.path = p
        shade.path = p
        rim.path = top
    }

    func remove() {
        body.removeFromParent()
        shade.removeFromParent()
        rim.removeFromParent()
    }
}

