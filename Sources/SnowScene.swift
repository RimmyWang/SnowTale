import Cocoa
import SpriteKit

// MARK: - Scene

final class SnowScene: SKScene {
    enum CleanupSurface {
        case ground
        case dock
        case window(Int)
    }

    struct ActiveSweeper {
        var node: SKNode
        var pushWave: SKShapeNode
        var frostedNode: SKNode? = nil
        var frostedWave: SKShapeNode? = nil
        let surface: CleanupSurface
        var prevFrontX: CGFloat
        let frontOffset: CGFloat
        var baseSpeed: CGFloat
        var speed: CGFloat
        let endX: CGFloat
        var waveMass: CGFloat = 0
        var handedOff = false   // 已交给左邻屏继续铲，本屏这辆滑出画面后静默退役
    }

    final class GarlandBulb {
        let pivot: SKNode
        let sprite: SKSpriteNode
        let core: SKShapeNode
        let baseColor: NSColor
        let phase: CGFloat
        var lastTouchT: CGFloat = -10
        var touchBoost: CGFloat = 0      // 实际显示的增亮/放大系数（平滑包络，绝不单帧阶跃）
        var touchTarget: CGFloat = 0     // 触摸目标值（命中时置 1，随后缓慢回落）
        init(pivot: SKNode, sprite: SKSpriteNode, core: SKShapeNode, baseColor: NSColor, phase: CGFloat) {
            self.pivot = pivot; self.sprite = sprite; self.core = core; self.baseColor = baseColor; self.phase = phase
        }
    }
    var lastGarlandMouse = CGPoint.zero
    var hasGarlandMouse = false      // 首帧不把初始光标位置当成"移动"，避免开场误触发触摸彩灯
    var garlandPhase: CGFloat = 0    // 彩灯呼吸相位累加值（频率变化时保持连续，不整串闪跳）

    var flakes: [Flake] = []
    var pool: [Flake] = []
    var piles: [Int: Pile] = [:]                 // window number -> snow on top of it
    var lastRect: [Int: CGRect] = [:]
    var order: [(id: Int, rect: CGRect)] = []    // windows from front to back
    var frontOccluders: [(rawIdx: Int, rect: CGRect)] = []
    var orderRawIdx: [Int: Int] = [:]
    var backdropWindowIDs: Set<Int> = []
    var runningAppCache: [Int32: NSRunningApplication] = [:]
    var ground: Pile?
    var tex: SKTexture?
    var sparkleTex: SKTexture?
    var activeGlints = 0
    let nightSky = SKSpriteNode()
    var bulbTex: SKTexture?
    /// 复用径向光斑纹理（bulbTex 在 prepareScene 时创建；兜底懒建一次，保证非 nil）
    var glowTex: SKTexture {
        if let t = bulbTex { return t }
        let t = makeBulbTexture()
        bulbTex = t
        return t
    }
    var frameCount: UInt64 = 0
    var lastT: TimeInterval = 0
    var pollAcc: CGFloat = 0
    var t: CGFloat = 0
    let myPID = getpid()
    let world = SKNode()
    let garlandRoot = SKNode()
    var garlandBulbs: [GarlandBulb] = []
    var windowGarlands: [Int: (node: SKNode, width: CGFloat, bulbs: [GarlandBulb])] = [:]
    weak var overlayView: NSView?
    var display: DisplayGeometry!
    /// 渲染期间屏蔽 SKRenderer 回写 scene.size 触发的 didChangeSize（降倍率渲染的保险）
    var suppressSizeChange = false
    var sizeChanges: UInt64 = 0          // 真正重建过场景的次数（诊断用）
    var blockedSizeChanges: UInt64 = 0   // 被屏蔽的 size 回写次数（诊断用）
    var allowsAudio = false
    var localMouse: CGPoint { display.localPoint(NSEvent.mouseLocation) }
    let dockTracker = DockTracker.shared
    var dockPile: Pile?
    var dockRect: CGRect?
    var dockGlassRect: CGRect?
    var dockIsEstimated = false
    var dockAcc: CGFloat = 1
    var lastDockStatus = ""
    var lastDockHoverShakeT: CGFloat = -10
    var wasMouseInDock = false
    var lastDockHoverMouse = CGPoint.zero
    var balls: [Snowball] = []
    weak var activeBall: Snowball?
    var lastMouse = CGPoint.zero
    var ballTex: SKTexture?
    var dragBall: Snowball?
    var dragTarget = CGPoint.zero
    var dragOffset = CGPoint.zero
    var dragVel = CGVector.zero
    var speckTex: SKTexture?
    var cleanupActive = false
    /// 本趟只清 Dock / 窗口积雪，不碰地面（地面由跨屏接力链统一负责）
    var cleanupLocalOnly = false
    var cleanupCheckAcc: CGFloat = 0
    var cleanupGraceUntil: CGFloat = 0
    var sweepers: [ActiveSweeper] = []
    var groundOutsideDockCrop: SKCropNode?
    var groundInsideDockCrop: SKCropNode?
    var spaceGraceUntil: CGFloat = 0
    var lastSweepT: CGFloat = 0
    var lastLocalSweepT: CGFloat = -999
    var lastPlowLogT: CGFloat = -1
    var lastReindeerT: CGFloat = 0
    final class DroppedGift {
        let node: SKNode
        var vel: CGVector
        var rotVel: CGFloat
        var resting = false
        var restAge: CGFloat = 0
        var bounced = false
        var fadeStarted = false
        var claimed = false
        weak var restingPile: Pile?
        let waveID: Int
        let halfH: CGFloat
        init(node: SKNode, vel: CGVector, rotVel: CGFloat, halfH: CGFloat, waveID: Int = 0) {
            self.node = node; self.vel = vel; self.rotVel = rotVel; self.halfH = halfH; self.waveID = waveID
        }
    }

    var reindeer: SKNode?
    var reindeerDir: CGFloat = 1
    var santaDropAcc: CGFloat = 0
    var santaFlightCount = 0
    var santaDropActiveThisFlight = false
    var reindeerHandoffFired = false          // 本次飞行是否已把接力棒交给右邻屏
    var reindeerSantaThisFlight = false       // 本次是否带圣诞老人（接力时传给下一屏）
    var reindeerYFrac: CGFloat = 0.84         // 本次飞行高度比例（跨屏按各自屏高换算）
    var droppedGifts: [DroppedGift] = []
    final class ChristmasTree {
        let node: SKNode
        var onDock: Bool
        weak var windowPile: Pile?
        var windowOffsetX: CGFloat = 0
        var anchorFrac: CGFloat
        var baseScale: CGFloat
        var targetScale: CGFloat
        var currentScale: CGFloat
        var targetX: CGFloat
        var targetY: CGFloat
        var giftsHung: [SKNode] = []
        var lastWaveID: Int = -1
        var hungInWave: Int = 0
        var tapCombo: Int = 0
        var lastTapTime: CGFloat = -10
        var falling = false
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var rotVel: CGFloat = 0
        var removing = false
        init(node: SKNode, onDock: Bool, anchorFrac: CGFloat, baseScale: CGFloat, x: CGFloat, y: CGFloat) {
            self.node = node; self.onDock = onDock; self.anchorFrac = anchorFrac
            self.baseScale = baseScale; self.targetScale = baseScale; self.currentScale = baseScale
            self.targetX = x; self.targetY = y
        }
    }

    var treeRoot = SKNode()
    var cannonRoot = SKNode()
    var trees: [ChristmasTree] = []
    var draggedTree: ChristmasTree?
    var treeDownPos = CGPoint.zero
    var treeDragOffset = CGPoint.zero
    var meteorAcc: CGFloat = 18.0
    var snowfallEnabled = true
    var hasFullscreenApp = false
    var onFullscreenChange: ((Bool) -> Void)?
    var onDockStatusChange: (() -> Void)?
    /// 跨屏接力：雪橇飞出本屏边缘时，把 withSanta/掉礼状态/飞行次数/高度比例交给邻居屏继续飞
    var onReindeerExit: ((_ withSanta: Bool, _ dropActive: Bool, _ flightCount: Int, _ yFraction: CGFloat) -> Void)?
    /// 仅最左主屏自动触发飞行；其余屏只接收接力，避免各屏各飞各的
    var allowsAutoReindeer = true
    /// 跨屏铲雪：铲尖开出本屏左缘时，把这辆车（含雪脊质量、车速）交给左邻屏接着铲
    var onPlowExit: ((_ waveMass: CGFloat, _ speed: CGFloat) -> Bool)?
    /// 需要铲雪时向上层申请统一发车（多屏时由最右屏出发，一路向左跨屏铲过去）
    var requestPlow: (() -> Bool)?
    /// 整条跨屏铲雪链是否正在跑（任一屏有地面大车在途）。局部小推车在此期间让路，避免主屏同时出现两辆车
    var isPlowChainActive: (() -> Bool)?
    static let dockID = -2

    // 圣诞桌面卡通伙伴群（6 位原创角色：小萌狗、小企鹅、小麋鹿、姜饼人、北极熊、圣诞小精灵）
    enum BuddyKind: Int, CaseIterable { case puppy, penguin, reindeer, gingerbread, polarBear, elf }
    enum BuddyAction { case stroll, idle, throwBall, buildSnowman }
    final class SnowBuddy {
        let kind: BuddyKind
        let root: SKNode
        let body: SKNode
        let pawF: SKNode
        var x: CGFloat
        var y: CGFloat
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        var dir: CGFloat
        var speed: CGFloat
        var prefersDock: Bool
        var groundSide: CGFloat   // -1 偏左屏幕底部, +1 偏右屏幕底部
        weak var windowPile: Pile?
        var crossingOut: CGFloat = 0   // -1 正在走出左边缘 / +1 正在走出右边缘 / 0 不跨屏
        var enteringSide: CGFloat = 0  // -1 刚从左边走进来 / +1 刚从右边走进来（0=已完全进入）
        var isVisitor = false          // 从隔壁屏走过来的伙伴（不参与数量同步的删除）
        var hasParachute = false
        var parachuteNode: SKNode?
        var wallSide: Int = 0     // -1 吸附在屏幕左边, +1 吸附在屏幕右边, 0 未吸附
        var wallTimer: CGFloat = 0
        var wallClimbDir: CGFloat = 1
        var wallCooldown: CGFloat = 6.0
        var jellyWobbleT: CGFloat = 0
        var action: BuddyAction = .stroll
        var timer: CGFloat
        var snowmanCooldown: CGFloat
        var falling = false
        var lastThrowT: CGFloat = -10
        var reactionIndex = 0
        var treeCooldown: CGFloat
        var snowmanInteractCooldown: CGFloat
        var peerCooldown: CGFloat
        var tapCount = 0
        var lastTapT: CGFloat = -10
        var ladderNode: SKNode?
        var ladderStart = CGPoint.zero
        var ladderEnd = CGPoint.zero
        var ladderProgress: CGFloat = -1
        var ladderTargetPrefersDock = false
        var ladderCooldown: CGFloat = 2.0
        var cannonCooldown: CGFloat = 11.0
        var cannonActiveUntil: CGFloat = -10
        var lastShotT: CGFloat = -10

        init(kind: BuddyKind, root: SKNode, body: SKNode, pawF: SKNode,
             x: CGFloat, y: CGFloat, dir: CGFloat, speed: CGFloat,
             prefersDock: Bool, groundSide: CGFloat, offset: CGFloat) {
            self.kind = kind
            self.root = root
            self.body = body
            self.pawF = pawF
            self.x = x
            self.y = y
            self.dir = dir
            self.speed = speed
            self.prefersDock = prefersDock
            self.groundSide = groundSide
            self.timer = 1.6 + offset
            self.snowmanCooldown = 5.0 + offset * 4.0
            self.treeCooldown = 2.0 + offset
            self.snowmanInteractCooldown = 3.0 + offset
            self.peerCooldown = 5.0 + offset
        }
    }
    var buddies: [SnowBuddy] = []
    var draggedBuddy: SnowBuddy?
    weak var neighborLeft: SnowScene?      // 左边相邻屏（跨屏走动用）
    weak var neighborRight: SnowScene?     // 右边相邻屏
    var lastBuddyCrossT: CGFloat = -100    // 上次有伙伴跨屏的时间，控制频率
    var buddyDownPos = CGPoint.zero
    var buddyDragOffset = CGPoint.zero
    var buddyDragTarget = CGPoint.zero
    var buddyDragVel = CGVector.zero

    /// Called when the user swipes to another Space: the whole window list changes at
    /// once, which must not be mistaken for windows closing or being dragged.
    func noteSpaceChange() {
        spaceGraceUntil = t + 1.0
    }

    override func didMove(to view: SKView) { prepareScene() }

    func prepareScene() {
        guard tex == nil else { return }
        lastMouse = localMouse
        backgroundColor = .clear
        tex = makeFlakeTexture()
        sparkleTex = makeSparkleFlakeTexture()
        ballTex = makeSnowballTexture()
        speckTex = makeSpeckTexture()
        bulbTex = makeBulbTexture()
        nightSky.zPosition = -5
        addChild(nightSky)
        layoutNightSky()
        addChild(world)
        treeRoot.zPosition = 5.5
        world.addChild(treeRoot)
        cannonRoot.zPosition = 8.6
        world.addChild(cannonRoot)
        garlandRoot.zPosition = 20
        addChild(garlandRoot)
        resetGround()
        rebuildGarlands()
        setupBuddiesIfNeeded()
        rebuildTrees()
        for _ in 0..<Cfg.effectiveTargetFlakes { spawnFlake(y: rnd(0, size.height)) }
        pollWindows(dt: 1.0 / 60.0)
    }

    override func didChangeSize(_ oldSize: CGSize) {
        guard tex != nil else { return }
        if suppressSizeChange { blockedSizeChanges += 1; return }
        sizeChanges += 1
        dockRect = nil
        dockGlassRect = nil
        dockAcc = 1.0
        layoutNightSky()
        resetGround()
        rebuildGarlands()
        rebuildTrees()
    }

    /// Thin deep-blue night band along the top edge only: gives the garland a night sky
    /// to glow against while leaving the working area of the desktop untouched.
    func layoutNightSky() {
        let bandH = max(120, size.height * 0.20)
        let img = NSImage(size: NSSize(width: 4, height: 256), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext,
                  let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                      CGColor(red: 0.03, green: 0.07, blue: 0.20, alpha: 0.0),
                      CGColor(red: 0.04, green: 0.09, blue: 0.24, alpha: 0.10),
                      CGColor(red: 0.05, green: 0.10, blue: 0.28, alpha: 0.30),
                  ] as CFArray, locations: [0, 0.55, 1]) else { return false }
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: r.height), options: [])
            return true
        }
        nightSky.texture = SKTexture(image: img)
        nightSky.size = CGSize(width: size.width, height: bandH)
        nightSky.anchorPoint = CGPoint(x: 0, y: 1)
        nightSky.position = CGPoint(x: 0, y: size.height)
    }

    func resetGround() {
        for b in balls where b.pile === ground { b.drop(vel: .zero) }
        ground?.remove()
        let g = Pile(minX: 0, topY: 0, width: size.width, maxH: Cfg.groundPileMax, parent: world)
        g.allowMoundGrowth = !hasFullscreenApp
        g.body.isHidden = hasFullscreenApp
        g.shade.isHidden = hasFullscreenApp
        g.rim.isHidden = hasFullscreenApp
        ground = g
    }

    func clearAll() {
        while !flakes.isEmpty { recycle(at: flakes.count - 1) }
        for sweeper in sweepers {
            sweeper.node.removeAllActions()
            sweeper.node.removeFromParent()
            sweeper.frostedNode?.removeAllActions()
            sweeper.frostedNode?.removeFromParent()
        }
        sweepers.removeAll()
        groundOutsideDockCrop?.removeFromParent()
        groundOutsideDockCrop = nil
        groundInsideDockCrop?.removeFromParent()
        groundInsideDockCrop = nil
        cleanupActive = false
        cleanupGraceUntil = t
        reindeer?.removeAllActions()
        reindeer?.removeFromParent()
        reindeer = nil
        for g in droppedGifts {
            g.node.removeAllActions()
            g.node.removeFromParent()
        }
        droppedGifts.removeAll()
        cannonRoot.removeAllChildren()
        activeBall = nil
        dragBall = nil
        for b in balls {
            removeDecor(stackOf: b)
            b.node.removeFromParent()
        }
        balls.removeAll()
        for p in piles.values { p.clear() }
        dockPile?.clear()
        ground?.clear()
        for p in piles.values { p.redraw() }
        dockPile?.redraw()
        ground?.redraw()
    }

    // MARK: Flake pool

    func obtain() -> Flake {
        let f = pool.popLast() ?? Flake(texture: tex!)
        world.addChild(f.node)
        flakes.append(f)
        return f
    }

    func recycle(at i: Int) {
        let f = flakes[i]
        f.node.removeFromParent()
        flakes.swapAt(i, flakes.count - 1)
        flakes.removeLast()
        pool.append(f)
    }

    func spawnFlake(y: CGFloat? = nil, burst: Bool = false) {
        let f = obtain()
        let r = CGFloat.random(in: 0...1)
        let li = r < 0.28 ? 0 : (r < 0.62 ? 1 : 2)   // 28% far, 34% middle, 38% near (richer mid/near snow)
        let L = layers[li]
        f.inFront = Cfg.flakesInFront && li == 0 && CGFloat.random(in: 0...1) < Cfg.inFrontFraction
        f.isClump = false
        f.ignoreID = -1
        f.canSettle = false
        f.settleBelowY = .greatestFiniteMagnitude
        f.discardOnLanding = false
        f.size = CGFloat.random(in: L.size) * Cfg.flakeSizeScale
        let speedMul = burst ? rnd(1.15, 1.55) : 1.0
        f.vel = CGVector(dx: burst ? rnd(-35, 35) : 0, dy: -CGFloat.random(in: L.speed) * Cfg.fallSpeed * speedMul)
        f.swayAmp = CGFloat.random(in: L.sway)
        f.swayFreq = rnd(0.6, 1.6)
        f.phase = rnd(0, 6.28)
        f.windFactor = L.wind
        // ~40% overall ❄️ crystal flakes: 75% of near + 35% of middle
        f.sparkle = (li == 2 && CGFloat.random(in: 0...1) < 0.75) || (li == 1 && CGFloat.random(in: 0...1) < 0.35)
        f.node.texture = f.sparkle ? sparkleTex : tex
        f.node.zRotation = f.sparkle ? rnd(0, 1.05) : 0
        f.baseAlpha = CGFloat.random(in: L.alpha)
        // visual size only (physics / pile growth still use f.size): bigger, richer ❄️ crystals
        let visual = f.size * 2.2 * (f.sparkle ? 1.95 : 1.25)
        f.baseVisualSize = visual
        f.node.zPosition = L.z
        let spawnY = y ?? size.height + rnd(2, 30)
        f.node.position = CGPoint(x: rnd(-40, size.width + 40), y: spawnY)
        applyVerticalFade(to: f, atY: spawnY)
    }

    func spawnClump(at p: CGPoint, vel: CGVector, sourceID: Int,
                    canSettle: Bool = false, settleBelowY: CGFloat = .greatestFiniteMagnitude,
                    discardOnLanding: Bool = false) {
        let f = obtain()
        f.isClump = true
        f.sparkle = false
        f.node.texture = tex
        f.node.zRotation = 0
        f.inFront = false
        f.size = rnd(2.5, 5)
        f.vel = vel
        f.ignoreID = sourceID
        f.ignoreUntil = t + 0.35
        f.canSettle = canSettle
        f.settleBelowY = settleBelowY
        f.discardOnLanding = discardOnLanding
        f.node.alpha = 0.95
        f.baseAlpha = 0.95
        let visual = f.size * 2.2
        f.baseVisualSize = visual
        f.node.size = CGSize(width: visual, height: visual)
        f.node.zPosition = 6
        f.node.position = p
    }

    // Turn a pile into falling clumps; vel is the window's velocity, so faster drags fling snow farther
    func release(_ p: Pile, vel: CGVector, id: Int) {
        let fling = CGVector(dx: max(-900, min(900, vel.dx * 0.5)),
                             dy: max(-300, min(500, vel.dy * 0.4)))
        // Snowballs and intact snowmen sitting on this surface drop smoothly onto whatever lies below
        for b in balls where b.pile === p {
            b.drop(vel: CGVector(dx: fling.dx * 0.35 + rnd(-20, 20),
                                 dy: max(-60, min(140, fling.dy * 0.25)) + rnd(10, 45)),
                   keepStack: true, burst: false)
        }
        let total = p.total
        guard total > 0.5 else { p.clear(); return }
        let budget = CGFloat(max(0, Cfg.maxClumps - flakes.count + Cfg.targetFlakes))
        let k = min(1, budget / max(1, total / 3.5))
        for c in 0..<p.count where p.h[c] > 0.6 {
            var amount = p.h[c] / 3.5 * k
            while amount > 0 {
                if amount < 1 && CGFloat.random(in: 0...1) > amount { break }
                spawnClump(at: CGPoint(x: p.colX(c) + rnd(-1.5, 1.5), y: p.topY + rnd(0, p.h[c])),
                           vel: CGVector(dx: fling.dx + rnd(-40, 40), dy: fling.dy + rnd(10, 80)),
                           sourceID: id, canSettle: true, settleBelowY: p.topY)
                amount -= 1
            }
        }
        p.clear()
    }

    // MARK: Per-frame update

    func applyFullscreenSceneVisibility(_ isFS: Bool) {
        if isFS {
            applyDockFrame(nil, error: "全屏应用中程序坞已隐藏", trusted: dockTracker.isTrusted)
            draggedBuddy = nil
            cannonRoot.removeAllChildren()
            cannonRoot.isHidden = true
            for b in buddies {
                b.ladderNode?.removeFromParent()
                b.ladderNode = nil
                b.ladderProgress = -1
                removeParachute(b, floatAway: false)
                b.cannonActiveUntil = -10
                b.falling = false
                b.vx = 0; b.vy = 0; b.wallSide = 0
                b.body.position = .zero; b.body.zRotation = 0; b.pawF.zRotation = 0
                b.root.isHidden = true
            }
            draggedTree = nil
            treeRoot.isHidden = true
            dragBall = nil
            activeBall = nil
            for i in balls.indices.reversed() where balls[i].falling || balls[i].isProjectile {
                removeDecor(stackOf: balls[i])
                balls[i].node.removeFromParent()
                balls.remove(at: i)
            }
            for b in balls { b.node.isHidden = true }
            for i in droppedGifts.indices.reversed() where !droppedGifts[i].resting {
                droppedGifts[i].node.removeAllActions()
                droppedGifts[i].node.removeFromParent()
                droppedGifts.remove(at: i)
            }
            for g in droppedGifts { g.node.isHidden = true }
            if cleanupActive {
                for sw in sweepers {
                    sw.node.removeAllActions(); sw.node.removeFromParent()
                    sw.frostedNode?.removeAllActions(); sw.frostedNode?.removeFromParent()
                }
                sweepers.removeAll()
                groundOutsideDockCrop?.removeFromParent(); groundOutsideDockCrop = nil
                groundInsideDockCrop?.removeFromParent(); groundInsideDockCrop = nil
                cleanupActive = false
            }
            ground?.allowMoundGrowth = false
            ground?.body.isHidden = true
            ground?.shade.isHidden = true
            ground?.rim.isHidden = true
            for i in flakes.indices.reversed() where flakes[i].isClump {
                recycle(at: i)
            }
            for (_, p) in piles { p.remove() }
            piles.removeAll()
            lastRect.removeAll()
            order.removeAll()
            for entry in windowGarlands.values { entry.node.removeFromParent() }
            windowGarlands.removeAll()
            reindeer?.removeAllActions()
            reindeer?.removeFromParent()
            reindeer = nil
            (overlayView ?? view)?.window?.ignoresMouseEvents = true
        } else {
            ground?.allowMoundGrowth = true
            ground?.body.isHidden = false
            ground?.shade.isHidden = false
            ground?.rim.isHidden = false
            cannonRoot.isHidden = false
            for b in buddies { b.root.isHidden = false }
            treeRoot.isHidden = !Cfg.christmasTreesEnabled
            for b in balls { b.node.isHidden = false }
            for g in droppedGifts { g.node.isHidden = false }
            dockAcc = 1.0
            updateDock()
            syncTreeTargets()
        }
    }

    override func update(_ currentTime: TimeInterval) {
        frameCount += 1
        if lastT == 0 { lastT = currentTime }
        let dt = CGFloat(min(currentTime - lastT, 1.0 / 20.0))
        lastT = currentTime
        t += dt
        pollAcc += dt
        if Double(pollAcc) >= Cfg.pollInterval {
            pollWindows(dt: pollAcc)
            pollAcc = 0
        }
        stepGarlands(dt)
        stepFlakes(dt)
        stepSantaGifts(dt)
        if !hasFullscreenApp {
            stepTrees(dt)
            stepBuddies(dt)
        }
        stepMeteor(dt)
        // 跨屏接力：锚点一越过本屏右缘就立刻交给右邻屏接飞，
        // 不再等整段动画（含飞出边距）跑完，消除两块屏之间约 1 秒的空档。
        if let r = reindeer, reindeerDir > 0, !reindeerHandoffFired, let exit = onReindeerExit,
           r.position.x >= size.width {
            reindeerHandoffFired = true
            exit(reindeerSantaThisFlight, santaDropActiveThisFlight, santaFlightCount, reindeerYFrac)
        }
        if !hasFullscreenApp {
            stepDockHoverShake()
        }
        updateMouseCapture()
        if !hasFullscreenApp {
            if Cfg.snowballsEnabled {
                if let b = dragBall { stepDrag(b, dt) } else { updateRolling() }
            } else {
                dragBall = nil
                activeBall = nil
            }
            stepBalls(dt)
        }
        if cleanupActive {
            stepCleanup(dt)
        } else if !hasFullscreenApp {
            cleanupCheckAcc += dt
            if cleanupCheckAcc >= 1.0 {
                cleanupCheckAcc = 0
                if CommandLine.arguments.contains("--diagnostics"), t - lastPlowLogT >= 5 {
                    lastPlowLogT = t
                    let g = ground
                    let full = groundFullness()
                    let mx = g?.h.max() ?? 0
                    let mxCap = g?.caps.max() ?? 0
                    let dirty = localSurfaceDirty()
                    let dockFill = dockPile.map { pileFill($0) } ?? 0
                    print(String(format: "PLOWCHK display=%d autoClear=%d full=%.2f maxH=%.1f maxCap=%.1f since=%.0f interval=%.0f n=%d active=%d local=%d dock=%d dockFill=%.2f sinceLocal=%.0f",
                                 display?.id ?? 0, Cfg.autoClear ? 1 : 0, full, mx, mxCap,
                                 t - lastSweepT, Cfg.sweepInterval, sweepers.count, cleanupActive ? 1 : 0,
                                 dirty ? 1 : 0, dockPile != nil ? 1 : 0, dockFill, t - lastLocalSweepT))
                }
                // 不再单独发局部小推车：Dock / 窗口的雪随跨屏接力大车驶入本屏时一起清
                if Cfg.autoClear && !cleanupActive
                    && (groundFullness() >= Cfg.cleanupThreshold || t - lastSweepT >= Cfg.sweepInterval) {
                    // 地面：多屏时统一由最右屏发车，一路向左跨屏铲过去；单屏/未接线时退回本地清扫
                    if let request = requestPlow {
                        if request() { lastSweepT = t }
                    } else {
                        startCleanup()
                    }
                }
                if allowsAutoReindeer, !cleanupActive, reindeer == nil, t - lastReindeerT >= Cfg.reindeerInterval {
                    startReindeer(fromLeft: true)
                }
            }
        }
    }

    // MARK: Dragging & snowmen

    /// The overlay normally lets every click through. Only while the mouse is over a snowball (or dragging one)
    /// does it catch clicks, so you can grab the ball without clicking the window underneath.
    func giftAt(_ m: CGPoint) -> Int? {
        for i in droppedGifts.indices.reversed() {
            let g = droppedGifts[i]
            guard !g.claimed else { continue }
            let dx = m.x - g.node.position.x
            let dy = m.y - g.node.position.y
            if dx * dx + dy * dy <= 22 * 22 { return i }
        }
        return nil
    }

    func updateMouseCapture() {
        guard let w = (overlayView ?? view)?.window else { return }
        if hasFullscreenApp {
            if !w.ignoresMouseEvents { w.ignoresMouseEvents = true }
            return
        }
        let m = localMouse
        let overPanel = (NSApp.delegate as? AppDelegate)?.isPointOverSettings(NSEvent.mouseLocation) ?? false
        let hitBall = Cfg.snowballsEnabled && ballAt(m) != nil
        let hitBuddy = buddyAt(m) != nil
        let hitGift = giftAt(m) != nil
        let hitTree = treeAt(m) != nil
        let inside = CGRect(origin: .zero, size: size).contains(m)
        let capture = dragBall != nil || draggedBuddy != nil || draggedTree != nil || (inside && !overPanel && (hitBall || hitBuddy || hitGift || hitTree))
        if w.ignoresMouseEvents == capture { w.ignoresMouseEvents = !capture }
    }

    /// The visible, resting snowball under a point (top of a stack first)
    func ballAt(_ m: CGPoint) -> Snowball? {
        var best: Snowball?
        for b in balls where !b.falling && !b.node.isHidden {
            let dx = m.x - b.x, dy = m.y - b.y
            if dx * dx + dy * dy <= (b.r + 2) * (b.r + 2), best == nil || b.y > best!.y { best = b }
        }
        return best
    }

    func above(_ b: Snowball) -> Snowball? { balls.first { $0.below === b } }

    func base(of b: Snowball) -> Snowball {
        var x = b
        while let y = x.below { x = y }
        return x
    }

    /// Balls in a stack from the bottom up
    func stack(from base: Snowball) -> [Snowball] {
        var out = [base]
        while let a = above(out.last!), out.count < 10 { out.append(a) }
        return out
    }

    override func mouseDown(with event: NSEvent) {
        let m = localMouse
        if let buddy = buddyAt(m) {
            removeParachute(buddy, floatAway: false)
            if let ln = buddy.ladderNode { ln.removeFromParent(); buddy.ladderNode = nil }
            buddy.ladderProgress = -1
            buddy.wallSide = 0
            buddy.windowPile = nil
            buddy.falling = false
            buddy.vx = 0
            buddy.vy = 0
            buddy.jellyWobbleT = 0.50
            draggedBuddy = buddy
            buddyDownPos = m
            buddyDragTarget = m
            buddyDragVel = .zero
            buddyDragOffset = CGPoint(x: buddy.x - m.x, y: buddy.y - m.y)
            return
        }
        if let gi = giftAt(m) {
            let g = droppedGifts[gi]
            g.claimed = true
            let gx = g.node.position.x, gy = g.node.position.y
            droppedGifts.remove(at: gi)
            g.node.run(.sequence([.group([.scale(to: 1.5, duration: 0.14), .fadeOut(withDuration: 0.22)]), .removeFromParent()]))
            spawnBurstParticles(at: CGPoint(x: gx, y: gy + 10), hearts: true)
            let prize = makeMiniPrizeNode(kind: Int.random(in: 0...3))
            prize.position = CGPoint(x: gx, y: gy + 10); prize.zPosition = 13; prize.setScale(0.2)
            world.addChild(prize)
            let rise = SKAction.moveBy(x: 0, y: 42, duration: 0.55); rise.timingMode = .easeOut
            prize.run(.sequence([.group([.scale(to: 1.2, duration: 0.25), rise]), .wait(forDuration: 0.9), .fadeOut(withDuration: 0.35), .removeFromParent()]))
            return
        }
        if let tr = treeAt(m) {
            draggedTree = tr
            tr.falling = false
            treeDownPos = m
            treeDragOffset = CGPoint(x: tr.node.position.x - m.x, y: tr.node.position.y - m.y)
            return
        }
        guard Cfg.snowballsEnabled, let b = ballAt(m) else { return }
        if b.below == nil && above(b) != nil {
            // Grabbing the base of a stacked snowman moves the entire snowman together
            b.pile = nil
            b.slideVx = 0
            b.dragging = true
            for (idx, x) in stack(from: b).enumerated() { x.node.zPosition = 8.0 + CGFloat(idx) * 0.3 }
        } else {
            // Grabbing an upper ball unstacks anything above it
            var a = above(b)
            while let x = a {
                a = above(x)
                x.drop(vel: CGVector(dx: rnd(-50, 50), dy: rnd(40, 100)))
            }
            removeDecor(stackOf: b)
            b.pile = nil
            b.below = nil
            b.slideVx = 0
            b.dragging = true
            b.node.zPosition = 8                 // in front while dragging
        }
        dragBall = b
        activeBall = nil
        dragOffset = CGPoint(x: b.x - m.x, y: b.y - m.y)
        dragTarget = m
        dragVel = .zero
    }

    override func mouseDragged(with event: NSEvent) {
        let m = localMouse
        if draggedBuddy != nil {
            buddyDragTarget = m
            return
        }
        if let tr = draggedTree {
            tr.node.position = CGPoint(x: m.x + treeDragOffset.x, y: m.y + treeDragOffset.y)
            return
        }
        dragTarget = m
    }

    override func mouseUp(with event: NSEvent) {
        if let tr = draggedTree {
            draggedTree = nil
            let m = localMouse
            if hypot(m.x - treeDownPos.x, m.y - treeDownPos.y) < 8 {
                triggerTreeTap(tr)
            } else {
                let curP = tr.node.position
                if let dr = dockRect, dr.width > 80,
                   m.x >= dr.minX - 36 && m.x <= dr.maxX + 36 && (m.y >= dr.maxY * 0.42 && curP.y <= dr.maxY + 42) {
                    tr.onDock = true
                    tr.windowPile = nil
                    tr.baseScale = 0.84
                    tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                    let inset: CGFloat = 12
                    let usable = max(10, dr.width - inset * 2)
                    tr.anchorFrac = max(0.0, min(1.0, (m.x - (dr.minX + inset)) / usable))
                    tr.targetX = dr.minX + inset + usable * tr.anchorFrac
                    tr.targetY = dr.maxY + Cfg.dockTopOffset - 1
                    tr.falling = false
                } else {
                    var placedOnWindow = false
                    for item in order {
                        guard let wp = piles[item.id], wp.width > 70,
                              curP.x >= wp.minX + 16 && curP.x <= wp.minX + wp.width - 16,
                              abs(curP.y - wp.topY) < 28,
                              let c = wp.col(at: curP.x), !wp.occ[c] else { continue }
                        tr.onDock = false
                        tr.windowPile = wp
                        tr.windowOffsetX = curP.x - wp.minX
                        tr.baseScale = 0.80
                        tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                        tr.targetX = curP.x
                        tr.targetY = wp.topY - 1
                        tr.falling = false
                        placedOnWindow = true
                        break
                    }
                    if !placedOnWindow {
                        tr.onDock = false
                        tr.windowPile = nil
                        tr.baseScale = 1.12
                        tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                        tr.targetX = max(36, min(size.width - 36, curP.x))
                        tr.targetY = 2
                        tr.anchorFrac = tr.targetX / max(1, size.width)
                        if curP.y > 14 {
                            tr.falling = true; tr.vx = 0; tr.vy = 0; tr.rotVel = 0
                        }
                    }
                }
            }
            return
        }
        if let buddy = draggedBuddy {
            draggedBuddy = nil
            buddy.body.zRotation = 0
            let m = localMouse
            let speed = hypot(buddyDragVel.dx, buddyDragVel.dy)
            if hypot(m.x - buddyDownPos.x, m.y - buddyDownPos.y) < 8 && speed < 90 {
                buddy.y = buddySurfaceBounds(for: buddy).topY
                triggerBuddyReaction(buddy)
            } else if (buddy.x <= 68 || buddy.x >= size.width - 68) && buddy.y > 60 {
                // 拖拽到桌面左/右边缘松手：直接紧紧吸附到屏幕侧面，等一会儿自己跳下来
                attachBuddyToWall(buddy, side: buddy.x < size.width * 0.5 ? -1 : 1)
            } else {
                // 甩飞抛出：带上惯性速度飞往桌面任意上方区域，下落时自动张开圣诞降落伞！
                buddy.prefersDock = false
                buddy.windowPile = nil
                buddy.falling = true
                buddy.vx = max(-950, min(950, buddyDragVel.dx * 0.62))
                buddy.vy = max(-550, min(880, buddyDragVel.dy * 0.62))
                buddy.jellyWobbleT = 0.58
            }
            return
        }
        guard let b = dragBall else { return }
        dragBall = nil
        b.dragging = false
        if above(b) == nil, let target = stackTarget(for: b) {
            b.below = target
            b.vel = .zero
            let st = stack(from: base(of: b))
            for (i, x) in st.enumerated() { x.node.zPosition = 6.5 + CGFloat(i) * 0.3 }
            if st.count == 3 { makeSnowman(st) }
        } else {
            for (idx, x) in stack(from: b).enumerated() { x.node.zPosition = 6.5 + CGFloat(idx) * 0.3 }
            // Let go: drops intact (even a full snowman) and lands on any lower window / Dock / ground
            b.drop(vel: CGVector(dx: max(-600, min(600, dragVel.dx * 0.5)),
                                 dy: max(-400, min(400, dragVel.dy * 0.5))),
                   keepStack: true, burst: false)
        }
    }

    func stepDrag(_ b: Snowball, _ dt: CGFloat) {
        let target = CGPoint(x: dragTarget.x + dragOffset.x, y: dragTarget.y + dragOffset.y)
        if dt > 0 {
            let v = CGVector(dx: (target.x - b.x) / dt, dy: (target.y - b.y) / dt)
            // Frame-rate independent exponential smoothing (matches 60Hz feel on 120Hz ProMotion)
            let blend = 1 - pow(0.7, dt * 60)
            dragVel = CGVector(dx: dragVel.dx * (1 - blend) + v.dx * blend,
                               dy: dragVel.dy * (1 - blend) + v.dy * blend)
        }
        b.specks.zRotation -= (target.x - b.x) / b.r
        b.x = target.x
        b.y = target.y
        lastMouse = localMouse
    }

    /// A ball dropped just above another ball (that isn't already a full snowman) gets stacked on it
    func stackTarget(for b: Snowball) -> Snowball? {
        var best: Snowball?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for c in balls where c !== b && !c.falling && !c.dragging && !c.node.isHidden {
            guard above(c) == nil, stack(from: base(of: c)).count < 3 else { continue }
            let dx = abs(b.x - c.x), dy = b.y - c.y
            guard dx < c.r * 0.9 + b.r * 0.3, dy > 0, dy < c.r + b.r + 30 else { continue }
            if dx < bestDist { best = c; bestDist = dx }
        }
        return best
    }

    func removeDecor(stackOf b: Snowball) {
        for x in stack(from: base(of: b)) {
            x.decor?.removeFromParent()
            x.decor = nil
        }
    }

    /// Three stacked balls become a snowman: face and scarf on the head, buttons and stick arms on the body
    func makeSnowman(_ st: [Snowball]) {
        let body = st[1], head = st[2]
        removeDecor(stackOf: head)
        let R = head.r

        let h = SKNode()
        h.zPosition = 0.5
        for sx in [-1.0, 1.0] as [CGFloat] {
            let eye = SKShapeNode(circleOfRadius: max(1, R * 0.09))
            eye.fillColor = NSColor(calibratedWhite: 0.08, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: sx * R * 0.3, y: R * 0.22)
            h.addChild(eye)
        }
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: R * 0.02, y: R * 0.06))
        nose.addLine(to: CGPoint(x: R * 0.75, y: -R * 0.04))
        nose.addLine(to: CGPoint(x: R * 0.02, y: -R * 0.12))
        nose.closeSubpath()
        let carrot = SKShapeNode(path: nose)
        carrot.fillColor = NSColor(calibratedRed: 0.96, green: 0.52, blue: 0.13, alpha: 1)
        carrot.strokeColor = .clear
        h.addChild(carrot)
        for k in 0..<5 {
            let a = CGFloat.pi * (1.2 + 0.15 * CGFloat(k))
            let dot = SKShapeNode(circleOfRadius: max(0.7, R * 0.05))
            dot.fillColor = NSColor(calibratedWhite: 0.1, alpha: 1)
            dot.strokeColor = .clear
            dot.position = CGPoint(x: cos(a) * R * 0.42, y: sin(a) * R * 0.42 - R * 0.05)
            h.addChild(dot)
        }
        let red = NSColor(calibratedRed: 0.82, green: 0.16, blue: 0.18, alpha: 1)
        let scarf = SKShapeNode(rect: CGRect(x: -R * 0.85, y: -R * 0.98, width: R * 1.7, height: R * 0.3),
                                cornerRadius: R * 0.12)
        scarf.fillColor = red
        scarf.strokeColor = .clear
        h.addChild(scarf)
        let tail = SKShapeNode(rect: CGRect(x: R * 0.3, y: -R * 1.55, width: R * 0.28, height: R * 0.7),
                               cornerRadius: R * 0.08)
        tail.fillColor = red
        tail.strokeColor = .clear
        tail.zRotation = -0.15
        h.addChild(tail)

        // Cute little top hat
        let hatDark = NSColor(calibratedWhite: 0.14, alpha: 1)
        let brim = SKShapeNode(rectOf: CGSize(width: R * 1.55, height: max(2.2, R * 0.22)), cornerRadius: R * 0.08)
        brim.fillColor = hatDark
        brim.strokeColor = .clear
        brim.position = CGPoint(x: 0, y: R * 0.88)
        h.addChild(brim)
        let crown = SKShapeNode(rectOf: CGSize(width: R * 1.0, height: R * 0.85), cornerRadius: R * 0.1)
        crown.fillColor = hatDark
        crown.strokeColor = .clear
        crown.position = CGPoint(x: 0, y: R * 1.32)
        h.addChild(crown)
        let band = SKShapeNode(rectOf: CGSize(width: R * 1.02, height: max(1.6, R * 0.18)))
        band.fillColor = red
        band.strokeColor = .clear
        band.position = CGPoint(x: 0, y: R * 1.03)
        h.addChild(band)

        head.node.addChild(h)
        head.decor = h
        Stats.shared.addSnowman()

        let B = body.r
        let bd = SKNode()
        bd.zPosition = 0.5
        for k in 0..<3 {
            let btn = SKShapeNode(circleOfRadius: max(0.8, B * 0.07))
            btn.fillColor = NSColor(calibratedWhite: 0.08, alpha: 1)
            btn.strokeColor = .clear
            btn.position = CGPoint(x: 0, y: B * (0.35 - 0.33 * CGFloat(k)))
            bd.addChild(btn)
        }
        let brown = NSColor(calibratedRed: 0.42, green: 0.28, blue: 0.16, alpha: 1)
        for sx in [-1.0, 1.0] as [CGFloat] {
            let arm = CGMutablePath()
            arm.move(to: CGPoint(x: sx * B * 0.85, y: B * 0.15))
            arm.addLine(to: CGPoint(x: sx * B * 1.75, y: B * 0.65))
            arm.move(to: CGPoint(x: sx * B * 1.4, y: B * 0.45))
            arm.addLine(to: CGPoint(x: sx * B * 1.55, y: B * 0.85))
            let stick = SKShapeNode(path: arm)
            stick.strokeColor = brown
            stick.lineWidth = max(1.2, B * 0.09)
            stick.lineCap = .round
            bd.addChild(stick)
        }
        body.node.addChild(bd)
        body.decor = bd
    }

    // MARK: Snowballs

    /// Is the mouse inside the snow band of this pile (a bit below the edge up to a bit above the snow)?
    func mouseOver(_ p: Pile, _ m: CGPoint) -> Bool {
        guard let c = p.col(at: m.x), !p.occ[c] else { return false }
        return m.y >= p.topY - 6 && m.y <= p.topY + p.h[c] + 14
    }

    /// Which snow surface is the mouse hovering over? Dock first, then windows front to back, then the ground.
    func surfaceUnderMouse(_ m: CGPoint) -> Pile? {
        // Hovering over a snowball counts as hovering over the snow it sits on. Without this, a big ball
        // stops rolling as soon as the cursor rises above the thin snow band, which makes pushing jerky.
        for b in balls where !b.falling && !b.dragging && !b.node.isHidden && b.below == nil {
            guard let p = b.pile, abs(m.x - b.x) < b.r + 8 else { continue }
            if m.y >= p.topY - 6 && m.y <= p.topY + 2 * b.r + 8 { return p }
        }
        if let d = dockPile, mouseOver(d, m) { return d }
        if let dr = dockRect, dr.contains(m) { return nil }
        for item in order {
            if let p = piles[item.id], mouseOver(p, m) { return p }
            if item.rect.contains(m) { return nil }      // over a window's content
        }
        if let g = ground, mouseOver(g, m) { return g }
        return nil
    }

    func updateRolling() {
        let m = localMouse     // display-local logical points
        let dx = m.x - lastMouse.x
        lastMouse = m
        guard CGRect(origin: .zero, size: size).contains(m) else { activeBall = nil; return }

        // If cursor is actively pushing a ball across a window/Dock edge, keep the push alive past the rim
        let p: Pile
        if let cur = activeBall, let cp = cur.pile, !cur.falling, above(cur) == nil,
           abs(m.y - cp.topY) < max(42, cur.r * 2 + 12), abs(m.x - (cur.x - dx)) < cur.r + 36 {
            p = cp
        } else if let found = surfaceUnderMouse(m) {
            p = found
        } else {
            activeBall = nil
            return
        }
        guard abs(dx) > 0.2 else { return }

        // Keep rolling the current ball, pick up a resting one under the mouse, or start a new one
        if let b = activeBall, b.pile === p, above(b) == nil, abs(b.x - (m.x - dx)) < b.r + 32 {
            // keep it
        } else if let b = balls.first(where: { !$0.falling && $0.pile === p && abs($0.x - m.x) < $0.r + 10 }) {
            guard above(b) == nil else { activeBall = nil; return }   // don't roll the bottom of a snowman
            activeBall = b
        } else if let c = p.col(at: m.x), !p.occ[c], p.h[c] > 1.5 {
            let b = Snowball(body: ballTex!, specks: speckTex!)
            b.x = m.x
            b.pile = p
            b.y = p.topY + b.r - 1.5
            b.layout()
            world.addChild(b.node)
            balls.append(b)
            activeBall = b
            trimBalls()
        } else {
            activeBall = nil
            return
        }
        guard let b = activeBall else { return }

        let oldX = b.x
        if p === ground {
            let lo = p.minX + b.r, hi = p.minX + p.width - b.r
            let newX = lo < hi ? min(max(m.x, lo), hi) : b.x
            let moved = newX - b.x
            guard abs(moved) > 0.01 else { return }
            roll(b, on: p, to: newX)
            push(from: b, oldX: oldX, dir: moved > 0 ? 1 : -1, on: p)
        } else {
            // Window & Dock surfaces: allow rolling right off the left/right edges!
            let rollX = min(max(m.x, p.minX - 2), p.minX + p.width + 2)
            let moved = rollX - b.x
            let dir: CGFloat = abs(moved) > 0.01 ? (moved > 0 ? 1 : -1) : (dx > 0 ? 1 : -1)
            if abs(moved) > 0.01 {
                roll(b, on: p, to: rollX)
                push(from: b, oldX: oldX, dir: dir, on: p)
            }
            if m.x < p.minX + 1 || m.x > p.minX + p.width - 1 {
                let offLeft = m.x < p.minX + 1
                b.x = offLeft ? (p.minX - 2) : (p.minX + p.width + 2)
                activeBall = nil
                let vx = max(-220, min(220, dx * 20)) + (offLeft ? -45 : 45)
                b.drop(vel: CGVector(dx: vx, dy: 8), keepStack: true, burst: false)
            }
        }
    }

    /// Roll a ball to newX: it picks up snow from the columns it passes over and grows
    func roll(_ b: Snowball, on p: Pile, to newX: CGFloat) {
        let moved = newX - b.x
        guard abs(moved) > 0.01 else { return }
        if b.r < Cfg.ballMaxRadius {
            var collected: CGFloat = 0
            let from = min(b.x, newX) - b.r * 0.8
            let to = max(b.x, newX) + b.r * 0.8
            let frac = min(0.6, 0.6 * abs(moved) / (1.6 * b.r))
            if let c0 = p.col(at: max(from, p.minX)), let c1 = p.col(at: min(to, p.minX + p.width - 0.1)), c0 <= c1 {
                for c in c0...c1 where !p.occ[c] {
                    let take = p.h[c] * frac
                    p.h[c] -= take
                    collected += take
                }
                p.dirty = true
            }
            // Ball area grows by the snow area it picked up
            let area = CGFloat.pi * b.r * b.r + collected * Cfg.colW * 0.8
            b.r = min(Cfg.ballMaxRadius, (area / .pi).squareRoot())
        }
        b.x = newX
        b.specks.zRotation -= moved / b.r     // roll
    }

    /// The moving ball pushes any ball it touches in front of it; that ball can push the next one, and so on.
    /// A ball pushed past the end of a surface falls off.
    func push(from b: Snowball, oldX: CGFloat, dir: CGFloat, on p: Pile) {
        // Look for balls ahead of where the pusher *was*: after a fast mouse move it may already have
        // jumped past a ball, and that ball must still be pushed instead of being passed through.
        let ahead = balls
            .filter { $0 !== b && !$0.falling && !$0.dragging && $0.below == nil && $0.pile === p && ($0.x - oldX) * dir > 0 }
            .sorted { abs($0.x - oldX) < abs($1.x - oldX) }
        var pusher = b
        for o in ahead {
            let need = pusher.x + dir * (pusher.r + o.r)     // where o must be to just touch the pusher
            guard (need - o.x) * dir > 0 else { break }       // not touching: the chain stops here
            let lo = p === ground ? (p.minX + o.r) : p.minX
            let hi = p === ground ? (p.minX + p.width - o.r) : (p.minX + p.width)
            if need < lo || need > hi {
                o.x = need
                o.drop(vel: CGVector(dx: dir * 140, dy: 25), keepStack: true, burst: false)
            } else {
                roll(o, on: p, to: need)
            }
            pusher = o
        }
    }

    func trimBalls() {
        while balls.count > Cfg.maxBalls,
              let i = balls.firstIndex(where: { !$0.falling && !$0.dragging && $0.decor == nil && $0 !== activeBall }) {
            balls[i].node.removeFromParent()
            balls.remove(at: i)
        }
    }

    /// 隔壁屏飞来的炮弹雪球：在本屏边缘按相同速度/尺寸接上，水平位置严格连续（两屏物理相邻）
    /// - offsetX: 球心越过交界的距离（px），对面屏据此把球放回边缘外沿，杜绝"闪一下"
    /// - yFraction: 高度比例而非绝对 y —— 主屏 1112、扩展屏 960，直接搬 y 会跳
    func receiveCrossScreenSnowball(offsetX: CGFloat, yFraction: CGFloat, vel: CGVector,
                                    radius: CGFloat, enteringFromLeft: Bool) {
        guard Cfg.snowballsEnabled, let bt = ballTex, let st = speckTex else { return }
        let b = Snowball(body: bt, specks: st)
        b.isProjectile = true
        b.r = max(6, radius)
        b.x = enteringFromLeft ? offsetX : size.width - offsetX
        b.y = max(20, min(size.height - 20, yFraction * size.height))
        b.layout()
        b.drop(vel: vel, keepStack: false, burst: true)
        world.addChild(b.node)
        balls.append(b)
        trimBalls()
        if CommandLine.arguments.contains("--diagnostics") {
            print(String(format: "BALL_CROSS display=%d from=%@ x=%.0f y=%.0f vx=%.0f vy=%.0f",
                         display?.id ?? 0, enteringFromLeft ? "left" : "right",
                         b.x, b.y, vel.dx, vel.dy))
        }
        // 穿过镜像边框的瞬间撒一点雪雾，像"确实飞过去了"
        spawnBurstParticles(at: CGPoint(x: b.x, y: b.y), hearts: false)
    }

    func shatterStack(_ baseBall: Snowball, on p: Pile) {
        let st = stack(from: base(of: baseBall))
        removeDecor(stackOf: baseBall)
        for (idx, part) in st.enumerated() {
            if idx == 0 {
                splat(part, on: p)
            } else {
                poof(part)
            }
            part.below = nil
            part.pile = nil
            if part !== baseBall {
                part.markedForRemoval = true
            }
        }
    }

    func stepBalls(_ dt: CGFloat) {
        var i = balls.count - 1
        while i >= 0 {
            let b = balls[i]
            if b.markedForRemoval {
                b.node.removeFromParent()
                balls.remove(at: i)
                i -= 1
                continue
            }
            var gone = false
            if b.falling {
                if (b.burstOnLand || b.isProjectile), b.decor != nil {
                    b.decor?.removeFromParent(); b.decor = nil
                }
                b.node.zPosition = 6.5
                let prevBottom = b.y - b.r
                b.vel.dy -= Cfg.gravity * dt
                b.x += b.vel.dx * dt
                b.y += b.vel.dy * dt
                if b.decor == nil && above(b) == nil {
                    b.specks.zRotation -= b.vel.dx * dt / b.r
                }
                if b.vel.dy < 0, let p = landingSurface(x: b.x, from: prevBottom, to: b.y - b.r) {
                    let fallDist = b.dropStartY - (p.topY + b.r)
                    let shouldShatter: Bool = {
                        if b.burstOnLand || b.isProjectile { return true }
                        if p === ground { return true }
                        if p === dockPile { return fallDist > 95 || abs(b.vel.dy) > 250 }
                        return false
                    }()
                    if shouldShatter {
                        shatterStack(b, on: p)
                        gone = true
                    } else if above(b) == nil, b.decor == nil,
                              let target = stackTarget(for: b),
                              abs(target.y - (p.topY + target.r)) < 60 {
                        // Rolled off a higher window directly onto another resting snowball -> stack!
                        b.falling = false
                        b.pile = nil
                        b.below = target
                        b.vel = .zero
                        let st = stack(from: base(of: b))
                        for (idx, x) in st.enumerated() { x.node.zPosition = 6.5 + CGFloat(idx) * 0.3 }
                        if st.count == 3 { makeSnowman(st) }
                    } else {
                        // Rolled/dropped onto a window below (or gently set on Dock): land intact!
                        b.falling = false
                        b.pile = p
                        b.slideVx = max(-170, min(170, b.vel.dx * 0.42))
                        b.vel = .zero
                        b.y = p.topY + b.r - 1.5
                        for (idx, x) in stack(from: b).enumerated() { x.node.zPosition = 6.5 + CGFloat(idx) * 0.3 }
                        for _ in 0..<5 {
                            spawnClump(at: CGPoint(x: b.x + rnd(-b.r, b.r), y: p.topY + 2),
                                       vel: CGVector(dx: rnd(-70, 70), dy: rnd(30, 100)),
                                       sourceID: -3, discardOnLanding: true)
                        }
                    }
                } else if b.isProjectile, Cfg.christmasTreesEnabled, let hitTree = treeAt(CGPoint(x: b.x, y: b.y)) {
                    // 雪球砸中圣诞树：溅起雪雾并晃动圣诞树
                    triggerTreeTap(hitTree)
                    poof(b)
                    gone = true
                } else if b.isProjectile, let hitSnowman = balls.first(where: { $0 !== b && !$0.falling && $0.decor != nil && hypot(b.x - $0.x, b.y - $0.y) < $0.r + b.r + 4 }) {
                    // 炮弹雪球砸中雪人：震散雪人并爆开雪雾
                    for part in stack(from: base(of: hitSnowman)) {
                        removeDecor(stackOf: part)
                        part.drop(vel: CGVector(dx: rnd(-120, 120), dy: rnd(90, 210)), keepStack: false, burst: true)
                    }
                    poof(b)
                    gone = true
                } else if b.isProjectile, let hitBuddy = buddies.first(where: { $0 !== b.shooter && !$0.falling && $0.wallSide == 0 && t - $0.lastShotT > 0.7 && abs(b.x - $0.x) < 22 && abs(b.y - ($0.y + 18)) < 26 }) {
                    // 炮弹雪球打中其他卡通伙伴：惊跳冒星花！
                    hitBuddy.vy = 200
                    hitBuddy.falling = true
                    spawnBurstParticles(at: CGPoint(x: hitBuddy.x, y: hitBuddy.y + 30), hearts: false)
                    poof(b)
                    gone = true
                    if CommandLine.arguments.contains("--diagnostics") {
                        print("BALL_HIT display=\(display?.id ?? 0) vx=\(Int(b.vel.dx))")
                    }
                    // 从隔壁屏飞来的雪球砸中：被砸的一方有机会架炮隔空还击
                    if abs(b.vel.dx) > 40 {
                        counterFire(afterHit: hitBuddy, incomingDir: b.vel.dx > 0 ? 1 : -1)
                    }
                } else if b.isProjectile, b.x > size.width, b.y > 14, b.y < size.height - 14, let nb = neighborRight {
                    // 炮弹雪球飞出右缘：同一颗球交给右邻屏接着飞，位置与速度严格连续
                    nb.receiveCrossScreenSnowball(offsetX: b.x - size.width,
                                                  yFraction: b.y / max(1, size.height),
                                                  vel: b.vel, radius: b.r, enteringFromLeft: true)
                    gone = true
                } else if b.isProjectile, b.x < 0, b.y > 14, b.y < size.height - 14, let nb = neighborLeft {
                    // 炮弹雪球飞出左缘：交给左邻屏，从它的右缘接上
                    nb.receiveCrossScreenSnowball(offsetX: -b.x,
                                                  yFraction: b.y / max(1, size.height),
                                                  vel: b.vel, radius: b.r, enteringFromLeft: false)
                    gone = true
                } else if b.y < -b.r * 2 || b.x < -100 || b.x > size.width + 100 {
                    gone = true
                }
            } else if b.dragging {
                // position is set by stepDrag
            } else if let under = b.below {
                if !balls.contains(where: { $0 === under }) {
                    b.drop(vel: .zero, keepStack: false, burst: false)
                } else {
                    b.x = under.x
                    b.y = under.y + under.r + b.r * 0.82   // stays stacked even while base falls/slides/drags
                    b.node.isHidden = under.node.isHidden
                }
            } else if let p = b.pile {
                if abs(b.slideVx) > 2 {
                    let nextX = b.x + b.slideVx * dt
                    if above(b) == nil && b.decor == nil { b.specks.zRotation -= (nextX - b.x) / b.r }
                    b.x = nextX
                    b.slideVx *= max(0, 1 - 6.5 * dt)
                } else {
                    b.slideVx = 0
                }
                if p !== ground && (b.x < p.minX || b.x > p.minX + p.width) {
                    // Rolled past the edge of a window or Dock onto whatever is below
                    b.drop(vel: CGVector(dx: b.slideVx, dy: 5), keepStack: true, burst: false)
                } else {
                    if p === ground {
                        b.x = min(max(b.x, p.minX + b.r), p.minX + p.width - b.r)
                    }
                    if let c = p.col(at: b.x) {
                        b.node.isHidden = p.occ[c]     // hidden behind a window in front
                    } else {
                        b.node.isHidden = true
                    }
                    b.y = p.topY + b.r - 1.5           // sits slightly sunk into the snow
                }
            } else {
                b.drop(vel: .zero)                 // lost its support (e.g. the ball below was removed)
            }
            if gone {
                b.node.removeFromParent()
                balls.remove(at: i)
            } else {
                b.layout()
            }
            i -= 1
        }
        // Clean up any upper snowman balls marked for removal when their base shattered this frame
        for j in balls.indices.reversed() where balls[j].markedForRemoval {
            balls[j].node.removeFromParent()
            balls.remove(at: j)
        }
        // Sync upper tiers of stacked snowmen in bottom-up order so they never lag 1 frame behind a moving/falling base
        for baseBall in balls where baseBall.below == nil && above(baseBall) != nil {
            var cur = baseBall
            while let nxt = above(cur) {
                nxt.x = cur.x
                nxt.y = cur.y + cur.r + nxt.r * 0.82
                nxt.node.isHidden = cur.node.isHidden
                nxt.layout()
                cur = nxt
            }
        }
    }

    /// First surface a falling ball hits between two heights: the Dock, then window tops (front to back),
    /// then the bottom of the screen. Returns nil if it hits nothing this frame.
    func landingSurface(x: CGFloat, from top: CGFloat, to bottom: CGFloat) -> Pile? {
        func crosses(_ p: Pile) -> Bool {
            guard let c = p.col(at: x), !p.occ[c] else { return false }
            let s = p.surface(c)
            return top >= s && bottom < s
        }
        if let d = dockPile, crosses(d) { return d }
        for item in order {
            if let p = piles[item.id], crosses(p) { return p }
        }
        // The ground catches everything that reaches the bottom, even where a window covers it
        if let g = ground, let c = g.col(at: x), bottom < g.surface(c) { return g }
        return nil
    }

    /// A falling ball bursts where it lands: its snow becomes a mound on that surface, plus a puff of powder
    func splat(_ b: Snowball, on p: Pile) {
        if let c0 = p.col(at: b.x) {
            let snow = CGFloat.pi * b.r * b.r * 0.7 / Cfg.colW     // ball area -> total column height
            let half = max(2, Int(b.r * 1.4 / Cfg.colW))
            var sum: CGFloat = 0
            for o in -half...half { sum += 1 - abs(CGFloat(o)) / CGFloat(half + 1) }
            for o in -half...half {
                let i = c0 + o
                guard i >= 0, i < p.count, !p.occ[i] else { continue }
                let w = (1 - abs(CGFloat(o)) / CGFloat(half + 1)) / sum
                p.h[i] = min(p.caps[i], p.h[i] + snow * w)
            }
            p.dirty = true
        }
        for _ in 0..<min(14, Int(b.r * 0.6) + 2) {
            spawnClump(at: CGPoint(x: b.x + rnd(-b.r, b.r), y: b.y - b.r * 0.5 + rnd(0, b.r * 0.5)),
                       vel: CGVector(dx: b.vel.dx * 0.2 + rnd(-90, 90), dy: rnd(60, 180)),
                       sourceID: -3)
        }
    }

    /// A falling snowball bursts into loose snow when it hits the ground
    func poof(_ b: Snowball) {
        let n = min(40, Int(b.r * 1.6))
        for _ in 0..<n {
            spawnClump(at: CGPoint(x: b.x + rnd(-b.r, b.r), y: b.y + rnd(-b.r * 0.5, b.r * 0.5)),
                       vel: CGVector(dx: b.vel.dx * 0.3 + rnd(-90, 90), dy: rnd(40, 170)),
                       sourceID: -3, discardOnLanding: true)
        }
    }

    // Read all window frames (macOS origin is top-left, SpriteKit is bottom-left, so flip y)
    func pollWindows(dt: CGFloat, windows suppliedWindows: [[String: Any]]? = nil, displays suppliedDisplays: [DisplayGeometry]? = nil) {
        // Display bounds in the same top-left global coordinates CGWindowBounds uses,
        // so each window is size-checked against the screen it actually sits on
        let myDisplay = display.quartzFrame
        let displays = (suppliedDisplays ?? DisplayGeometry.current()).map { $0.quartzFrame }
        var newOrder: [(id: Int, rect: CGRect)] = []
        var newOccluders: [(rawIdx: Int, rect: CGRect)] = []
        var newRawIdx: [Int: Int] = [:]
        var newBackdrops: Set<Int> = []
        var foundFullscreen = false
        var menuBarVisible = false
        var dockWindowOnScreen = false
        if runningAppCache.count > 96 {
            runningAppCache = runningAppCache.filter { !$0.value.isTerminated }
        }
        do {
            let info = suppliedWindows ?? DesktopWindows.snapshot()
            // 先检查主屏顶部菜单栏与程序坞层是否处于显示状态（原生全屏空间下无 Dock 窗口，菜单栏也会在刘海下隐退或收起，可精准区分全屏应用与桌面）
            for w in info {
                guard let layerN = w[kCGWindowLayer as String] as? NSNumber,
                      let bd = w[kCGWindowBounds as String] as? NSDictionary,
                      let b = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
                let onscreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? true
                let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
                let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
                let layer = layerN.intValue
                if onscreen && layer == 24 && alpha >= 0.5 && owner == "Window Server" && b.intersects(myDisplay) && b.minY <= myDisplay.minY + 2 {
                    menuBarVisible = true
                } else if onscreen && layer == 20 && (owner == "Dock" || owner == "程序坞") && b.intersects(myDisplay) {
                    dockWindowOnScreen = true
                }
            }
            for (rawIdx, w) in info.enumerated() {
                guard let layerN = w[kCGWindowLayer as String] as? NSNumber,
                      let pidN = w[kCGWindowOwnerPID as String] as? NSNumber, pidN.int32Value != myPID,
                      let numN = w[kCGWindowNumber as String] as? NSNumber,
                      let bd = w[kCGWindowBounds as String] as? NSDictionary,
                      let b = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
                if let onscreen = w[kCGWindowIsOnscreen as String] as? Bool, !onscreen { continue }
                if let store = w[kCGWindowStoreType as String] as? NSNumber, store.intValue == 0 { continue }
                let alpha = (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
                if alpha < 0.05 || b.width < 80 || b.height < 40 { continue }
                // Windows living on another display never collect snow in this overlay
                if !b.intersects(myDisplay) { continue }

                let pid = pidN.int32Value
                let app: NSRunningApplication? = {
                    if let cached = runningAppCache[pid], !cached.isTerminated { return cached }
                    if let fresh = NSRunningApplication(processIdentifier: pid) {
                        runningAppCache[pid] = fresh
                        return fresh
                    }
                    runningAppCache.removeValue(forKey: pid)
                    return nil
                }()
                if let app = app, (app.isTerminated || app.isHidden) { continue }

                let bid = app?.bundleIdentifier ?? ""
                let bidLower = bid.lowercased()
                let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
                let layer = layerN.intValue
                let flippedRect = display.localRect(b)

                let isSystemChrome = bid == "com.apple.dock" || bid == "com.apple.controlcenter"
                    || bid == "com.apple.notificationcenterui" || bid == "com.apple.screencaptureui"
                    || bid == "com.apple.WindowManager" || bid == "com.apple.systemuiserver"
                    || bid.contains("wallpaper")
                    || owner == "Dock" || owner == "程序坞" || owner == "Wallpaper" || owner == "Window Server"
                    || owner == "screencaptureui" || owner == "Screenshot" || owner == "截屏"
                    || owner == "WindowManager" || owner == "ControlCenter" || owner == "控制中心"
                    || owner == "NotificationCenter" || owner == "通知中心"
                if isSystemChrome { continue }

                let isQuickLook = bidLower.contains("quicklook") || owner.contains("QuickLook")
                // Floating panels (including Finder Spacebar QLPreviewPanel at layer 3) and QuickLook windows
                // never get snow or garlands on top, but always occlude normal windows behind them!
                if isQuickLook || (layer > 0 && layer <= 19) {
                    if layer >= 0 && layer <= 19 && alpha >= 0.15 && b.width >= 100 && b.height >= 60 {
                        newOccluders.append((rawIdx: rawIdx, rect: flippedRect))
                    }
                    continue
                }
                guard layer == 0 else { continue }
                // Only standard foreground apps (.regular) get window snow & garlands (filters XPC / input-method / helper shells across macOS 13–27+)
                if let app = app, app.activationPolicy != .regular { continue }

                func overlap(_ d: CGRect) -> CGFloat {
                    let i = d.intersection(b)
                    return i.isNull ? 0 : i.width * i.height
                }
                let host = displays.max(by: { overlap($0) < overlap($1) }) ?? myDisplay
                // 刘海屏（Notch MacBook）原生全屏窗口在相机刘海下方约 35~38pt 展开（如 1710×1072），贴底且顶部接近菜单栏高度，需一并识别为全屏应用
                let notchSafeTop = max(56.0, host.height * 0.055)
                let reachesBottom = b.maxY >= host.maxY - 2.0
                let reachesTop = abs(b.minY - host.minY) <= notchSafeTop
                let isNativeFullscreen = host == myDisplay && b.width >= host.width * 0.99 && reachesBottom && reachesTop
                    && (b.height >= host.height * 0.99 || (!menuBarVisible && !dockWindowOnScreen))
                if isNativeFullscreen {
                    let isFinderDesktop = (bid == "com.apple.finder" || owner == "Finder" || owner == "访达") && menuBarVisible
                    if !isFinderDesktop {
                        foundFullscreen = true
                        newOccluders.append((rawIdx: rawIdx, rect: flippedRect))
                    }
                    continue
                }
                // Maximized desktop windows still have a visible titlebar/top edge.
                // Only native fullscreen windows above are excluded from window snow.
                let wid = numN.intValue
                if b.width >= host.width * 0.92 && b.height >= host.height * 0.85 { newBackdrops.insert(wid) }
                if flippedRect.maxY > 0 && flippedRect.maxY <= size.height {
                    newOrder.append((id: wid, rect: flippedRect))
                }
                newRawIdx[wid] = rawIdx
                newOccluders.append((rawIdx: rawIdx, rect: flippedRect))
            }
        }

        if foundFullscreen {
            newOrder.removeAll()
            newRawIdx.removeAll()
        }

        if foundFullscreen != hasFullscreenApp {
            hasFullscreenApp = foundFullscreen
            onFullscreenChange?(foundFullscreen)
            applyFullscreenSceneVisibility(foundFullscreen)
        }

        // During a Space switch the whole list swaps out at once; departing windows
        // vanish silently (no snow burst) and arriving ones must not look "dragged"
        let spaceSwitching = t < spaceGraceUntil

        // Closed / minimized windows (or Snow on Windows disabled): drop snow
        let alive = Cfg.snowOnWindows ? Set(newOrder.map { $0.id }) : Set<Int>()
        for (id, pile) in piles where !alive.contains(id) {
            if !spaceSwitching { release(pile, vel: .zero, id: id) }
            pile.remove()
            piles[id] = nil
            lastRect[id] = nil
        }

        if Cfg.snowOnWindows {
            // 紧贴窗口顶部左右圆角肩部内缘，避免积雪与底层蓝灰阴影悬空凸出窗口圆角
            let winInset: CGFloat
            if #available(macOS 26.0, *) {
                winInset = 10.0
            } else {
                winInset = 6.5
            }
            for item in newOrder {
                let id = item.id, r = item.rect
                let pileMinX = max(0, r.minX + winInset)
                let pileMaxX = min(size.width, r.maxX - winInset)
                guard pileMaxX > pileMinX else { continue }
                let pileW = pileMaxX - pileMinX
                if let pile = piles[id], let old = lastRect[id] {
                    if spaceSwitching {
                        pile.minX = pileMinX
                        pile.topY = r.maxY
                    } else if abs(old.width - r.width) > 0.5 || abs(pile.width - pileW) > 0.5 {
                        // Width changed: drop the snow and start a new pile
                        release(pile, vel: .zero, id: id)
                        pile.remove()
                        piles[id] = Pile(minX: pileMinX, topY: r.maxY, width: pileW, maxH: Cfg.windowPileMax, parent: world)
                    } else if abs(old.minX - r.minX) > 0.3 || abs(old.maxY - r.maxY) > 0.3 {
                        // Window dragged: fling the snow off
                        let v = CGVector(dx: (r.minX - old.minX) / dt, dy: (r.maxY - old.maxY) / dt)
                        pile.minX = pileMinX
                        pile.topY = r.maxY
                        release(pile, vel: v, id: id)
                        // Fast window yank or buddy/gift/tree stranded past the edge: drop onto whatever is below
                        let speed = hypot(v.dx, v.dy)
                        for buddy in buddies where buddy.windowPile === pile && !buddy.falling {
                            if buddy.x < pileMinX + 12 || buddy.x > pileMinX + pileW - 12 || speed > 260 {
                                buddy.windowPile = nil
                                buddy.falling = true
                                buddy.vx = max(-220, min(220, v.dx * 0.25))
                                buddy.vy = max(0, min(160, v.dy * 0.2))
                            }
                        }
                        for g in droppedGifts where g.resting && g.restingPile === pile {
                            if g.node.position.x < pileMinX + 6 || g.node.position.x > pileMinX + pileW - 6 || speed > 220 {
                                g.resting = false
                                g.bounced = false
                                g.restingPile = nil
                                g.node.isHidden = false
                                g.vel = CGVector(dx: max(-180, min(180, v.dx * 0.2)), dy: 20)
                            }
                        }
                        for tr in trees where !tr.falling && !tr.removing && tr.windowPile === pile {
                            if speed > 320 {
                                tr.windowPile = nil
                                tr.node.isHidden = false
                                tr.falling = true
                                tr.vx = max(-160, min(160, v.dx * 0.2))
                                tr.vy = 40
                            }
                        }
                    }
                } else {
                    piles[id] = Pile(minX: pileMinX, topY: r.maxY, width: pileW, maxH: Cfg.windowPileMax, parent: world)
                }
                lastRect[id] = r
            }
        }
        order = Cfg.snowOnWindows ? newOrder : []
        frontOccluders = newOccluders
        orderRawIdx = newRawIdx
        backdropWindowIDs = newBackdrops

        // 鼠标靠近底部程序坞时加密轮询（~11Hz），让 Dock 放大时圣诞树与积雪丝滑跟随
        dockAcc += dt
        let dockPollInterval: CGFloat = CGRect(origin: .zero, size: size).contains(localMouse) && localMouse.y < 150 ? 0.09 : 0.45
        if dockAcc >= dockPollInterval {
            dockAcc = 0
            if Cfg.snowOnDock || Cfg.christmasTreesEnabled || Cfg.dockBuddyEnabled { updateDock() }
        }

        computeOcclusion()
        syncWindowGarlands()
        for p in piles.values { p.redraw() }
        dockPile?.redraw()
        ground?.redraw()
    }

    func updateDock() {
        if !Cfg.preciseDock {
            applyDockFrame(estimatedDockFrame(), error: "", trusted: DockTracker.shared.isTrusted)
            return
        }
        dockTracker.fetchFrame { [weak self] f, err, trusted in
            guard let self = self else { return }
            self.applyDockFrame(f, error: err, trusted: trusted)
        }
    }

    /// 关闭"精确贴合 Dock"时的兜底区域：居中、宽度按 Dock 配置估算、高度取系统保留区（全局左上原点坐标）
    func estimatedDockFrame() -> CGRect? {
        let reserved = display.visibleFrame.minY - display.frame.minY
        guard reserved > 10 else { return nil }   // 没有程序坞的副屏没有保留区，不估算
        let h = reserved
        let w = Self.estimateFullDockWidth(screenWidth: display.frame.width)
        let gx = display.frame.minX + (display.frame.width - w) / 2
        let gy = display.primaryTop - display.frame.minY - h
        return CGRect(x: gx, y: gy, width: w, height: h)
    }

    func applyDockFrame(_ f: CGRect?, error: String, trusted: Bool) {
        guard Cfg.snowOnDock || Cfg.christmasTreesEnabled || Cfg.dockBuddyEnabled else { return }
        let dockBelongsHere = f.map { display.ownsDock($0) } ?? false
        let mouseInside = CGRect(origin: .zero, size: size).contains(localMouse)
        let autoHiddenOffscreen = DockTracker.isAutoHideEnabled() && (!mouseInside || localMouse.y > 96)
        let effectiveF: CGRect? = (hasFullscreenApp || autoHiddenOffscreen || !dockBelongsHere) ? nil : f
        var r: CGRect? = nil
        var glass: CGRect? = nil
        let estimated = false
        var status: String
        if let f = effectiveF {
            // f 是外层 Dock 毛玻璃胶囊区域（顶部左上原点坐标），转换为场景左下原点坐标
            let local = display.localRect(f)
            let rawBottomY = local.minY
            let rawTopY = local.maxY
            var glassTopY = rawTopY - 4.0
            do {
                let reserved = display.visibleFrame.minY - display.frame.minY
                if reserved > 10 && reserved <= rawTopY + 2 {
                    glassTopY = reserved - 4.0
                }
            }
            let glassBottomY = max(5.0, rawBottomY + 5.0)
            if f.width > f.height && rawBottomY < 40 && glassTopY > 12 {
                let gRect = CGRect(x: local.minX, y: glassBottomY, width: f.width, height: max(12, glassTopY - glassBottomY))
                // 鼠标悬停在 Dock 上触发图标放大时，若未开启“Dock 放大震落积雪”，保持积雪宽度稳定不裁边
                if !Cfg.dockHoverDropSnow, dockRect != nil, dockGlassRect != nil {
                    let m = localMouse
                    if gRect.insetBy(dx: -36, dy: -26).contains(m) {
                        return
                    }
                }
                glass = gRect
                // 顶部积雪内收紧贴两侧圆角肩部：完整覆盖最左 Finder 与最右废纸篓/最小化窗口，同时绝不悬空
                let snowInset: CGFloat
                if #available(macOS 26.0, *) {
                    snowInset = 8.0
                } else {
                    snowInset = 6.5
                }
                r = CGRect(x: gRect.minX + snowInset, y: gRect.minY,
                           width: max(60, gRect.width - snowInset * 2), height: gRect.height)
                status = "已精准定位 x=\(Int(gRect.minX)) 宽度=\(Int(gRect.width)) 顶部=\(Int(gRect.maxY))"
            } else {
                status = "已忽略（不在屏幕底部或已自动隐藏），区域 = \(f)"
            }
        } else {
            status = hasFullscreenApp ? "已隐藏（全屏应用中）" : (autoHiddenOffscreen ? "已隐藏（自动隐藏程序坞）" : "未找到：\(error)")
        }
        // Log only when the status changes, so the terminal doesn't get flooded
        let key = status.components(separatedBy: " x=").first ?? status
        if key != lastDockStatus {
            print("❄︎ 程序坞：" + status)
            lastDockStatus = key
        }
        if estimated != dockIsEstimated {
            dockIsEstimated = estimated
            onDockStatusChange?()
        }
        if let old = dockRect, let r = r,
           abs(old.minX - r.minX) < 0.5, abs(old.width - r.width) < 0.5, abs(old.maxY - r.maxY) < 0.5,
           (Cfg.snowOnDock == (dockPile != nil)) {
            dockGlassRect = glass
            return
        }
        if dockRect == nil && r == nil && (dockPile == nil || !Cfg.snowOnDock) {
            dockGlassRect = nil
            return
        }
        // Dock 尺寸变化（应用放大/打开新应用）：若进入全屏则静默隐藏 Dock 积雪与雪球，否则按配置震散或平滑保留
        let prevDockPile = dockPile
        if let p = prevDockPile {
            if hasFullscreenApp || autoHiddenOffscreen || t < spaceGraceUntil {
                for j in balls.indices.reversed() where base(of: balls[j]).pile === p {
                    removeDecor(stackOf: balls[j])
                    balls[j].node.removeFromParent()
                    balls.remove(at: j)
                }
            } else if Cfg.dockHoverDropSnow || r == nil || !Cfg.snowOnDock {
                // 震落全部 Dock 积雪以及停在 Dock 上的所有雪球与雪人（含三层雪人上层球）
                let shakeVel = Cfg.dockHoverDropSnow ? CGVector(dx: rnd(-70, 70), dy: 210) : .zero
                for b in balls where !b.falling && !b.dragging && base(of: b).pile === p {
                    removeDecor(stackOf: b)
                    b.drop(vel: CGVector(dx: rnd(-115, 115), dy: rnd(130, 250)))
                }
                release(p, vel: shakeVel, id: SnowScene.dockID)
            }
            p.remove()
            dockPile = nil
        }
        dockRect = r
        dockGlassRect = glass
        if r == nil && (groundOutsideDockCrop != nil || groundInsideDockCrop != nil) {
            for idx in sweepers.indices where sweepers[idx].frostedNode != nil {
                let swNode = sweepers[idx].node
                swNode.removeFromParent()
                swNode.zPosition = 500
                world.addChild(swNode)
                sweepers[idx].frostedNode?.removeFromParent()
                sweepers[idx].frostedNode = nil
                sweepers[idx].frostedWave = nil
            }
            groundOutsideDockCrop?.removeFromParent()
            groundOutsideDockCrop = nil
            groundInsideDockCrop?.removeFromParent()
            groundInsideDockCrop = nil
        }
        computeOcclusion()
        if let r = r, Cfg.snowOnDock {
            let newPile = Pile(minX: r.minX, topY: r.maxY + Cfg.dockTopOffset, width: r.width,
                               maxH: Cfg.dockPileMax, parent: world)
            if !Cfg.dockHoverDropSnow, let oldP = prevDockPile {
                newPile.copySnow(from: oldP)
                for b in balls where b.pile === oldP {
                    b.pile = newPile
                    b.y = newPile.topY + b.r - 1.5
                    b.x = max(newPile.minX + b.r, min(newPile.minX + newPile.width - b.r, b.x))
                    b.layout()
                }
            }
            dockPile = newPile
            if prevDockPile == nil {
                for buddy in buddies where buddy.prefersDock && buddy.windowPile == nil && !buddy.falling && buddy.wallSide == 0 {
                    buddy.x = max(newPile.minX + 18, min(newPile.minX + newPile.width - 18, buddy.x))
                    buddy.y = newPile.topY
                    buddy.root.position = CGPoint(x: buddy.x, y: buddy.y)
                }
            }
        }
        if trees.isEmpty { rebuildTrees() } else { syncTreeTargets() }
    }

    /// 根据系统 com.apple.dock 配置与当前运行中普通应用数，精确估算整条 Dock 的实际宽度（免辅助功能权限即可覆盖全宽）
    static func estimateFullDockWidth(screenWidth: CGFloat) -> CGFloat {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let tileSize = CGFloat((dock?.object(forKey: "tilesize") as? Double) ?? 52)
        let showRecents = (dock?.object(forKey: "show-recents") as? Bool) ?? true
        let persApps = (dock?.array(forKey: "persistent-apps") as? [[String: Any]]) ?? []
        let persOthers = (dock?.array(forKey: "persistent-others") as? [[String: Any]]) ?? []
        let recentApps = showRecents ? ((dock?.array(forKey: "recent-apps") as? [[String: Any]]) ?? []) : []

        var knownBundles = Set<String>(["com.apple.finder"])
        for item in persApps + recentApps {
            if let td = item["tile-data"] as? [String: Any], let bid = td["bundle-identifier"] as? String {
                knownBundles.insert(bid)
            }
        }
        var extraRunning = 0
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let bid = app.bundleIdentifier, !knownBundles.contains(bid) {
                extraRunning += 1
                knownBundles.insert(bid)
            }
        }
        let totalTiles = 1 + persApps.count + recentApps.count + extraRunning + persOthers.count + 1
        let seps = (recentApps.count + extraRunning > 0) ? 2 : 1
        // 严格对齐 macOS Dock 胶囊顶面宽度（覆盖到两侧圆角边缘，不悬空）
        let rawW = CGFloat(max(6, totalTiles)) * (tileSize + 6.4) + CGFloat(seps) * 14.0 + 22.0
        return max(340, min(screenWidth - 40, rawW))
    }

    // Parts of a window top hidden behind a front window get no snow and aren't drawn
    func computeOcclusion() {
        for item in order {
            guard let p = piles[item.id] else { continue }
            let myRaw = orderRawIdx[item.id] ?? Int.max
            for c in 0..<p.count {
                let pt = CGPoint(x: p.colX(c), y: p.topY + 1)
                var o = pt.x < 0 || pt.x > size.width || pt.y > size.height
                if !o {
                    for occ in frontOccluders {
                        if occ.rawIdx >= myRaw { break }
                        if occ.rect.contains(pt) { o = true; break }
                    }
                }
                if o != p.occ[c] {
                    p.occ[c] = o
                    if o { p.h[c] = 0 }
                    p.dirty = true
                }
            }
        }
        if let g = ground {
            let newGap: (minX: CGFloat, maxX: CGFloat, maxH: CGFloat)? = {
                guard let gr = dockGlassRect ?? dockRect else { return nil }
                return (gr.minX, gr.maxX, max(5.5, gr.minY + 0.5))
            }()
            let gapChanged = (g.dockGapZone == nil) != (newGap == nil)
                || (g.dockGapZone != nil && newGap != nil && (abs(g.dockGapZone!.minX - newGap!.minX) > 0.5 || abs(g.dockGapZone!.maxX - newGap!.maxX) > 0.5))
            if gapChanged {
                g.dockGapZone = newGap
                g.caps = (0..<g.count).map { i in
                    let edgeDist = min(CGFloat(i) + 0.5, CGFloat(g.count - i) - 0.5) * Cfg.colW
                    let t = min(1, edgeDist / (g.maxH * 2.2))
                    return g.maxH * t.squareRoot()
                }
                g.applyDockGapCap()
            }
            for c in 0..<g.count {
                let x = g.colX(c)
                let pt = CGPoint(x: x, y: 1)
                var o = false
                for item in order where !backdropWindowIDs.contains(item.id) && item.rect.contains(pt) { o = true; break }
                if o != g.occ[c] {
                    g.occ[c] = o
                    if o { g.h[c] = 0 }
                    g.dirty = true
                }
            }
        }
    }

    /// Shrinks & softens falling flakes as they descend below the top 25% sky band (45% size & alpha at bottom)
    @inline(__always) func applyVerticalFade(to f: Flake, atY y: CGFloat) {
        let hNorm = max(0, min(1, y / max(1, size.height)))
        let fadeT = min(1, hNorm / 0.75)
        let factor = 0.45 + 0.55 * fadeT
        let vis = f.baseVisualSize * factor
        f.node.size = CGSize(width: vis, height: vis)
        let tw: CGFloat = f.sparkle ? (0.62 + 0.38 * sin(t * 4.2 + f.phase * 3.0)) : 1.0
        f.node.alpha = f.baseAlpha * factor * tw
    }

    func rescaleFlakeSpeeds(from oldSpeed: CGFloat, to newSpeed: CGFloat) {
        guard oldSpeed > 0.01 else { return }
        let ratio = newSpeed / oldSpeed
        for f in flakes where !f.isClump {
            f.vel.dy *= ratio
        }
    }

    func stepFlakes(_ dt: CGFloat) {
        // A few sines at different frequencies add up to gusty wind, scaled by snow intensity + user windBias
        let gust = (14 * sin(t * 0.11) + 9 * sin(t * 0.37 + 1.3) + 6 * sin(t * 0.9 + 0.4)) * Cfg.gustScale
        let wind = Cfg.windBias * 150 + gust
        var normal = 0
        var i = flakes.count - 1
        while i >= 0 {
            let f = flakes[i]
            var p = f.node.position
            let prevY = p.y

            if f.isClump {
                f.vel.dy -= Cfg.gravity * dt
                f.vel.dx *= max(0, 1 - 1.2 * dt)
                p.x += (f.vel.dx + Cfg.windBias * 55) * dt
                p.y += f.vel.dy * dt
            } else {
                let sway = sin(t * f.swayFreq + f.phase) * f.swayAmp
                p.x += (wind * f.windFactor + sway) * dt
                p.y += f.vel.dy * dt
                if p.x < -40 { p.x += size.width + 80 } else if p.x > size.width + 40 { p.x -= size.width + 80 }
            }

            var gone = false
            let deposit = !f.discardOnLanding && (f.canSettle || (!cleanupActive && t >= cleanupGraceUntil))
            func canLand(on pile: Pile) -> Bool {
                !f.canSettle || pile.topY < f.settleBelowY - 0.5
            }
            func ignores(_ id: Int) -> Bool {
                f.isClump && f.ignoreID == id && (f.canSettle || t < f.ignoreUntil)
            }
            if !hasFullscreenApp && p.y < prevY {
                // The Dock is always in front of every window, so check it first
                if let d = dockPile, canLand(on: d), let c = d.col(at: p.x), !ignores(SnowScene.dockID) {
                    let s = d.surface(c)
                    if prevY >= s && p.y < s {
                        if deposit {
                            d.add(at: c, amount: (f.isClump ? 1.6 : f.size * 0.16) * Cfg.dockGain)
                            // 随风飘入 Dock 底部与桌面之间的缝隙，让缝隙与两侧地面同步均匀积起一层薄雪
                            if !f.isClump, let g = ground, let gc = g.col(at: p.x), !g.occ[gc] {
                                g.add(at: gc, amount: f.size * 0.15)
                            }
                        }
                        if !f.isClump { Stats.shared.addFlakeLanded() }
                        gone = true
                    }
                }
                // Then check window tops, front to back
                if !gone { for item in order {
                    // Keep most snow passing in front of a maximized backdrop to
                    // reach smaller foreground windows; use the front snow layer
                    // to accumulate on the backdrop's own visible titlebar.
                    if backdropWindowIDs.contains(item.id) ? !f.inFront : f.inFront { continue }
                    guard let pile = piles[item.id] else { continue }
                    if !canLand(on: pile) || ignores(item.id) { continue }
                    guard let c = pile.col(at: p.x), !pile.occ[c] else { continue }
                    let s = pile.surface(c)
                    if prevY >= s && p.y < s {
                        if deposit { pile.add(at: c, amount: f.isClump ? 1.6 : f.size * 0.16) }
                        if !f.isClump { Stats.shared.addFlakeLanded() }
                        gone = true
                        break
                    }
                } }
                // Finally the bottom of the screen (outside Dock)
                if !gone, let g = ground, canLand(on: g), let c = g.col(at: p.x), p.y < g.surface(c) {
                    if deposit && !g.occ[c] { g.add(at: c, amount: f.isClump ? 1.6 : f.size * 0.12) }
                    if !f.isClump { Stats.shared.addFlakeLanded() }
                    gone = true
                }
            }
            let landed = gone
            if !gone {
                // Flakes that fall "behind" a window disappear
                if !f.inFront && !f.canSettle {
                    for item in order where !backdropWindowIDs.contains(item.id) && item.rect.contains(p) { gone = true; break }
                }
                if p.y < -20 { gone = true }
                if f.isClump && (p.x < -80 || p.x > size.width + 80) { gone = true }
            }

            if gone {
                if landed && f.sparkle && !f.isClump {
                    spawnSnowGlint(at: CGPoint(x: p.x, y: p.y + 1))
                }
                recycle(at: i)
            } else {
                if !f.isClump {
                    applyVerticalFade(to: f, atY: p.y)
                    if f.sparkle { f.node.zRotation += dt * 0.5 }
                }
                f.node.position = p
                if !f.isClump { normal += 1 }
            }
            i -= 1
        }

        // Top up flakes (max 14 per frame so switching to blizzard fills the sky quickly)
        if snowfallEnabled {
            let deficit = min(14, Cfg.effectiveTargetFlakes - normal)
            if deficit > 0 { for _ in 0..<deficit { spawnFlake() } }
        }
    }

    /// Small warm-gold flash where a crystal flake touches the snow (capped so it stays cheap).
    func spawnSnowGlint(at pt: CGPoint) {
        guard activeGlints < 24, let bt = bulbTex else { return }
        activeGlints += 1
        let g = SKSpriteNode(texture: bt)
        g.size = CGSize(width: 14, height: 14)
        g.color = NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.42, alpha: 1)
        g.colorBlendFactor = 1
        g.blendMode = .add
        g.alpha = 0.9
        g.setScale(0.35)
        g.position = pt
        g.zPosition = 5.3
        world.addChild(g)
        g.run(.sequence([
            .group([.scale(to: 1.15, duration: 0.18), .fadeAlpha(to: 0.75, duration: 0.18)]),
            .group([.scale(to: 0.6, duration: 0.5), .fadeOut(withDuration: 0.5)]),
            .removeFromParent(),
        ])) { [weak self] in self?.activeGlints -= 1 }
    }
}
