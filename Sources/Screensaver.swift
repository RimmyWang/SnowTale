import Cocoa
import SpriteKit
import Metal
import QuartzCore

// MARK: - Transparent full-screen window + menu bar icon

/// Lets the very first click reach the scene even though this app is never the active app
final class OverlaySKView: SKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class OverlayWindow: NSPanel {
    // Stop macOS from pushing the window below the menu bar
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 设置面板：非激活面板，不抢前台焦点；置于雪景之上（无原生弹出菜单层级冲突）
final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 🎄 温馨圣诞木屋实景屏保（真实电影级壁炉圣诞树摄影 + 暖金彩灯虚化呼吸 + 炉火微光 + 景深飘雪 + 现代锁屏倒计时）

final class AuroraScreensaverScene: SKScene {
    private var t: CGFloat = 0
    private var lastT: TimeInterval = 0
    private(set) var frameCount = 0   // 仅诊断用：统计每块屏实际渲染了多少帧
    // wind：每片自己的水平漂移速度（有正有负，长期均值为 0），否则整屏雪会被恒定风向一路推到一侧
    private var flakes: [(node: SKNode, vy: CGFloat, drift: CGFloat, phase: CGFloat, rotSpd: CGFloat, wind: CGFloat)] = []
    private var bokehLights: [(node: SKSpriteNode, baseAlpha: CGFloat, speed: CGFloat, phase: CGFloat)] = []
    private var indoorMotes: [(node: SKSpriteNode, baseX: CGFloat, vy: CGFloat, phase: CGFloat)] = []
    private var fireGlow: SKSpriteNode?
    private var santaCooldown: CGFloat = 1.6
    private var santaDirection: CGFloat = 1   // 已弃用：雪橇固定从左往右飞（跨屏接力才连得起来）
    private var sleighNode: SKNode?
    private var sleighTrailAcc: CGFloat = 0
    private var softTex: SKTexture?
    private var crystalTex: SKTexture?

    override func didMove(to view: SKView) { prepare() }

    /// 仅诊断用：雪花 x 分布直方图（按屏宽分 10 段），用来确认满屏铺开还是挤在一侧
    var snowReport: String {
        guard !flakes.isEmpty, size.width > 0 else { return "empty" }
        var buckets = [Int](repeating: 0, count: 10)
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        for f in flakes {
            let x = f.node.position.x
            minX = min(minX, x); maxX = max(maxX, x)
            buckets[max(0, min(9, Int(x / size.width * 10)))] += 1
        }
        let sx = flakes.prefix(8).map { "\(Int($0.node.position.x))/\(Int($0.node.position.y))/\(String(format: "%.1f", $0.wind))" }.joined(separator: " ")
        return "w=\(Int(size.width)) min=\(Int(minX)) max=\(Int(maxX)) h=\(buckets.map(String.init).joined(separator: ",")) s=[\(sx)]"
    }

    private var prepared = false
    /// SKRenderer 不经过 SKView，所以场景搭建单独抽出来显式调用一次
    func prepare() {
        guard !prepared else { return }
        prepared = true
        backgroundColor = NSColor(calibratedRed: 0.05, green: 0.04, blue: 0.03, alpha: 1)
        softTex = makeSoftRadialTexture()
        crystalTex = makeCrystalFlakeTexture()
        buildCozyHomeBackdrop()
        buildWarmBokehAndFireGlow()
        buildCozySnowAndMotes()
    }

    private func makeSoftRadialTexture() -> SKTexture {
        let s = 64
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let cols = [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0.44),
                        CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.36, 1]) {
                let c = CGPoint(x: rect.midX, y: rect.midY)
                ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: rect.width * 0.5, options: [])
            }
            return true
        }
        return SKTexture(image: img)
    }

    private func makeCrystalFlakeTexture() -> SKTexture {
        let s: CGFloat = 48
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: s * 0.5, y: s * 0.5)
            ctx.setStrokeColor(CGColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 0.92))
            ctx.setLineCap(.round)
            for i in 0..<6 {
                ctx.saveGState()
                ctx.rotate(by: CGFloat(i) * (.pi / 3.0))
                ctx.setLineWidth(1.8)
                ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: 0, y: 18)); ctx.strokePath()
                ctx.setLineWidth(1.3)
                ctx.move(to: CGPoint(x: 0, y: 10)); ctx.addLine(to: CGPoint(x: -5.5, y: 14.5))
                ctx.move(to: CGPoint(x: 0, y: 10)); ctx.addLine(to: CGPoint(x: 5.5, y: 14.5))
                ctx.strokePath()
                ctx.restoreGState()
            }
            return true
        }
        return SKTexture(image: img)
    }

    private func buildCozyHomeBackdrop() {
        var bgImg: NSImage? = nil
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("screensaver_bg.jpg"),
           FileManager.default.fileExists(atPath: resURL.path) {
            bgImg = NSImage(contentsOf: resURL)
        } else {
            let devPath = FileManager.default.currentDirectoryPath + "/assets/screensaver_bg.jpg"
            if FileManager.default.fileExists(atPath: devPath) { bgImg = NSImage(contentsOfFile: devPath) }
        }
        if let img = bgImg {
            let tex = SKTexture(image: img)
            let sp = SKSpriteNode(texture: tex)
            let imgAspect = img.size.width / max(1, img.size.height)
            let scrAspect = size.width / max(1, size.height)
            if scrAspect > imgAspect {
                sp.size = CGSize(width: size.width, height: size.width / imgAspect)
            } else {
                sp.size = CGSize(width: size.height * imgAspect, height: size.height)
            }
            sp.position = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            sp.zPosition = 0
            addChild(sp)
            // 极克制的缓慢电影级推拉感
            sp.run(.repeatForever(.sequence([
                .scale(to: 1.045, duration: 28),
                .scale(to: 1.000, duration: 28),
            ])))
        }
    }

    /// 贴合实拍木屋圣诞树彩灯与火炉微光的柔和虚化光斑呼吸
    private func buildWarmBokehAndFireGlow() {
        guard let st = softTex else { return }

        // 火炉玻璃门内暖橘火光呼吸（画面中左下方）
        let fg = SKSpriteNode(texture: st)
        fg.size = CGSize(width: size.width * 0.16, height: size.height * 0.18)
        fg.position = CGPoint(x: size.width * 0.44, y: size.height * 0.42)
        fg.color = NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.14, alpha: 1)
        fg.colorBlendFactor = 1.0
        fg.blendMode = .add
        fg.alpha = 0.24
        fg.zPosition = 4
        addChild(fg)
        fireGlow = fg

        // 圣诞树区域散落的暖金虚化光斑呼吸（中右圣诞树轮廓 + 右侧窗边串灯）
        let spots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.64, 0.82, 46, 0.26), (0.68, 0.72, 62, 0.28), (0.61, 0.66, 54, 0.24),
            (0.73, 0.62, 66, 0.28), (0.66, 0.54, 58, 0.26), (0.76, 0.50, 72, 0.24),
            (0.58, 0.52, 52, 0.22), (0.93, 0.42, 68, 0.24), (0.96, 0.34, 54, 0.22),
        ]
        for (idx, s) in spots.enumerated() {
            let orb = SKSpriteNode(texture: st)
            orb.size = CGSize(width: s.2, height: s.2)
            orb.position = CGPoint(x: size.width * s.0, y: size.height * s.1)
            orb.color = idx % 3 == 0 ? NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.56, alpha: 1)
                                     : NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.36, alpha: 1)
            orb.colorBlendFactor = 1.0
            orb.blendMode = .add
            orb.alpha = s.3
            orb.zPosition = 5
            addChild(orb)
            bokehLights.append((orb, s.3, 1.3 + CGFloat(idx % 4) * 0.4, CGFloat(idx) * 1.1))
        }
    }

    private func buildCozySnowAndMotes() {
        guard let st = softTex else { return }
        // 梦幻微光尘粒 + 轻柔前景漂浮雪花
        for i in 0..<24 {
            let m = SKSpriteNode(texture: st)
            let sz = CGFloat.random(in: 4.5...11.0)
            m.size = CGSize(width: sz, height: sz)
            m.color = i % 2 == 0 ? NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.58, alpha: 1)
                                 : NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.38, alpha: 1)
            m.colorBlendFactor = 1.0; m.blendMode = .add
            m.alpha = CGFloat.random(in: 0.16...0.40)
            let bx = CGFloat.random(in: size.width * 0.05...size.width * 0.95)
            m.position = CGPoint(x: bx, y: CGFloat.random(in: size.height * 0.08...size.height * 0.88))
            m.zPosition = 12
            addChild(m)
            indoorMotes.append((m, bx, CGFloat.random(in: 6...15), CGFloat.random(in: 0...6.28)))
        }
        // 柔和飘雪与六瓣晶花点缀（三层景深：近层大而虚、中景主雪、远层细碎）
        for i in 0..<180 {
            let layer = i % 3
            let sz: CGFloat = layer == 0 ? CGFloat.random(in: 3.5...7.0) : (layer == 1 ? CGFloat.random(in: 9.0...16.0) : CGFloat.random(in: 22...42))
            let sp = SKSpriteNode(texture: st)
            sp.size = CGSize(width: sz, height: sz)
            sp.alpha = layer == 0 ? CGFloat.random(in: 0.24...0.44) : (layer == 1 ? CGFloat.random(in: 0.36...0.62) : CGFloat.random(in: 0.20...0.36))
            sp.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height))
            sp.zPosition = 15 + CGFloat(layer)
            addChild(sp)
            flakes.append((sp, CGFloat.random(in: 20...50), CGFloat.random(in: 8...22), CGFloat.random(in: 0...6.28), 0, CGFloat.random(in: -6...6)))
        }
        if let ct = crystalTex {
            for _ in 0..<36 {
                let sz = CGFloat.random(in: 20...36)
                let sp = SKSpriteNode(texture: ct)
                sp.size = CGSize(width: sz, height: sz)
                sp.alpha = CGFloat.random(in: 0.30...0.58)
                sp.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: CGFloat.random(in: 0...size.height))
                sp.zPosition = 18
                addChild(sp)
                flakes.append((sp, CGFloat.random(in: 22...36), CGFloat.random(in: 10...22), CGFloat.random(in: 0...6.28), CGFloat.random(in: -0.9...0.9), CGFloat.random(in: -6...6)))
            }
        }
    }

    // MARK: 金色雪橇：最左屏起飞 → 飞出右缘交给右邻屏 → 飞出最右屏才结束

    /// 仅最左屏自动生成，其余屏只等接力（否则每块屏各飞各的）
    var allowsAutoSleigh = true
    /// 飞出本屏右缘时回调：(高度比例, 速度 pt/s, 波动相位)
    var onSleighExit: ((CGFloat, CGFloat, CGFloat) -> Void)?

    private var sleighSpeed: CGFloat = 0
    private var sleighBaseY: CGFloat = 0
    private let sleighAmp: CGFloat = 24     // 所有屏必须一致，交接时高度/斜率才连续
    private var sleighPhase: CGFloat = 0

    private func makeGoldenSleighNode() -> SKNode {
        let root = SKNode()
        root.zPosition = 14
        root.setScale(0.70)
        root.xScale = 0.70

        let goldStroke = NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.64, alpha: 0.85)
        let goldFill = NSColor(calibratedRed: 0.18, green: 0.13, blue: 0.08, alpha: 0.68)

        let sleighP = CGMutablePath()
        sleighP.move(to: CGPoint(x: -50, y: -5)); sleighP.addLine(to: CGPoint(x: -6, y: -5))
        sleighP.addQuadCurve(to: CGPoint(x: 4, y: 2), control: CGPoint(x: 4, y: -5))
        let runner = SKShapeNode(path: sleighP); runner.strokeColor = goldStroke; runner.lineWidth = 1.8
        root.addChild(runner)
        // 滑板柔光：宽淡描边垫底（原 lineWidth 1.8 + glowWidth 2.0，不用 glowWidth）
        let runnerHalo = SKShapeNode(path: sleighP)
        runnerHalo.strokeColor = goldStroke.withAlphaComponent(0.20)
        runnerHalo.lineWidth = 5.6
        runnerHalo.zPosition = -0.1
        root.addChild(runnerHalo)

        let bodyP = CGMutablePath()
        bodyP.move(to: CGPoint(x: -46, y: -1)); bodyP.addQuadCurve(to: CGPoint(x: -40, y: 15), control: CGPoint(x: -48, y: 10))
        bodyP.addLine(to: CGPoint(x: -22, y: 10)); bodyP.addQuadCurve(to: CGPoint(x: -4, y: 13), control: CGPoint(x: -10, y: 6))
        bodyP.addLine(to: CGPoint(x: -8, y: -1)); bodyP.closeSubpath()
        let sb = SKShapeNode(path: bodyP); sb.fillColor = goldFill; sb.strokeColor = goldStroke; sb.lineWidth = 1.5
        root.addChild(sb)

        let santaP = CGPoint(x: -17, y: 18)
        let santaHd = SKShapeNode(circleOfRadius: 5.5); santaHd.position = santaP
        santaHd.fillColor = goldStroke; santaHd.strokeColor = .clear
        root.addChild(santaHd)
        // 头部柔光晕：复用 softTex 径向纹理精灵（原 glowWidth 2.0 → 总半径约 7.5）
        if let st = softTex {
            let halo = makeGlowSprite(texture: st, color: goldStroke,
                                      size: CGSize(width: 22, height: 22), alpha: 0.5)
            halo.position = santaP; halo.zPosition = -0.1
            root.addChild(halo)
        }

        let rein = CGMutablePath(); rein.move(to: CGPoint(x: -12, y: 13))
        for i in 0..<4 {
            let rx = CGFloat(22 + i * 26), ry = CGFloat(4 + (i % 2) * 4)
            rein.addLine(to: CGPoint(x: rx - 2, y: ry + 4))
            let deer = SKNode(); deer.position = CGPoint(x: rx, y: ry)
            let torso = SKShapeNode(ellipseOf: CGSize(width: 16, height: 8))
            torso.fillColor = goldFill; torso.strokeColor = goldStroke; torso.lineWidth = 1.4
            deer.addChild(torso)
            let lp = CGMutablePath()
            lp.move(to: CGPoint(x: 5, y: 2)); lp.addLine(to: CGPoint(x: 10, y: 9)); lp.addLine(to: CGPoint(x: 14, y: 8))
            lp.move(to: CGPoint(x: 9, y: 9)); lp.addLine(to: CGPoint(x: 7, y: 15))
            lp.move(to: CGPoint(x: -6, y: -3)); lp.addLine(to: CGPoint(x: -11, y: -9))
            lp.move(to: CGPoint(x: 5, y: -3)); lp.addLine(to: CGPoint(x: 11, y: -8))
            let limbs = SKShapeNode(path: lp); limbs.strokeColor = goldStroke; limbs.lineWidth = 1.4; limbs.lineCap = .round
            deer.addChild(limbs)
            if i == 3 {
                let noseP = CGPoint(x: 15, y: 8)
                let redNose = NSColor(calibratedRed: 1.0, green: 0.24, blue: 0.24, alpha: 1)
                let nose = SKShapeNode(circleOfRadius: 2.5); nose.position = noseP
                nose.fillColor = redNose; nose.strokeColor = .clear
                deer.addChild(nose)
                // 红鼻柔光晕：复用 softTex 径向纹理精灵（原 glowWidth 5.0 → 总半径约 7.5）
                if let st = softTex {
                    let halo = makeGlowSprite(texture: st, color: redNose,
                                              size: CGSize(width: 15, height: 15), alpha: 0.7)
                    halo.position = noseP; halo.zPosition = -0.1
                    deer.addChild(halo)
                }
            }
            deer.run(.repeatForever(.sequence([.moveBy(x: 0, y: 3, duration: 0.32), .moveBy(x: 0, y: -3, duration: 0.32)])))
            root.addChild(deer)
        }
        let rLine = SKShapeNode(path: rein); rLine.strokeColor = NSColor(calibratedRed: 1, green: 0.90, blue: 0.56, alpha: 0.55); rLine.lineWidth = 1.0
        root.addChild(rLine)

        return root
    }

    /// 起飞（本屏左侧外 / 接力时从本屏左缘外一点点接上）
    private func launchSleigh(startX: CGFloat, yFraction: CGFloat, speed: CGFloat, phase: CGFloat) {
        guard sleighNode == nil else { return }
        let root = makeGoldenSleighNode()
        sleighSpeed = speed
        sleighPhase = phase
        // 用当前相位反推基准线：交接那一帧 y 与竖直速度都严格连续，不会跳一下
        let offset = sin(phase) * sleighAmp
        sleighBaseY = size.height * yFraction - offset
        root.position = CGPoint(x: startX, y: sleighBaseY + offset)
        addChild(root)
        sleighNode = root
        sleighTrailAcc = 0
        if CommandLine.arguments.contains("--diagnostics") {
            print("SLEIGH_LAUNCH x=\(Int(startX)) yFrac=\(String(format: "%.3f", yFraction)) speed=\(Int(speed)) phase=\(String(format: "%.2f", phase))")
        }
    }

    /// 隔壁屏飞过来的雪橇：从本屏左缘外接着飞，高度 / 速度 / 相位全部沿用
    func receiveRelayedSleigh(yFraction: CGFloat, speed: CGFloat, phase: CGFloat) {
        launchSleigh(startX: -4, yFraction: yFraction, speed: speed, phase: phase)
    }

    override func update(_ currentTime: TimeInterval) {
        frameCount += 1
        if lastT == 0 { lastT = currentTime }
        let dt = CGFloat(min(currentTime - lastT, 1.0 / 20.0))
        lastT = currentTime
        t += dt

        fireGlow?.alpha = 0.20 + 0.10 * sin(t * 6.2) + 0.05 * cos(t * 10.4)
        for l in bokehLights {
            l.node.alpha = l.baseAlpha * (0.55 + 0.52 * sin(t * l.speed + l.phase))
        }
        for m in indoorMotes {
            var p = m.node.position
            p.y += m.vy * dt
            p.x = m.baseX + sin(t * 0.75 + m.phase) * 18
            if p.y > size.height * 0.92 { p.y = size.height * 0.08 }
            m.node.position = p
        }
        for f in flakes {
            var pos = f.node.position
            pos.y -= f.vy * dt
            // 水平：每片自带的风速（均值为 0）+ 正弦轻摆，不会再整屏偏向某一侧
            pos.x += (sin(t * 0.75 + f.phase) * f.drift * 0.55 + f.wind) * dt
            if pos.y < -22 {
                pos.y = size.height + 22
                pos.x = CGFloat.random(in: 0...size.width)
            }
            // 左右两侧对称回绕，任何一侧都不会累积堆雪
            if pos.x < -30 { pos.x = size.width + 30 }
            else if pos.x > size.width + 30 { pos.x = -30 }
            f.node.position = pos
            if f.rotSpd != 0 { f.node.zRotation += f.rotSpd * dt }
        }
        if let sl = sleighNode {
            // 匀速右飞 + 正弦起伏（相位连续，跨屏交接不跳）
            sleighPhase += dt * 1.05
            sl.position.x += sleighSpeed * dt
            sl.position.y = sleighBaseY + sin(sleighPhase) * sleighAmp
        }
        if let sl = sleighNode, let st = softTex {
            sleighTrailAcc += dt
            if sleighTrailAcc >= 0.06 {
                sleighTrailAcc = 0
                let spark = SKSpriteNode(texture: st)
                let sz = CGFloat.random(in: 4...8)
                spark.size = CGSize(width: sz, height: sz)
                spark.color = NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.48, alpha: 1)
                spark.colorBlendFactor = 1.0; spark.blendMode = .add; spark.alpha = 0.80
                spark.position = CGPoint(x: sl.position.x - (sl.xScale > 0 ? 32 : -32) + CGFloat.random(in: -8...8),
                                         y: sl.position.y + CGFloat.random(in: -6...8))
                spark.zPosition = 13.5
                addChild(spark)
                spark.run(.sequence([
                    .group([.moveBy(x: CGFloat.random(in: -18...18), y: CGFloat.random(in: -22...(-6)), duration: 1.1),
                            .fadeOut(withDuration: 1.1), .scale(to: 0.2, duration: 1.1)]),
                    .removeFromParent()
                ]))
            }
        }
        // 越过右缘：有右邻屏就交接接力，没有就飞远消失
        if let sl = sleighNode {
            if let exit = onSleighExit, sl.position.x >= size.width - 4 {
                let yFrac = sl.position.y / max(1, size.height)
                let spd = sleighSpeed
                let ph = sleighPhase
                sl.removeFromParent()
                sleighNode = nil
                if CommandLine.arguments.contains("--diagnostics") {
                    print("SLEIGH_EXIT yFrac=\(String(format: "%.3f", yFrac)) speed=\(Int(spd)) -> relay")
                }
                exit(yFrac, spd, ph)            } else if sl.position.x > size.width + 220 {
                sl.removeFromParent()
                sleighNode = nil
            }
        }
        if sleighNode == nil {
            santaCooldown -= dt
            if santaCooldown <= 0, allowsAutoSleigh {
                santaCooldown = CGFloat.random(in: 15.0...22.0)
                launchSleigh(startX: -160,
                             yFraction: CGFloat.random(in: 0.58...0.68),
                             speed: max(150, size.width / 9.5),
                             phase: 0)
            }
        }
    }
}

/// 现代 macOS Sonoma / Sequoia 锁屏风格大号圆润粗体时钟 + 磨砂琉璃圣诞倒计时胶囊
final class AuroraClockOverlayView: NSView {
    private let topVignette = CAGradientLayer()
    private let dateLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let festivePill = NSView()
    private let festiveLabel = NSTextField(labelWithString: "")
    private let subLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "移动鼠标或按任意键返回桌面 · SnowTale")
    private let clockShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 0.48)
        s.shadowBlurRadius = 24
        s.shadowOffset = NSSize(width: 0, height: -5)
        return s
    }()

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEEE"; return f
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        topVignette.colors = [
            NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.46).cgColor,
            NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.14).cgColor,
            NSColor.clear.cgColor,
        ]
        topVignette.locations = [0.0, 0.55, 1.0]
        topVignette.startPoint = CGPoint(x: 0.5, y: 1.0)
        topVignette.endPoint = CGPoint(x: 0.5, y: 0.0)
        layer?.addSublayer(topVignette)

        let dateDesc = NSFont.systemFont(ofSize: 25, weight: .semibold).fontDescriptor.withDesign(.rounded)
        dateLabel.font = dateDesc.flatMap { NSFont(descriptor: $0, size: 25) } ?? .systemFont(ofSize: 25, weight: .semibold)
        dateLabel.alignment = .center
        dateLabel.translatesAutoresizingMaskIntoConstraints = false

        let timeDesc = NSFont.systemFont(ofSize: 138, weight: .bold).fontDescriptor.withDesign(.rounded)
        let timeFont = timeDesc.flatMap { NSFont(descriptor: $0, size: 138) } ?? .systemFont(ofSize: 138, weight: .bold)
        timeLabel.font = timeFont
        timeLabel.alignment = .center
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        festivePill.wantsLayer = true
        festivePill.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.06, blue: 0.05, alpha: 0.48).cgColor
        festivePill.layer?.borderColor = NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.54, alpha: 0.38).cgColor
        festivePill.layer?.borderWidth = 1.0
        festivePill.layer?.cornerRadius = 15
        festivePill.translatesAutoresizingMaskIntoConstraints = false

        let pillFontDesc = NSFont.systemFont(ofSize: 13.5, weight: .medium).fontDescriptor.withDesign(.rounded)
        festiveLabel.font = pillFontDesc.flatMap { NSFont(descriptor: $0, size: 13.5) } ?? .systemFont(ofSize: 13.5, weight: .medium)
        festiveLabel.alignment = .center
        festiveLabel.translatesAutoresizingMaskIntoConstraints = false
        festivePill.addSubview(festiveLabel)
        NSLayoutConstraint.activate([
            festiveLabel.leadingAnchor.constraint(equalTo: festivePill.leadingAnchor, constant: 16),
            festiveLabel.trailingAnchor.constraint(equalTo: festivePill.trailingAnchor, constant: -16),
            festiveLabel.topAnchor.constraint(equalTo: festivePill.topAnchor, constant: 6),
            festiveLabel.bottomAnchor.constraint(equalTo: festivePill.bottomAnchor, constant: -6),
        ])

        subLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        subLabel.alignment = .center
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        hintLabel.font = .systemFont(ofSize: 12, weight: .regular)
        hintLabel.textColor = NSColor(calibratedWhite: 1.0, alpha: 0.46)
        hintLabel.alignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        let topStack = NSStackView(views: [dateLabel, timeLabel, festivePill, subLabel])
        topStack.orientation = .vertical
        topStack.alignment = .centerX
        topStack.spacing = -4
        topStack.setCustomSpacing(8, after: timeLabel)
        topStack.setCustomSpacing(8, after: festivePill)
        topStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topStack)
        addSubview(hintLabel)

        NSLayoutConstraint.activate([
            topStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            topStack.topAnchor.constraint(equalTo: topAnchor, constant: 72),
            hintLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = bounds.height * 0.42
        topVignette.frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
    }

    private static func christmasCountdownText(for now: Date) -> String {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day], from: now)
        let month = comps.month ?? 12
        let day = comps.day ?? 1
        if month == 12 && day == 24 { return "🎄 平安夜快乐 · Silent Night" }
        if month == 12 && day == 25 { return "🎄 圣诞快乐 · Merry Christmas" }
        let year = comps.year ?? 2026
        let targetYear = (month == 12 && day > 25) ? year + 1 : year
        var target = DateComponents(); target.year = targetYear; target.month = 12; target.day = 25
        let startToday = cal.startOfDay(for: now)
        if let xmas = cal.date(from: target),
           let days = cal.dateComponents([.day], from: startToday, to: xmas).day, days > 0 {
            return "🎄 距离圣诞节还有 \(days) 天  ·  Merry Christmas"
        }
        return "🎄 温馨圣诞木屋 · SnowTale"
    }

    func refresh() {
        let now = Date()
        let dateStr = Self.dateFmt.string(from: now)
        dateLabel.attributedStringValue = NSAttributedString(string: dateStr, attributes: [
            .font: dateLabel.font as Any,
            .foregroundColor: NSColor(calibratedWhite: 0.99, alpha: 0.94),
            .shadow: clockShadow,
            .kern: 0.6,
        ])
        let timeStr = Self.timeFmt.string(from: now)
        timeLabel.attributedStringValue = NSAttributedString(string: timeStr, attributes: [
            .font: timeLabel.font as Any,
            .foregroundColor: NSColor(calibratedWhite: 0.99, alpha: 0.96),
            .shadow: clockShadow,
            .kern: -4.0,
        ])
        let pillStr = Self.christmasCountdownText(for: now)
        festiveLabel.attributedStringValue = NSAttributedString(string: pillStr, attributes: [
            .font: festiveLabel.font as Any,
            .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.93, blue: 0.74, alpha: 0.96),
            .kern: 0.4,
        ])
        let musicText = HolidayPlayer.shared.isPlaying ? "♫  \(HolidayPlayer.shared.currentTrack.title)" : ""
        subLabel.attributedStringValue = NSAttributedString(string: musicText, attributes: [
            .font: subLabel.font as Any,
            .foregroundColor: NSColor(calibratedRed: 0.88, green: 0.96, blue: 1.0, alpha: 0.90),
            .shadow: clockShadow,
        ])
    }
}

/// 屏保专用渲染视图：和桌面雪层一样走 CAMetalLayer + SKRenderer 手动渲染，
/// 绕开 SKView 自带的跨屏 frame scheduler（90Hz 屏上请求 60fps 会被降到 15fps）。
@MainActor final class AuroraRenderView: NSView {
    private let metalLayer = CAMetalLayer()
    private let renderer: SKRenderer
    private let queue: MTLCommandQueue
    private let inFlight = DispatchSemaphore(value: 2)
    private var lastFrame = -Double.infinity
    private(set) var scene: AuroraScreensaverScene?

    override init(frame: NSRect) {
        guard let device = MTLCreateSystemDefaultDevice(), let q = device.makeCommandQueue() else {
            fatalError("Metal device unavailable")
        }
        queue = q
        renderer = SKRenderer(device: device)
        super.init(frame: frame)
        renderer.ignoresSiblingOrder = true
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = NSColor.black.cgColor
        metalLayer.framebufferOnly = true
        metalLayer.maximumDrawableCount = 2
        metalLayer.allowsNextDrawableTimeout = true
        wantsLayer = true
        layer = metalLayer
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
    override var isOpaque: Bool { true }

    func presentScene(_ next: AuroraScreensaverScene) {
        scene = next
        renderer.scene = next
        lastFrame = -Double.infinity
    }

    func render(at now: TimeInterval) {
        guard scene != nil, window?.isVisible == true,
              bounds.width > 0, bounds.height > 0,
              now - lastFrame >= 0.9 / 60.0 else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return }
        let scale = window?.backingScaleFactor ?? 1
        metalLayer.contentsScale = scale
        let pixels = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metalLayer.drawableSize != pixels { metalLayer.drawableSize = pixels }
        // 不再逐帧改 scene.size：scene 尺寸由创建时固定，缩放交给 viewport
        guard let drawable = metalLayer.nextDrawable(), let command = queue.makeCommandBuffer() else {
            inFlight.signal(); return
        }
        lastFrame = now
        renderer.update(atTime: now)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.05, 0.04, 0.03, 1)
        renderer.render(withViewport: CGRect(origin: .zero, size: pixels),
                        commandBuffer: command, renderPassDescriptor: pass)
        command.present(drawable)
        let semaphore = inFlight
        command.addCompletedHandler { _ in semaphore.signal() }
        command.commit()
    }
}

@MainActor final class AuroraScreensaverController {
    private var panels: [NSPanel] = []
    private var clockOverlays: [AuroraClockOverlayView] = []
    private var clockTimer: Timer?
    private var renderTimer: Timer?
    private var eventMonitors: [Any] = []
    private var startMouse = CGPoint.zero
    private var openTime: TimeInterval = 0
    private var cursorHidden = false
    var isActive: Bool { !panels.isEmpty }
    /// 屏保结束时回调（用于恢复桌面雪层的显示与渲染）
    var onStop: (() -> Void)?

    /// 仅诊断用：每块屏累计渲染帧数，两次采样相减即实际帧率
    var fpsReport: String {
        panels.enumerated().compactMap { idx, p in
            guard let v = p.contentView?.subviews.compactMap({ $0 as? AuroraRenderView }).first,
                  let sc = v.scene else { return nil }
            let scr = p.screen
            return "\(idx):f=\(sc.frameCount) max=\(scr?.maximumFramesPerSecond ?? -1) scale=\(scr?.backingScaleFactor ?? -1) size=\(Int(p.frame.width))x\(Int(p.frame.height)) occl=\(p.occlusionState.rawValue) vis=\(p.isVisible)"
        }.joined(separator: " | ")
    }

    /// 仅诊断用：各屏雪花 x 分布，确认是否满屏均匀
    var snowReport: String {
        panels.enumerated().compactMap { idx, p in
            guard let v = p.contentView?.subviews.compactMap({ $0 as? AuroraRenderView }).first,
                  let sc = v.scene else { return nil }
            return "\(idx)[\(sc.snowReport)]"
        }.joined(separator: " ")
    }

    func start() {
        guard panels.isEmpty else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        // 每块屏各铺一层：主屏 + 扩展屏同时进入屏保
        var chain: [(minX: CGFloat, scene: AuroraScreensaverScene)] = []
        for screen in screens {
            let p = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 5)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isOpaque = true
            p.backgroundColor = .black
            p.alphaValue = 0

            let container = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            // 用 SKRenderer 手动渲染（与桌面雪层同一套做法），不再依赖 SKView 的显示链路
            let sk = AuroraRenderView(frame: container.bounds)
            sk.autoresizingMask = [.width, .height]
            let sc = AuroraScreensaverScene(size: screen.frame.size)
            // 关键：不能用 .resizeFill。SKRenderer 手动渲染时它会让 scene.size 在 update 前被复位成 0，
            // 导致雪花越界回绕全部按 0 计算（雪被甩到左右两条竖线上）。
            // .aspectFill 保持 scene.size 恒定，由 viewport 负责缩放。
            sc.scaleMode = .aspectFill
            sc.prepare()
            sk.presentScene(sc)
            container.addSubview(sk)

            let overlay = AuroraClockOverlayView(frame: container.bounds)
            container.addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.topAnchor.constraint(equalTo: container.topAnchor),
                overlay.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                overlay.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                overlay.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])

            p.contentView = container
            p.setFrame(screen.frame, display: true)
            p.orderFrontRegardless()
            panels.append(p)
            clockOverlays.append(overlay)
            chain.append((screen.frame.minX, sc))
        }

        // 按全局 X 把各屏串成一条航線：只有最左屏自动起飞，飞出右缘逐屏接力
        let ordered = chain.sorted { $0.minX < $1.minX }
        for (idx, item) in ordered.enumerated() {
            item.scene.allowsAutoSleigh = (idx == 0)
            if idx + 1 < ordered.count {
                let next = ordered[idx + 1].scene
                item.scene.onSleighExit = { yFrac, speed, phase in
                    next.receiveRelayedSleigh(yFraction: yFrac, speed: speed, phase: phase)
                }
            } else {
                item.scene.onSleighExit = nil
            }
        }

        clockTimer?.invalidate()
        clockTimer = Timer.scheduledTimer(timeInterval: 1.0, target: self, selector: #selector(tickClock), userInfo: nil, repeats: true)
        startRenderLoop()
        clockOverlays.forEach { $0.refresh() }
        startMouse = NSEvent.mouseLocation
        openTime = CACurrentMediaTime()
        if !cursorHidden {
            NSCursor.hide()
            cursorHidden = true
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            for p in panels { p.animator().alphaValue = 1.0 }
        }

        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown]
        if let gm = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] ev in
            self?.handleExitEvent(ev)
        }) { eventMonitors.append(gm) }
        if let lm = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] ev in
            self?.handleExitEvent(ev)
            return nil
        }) { eventMonitors.append(lm) }
    }

    /// 一个定时器同时驱动所有屏的 SKView，保证多屏节拍一致（不依赖各屏 display link 的刷新率档位）
    private func startRenderLoop() {
        renderTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                let now = CACurrentMediaTime()
                for p in self.panels {
                    for v in p.contentView?.subviews.compactMap({ $0 as? AuroraRenderView }) ?? [] {
                        v.render(at: now)
                    }
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        renderTimer = timer
    }

    @objc private func tickClock() {
        clockOverlays.forEach { $0.refresh() }
    }

    private func handleExitEvent(_ ev: NSEvent) {
        guard CACurrentMediaTime() - openTime > 0.65 else { return }
        if ev.type == .mouseMoved {
            let cur = NSEvent.mouseLocation
            if hypot(cur.x - startMouse.x, cur.y - startMouse.y) < 16 { return }
        }
        stop()
    }

    func stop() {
        if cursorHidden {
            NSCursor.unhide()
            cursorHidden = false
        }
        clockTimer?.invalidate()
        clockTimer = nil
        renderTimer?.invalidate()
        renderTimer = nil
        clockOverlays.removeAll()
        for m in eventMonitors { NSEvent.removeMonitor(m) }
        eventMonitors.removeAll()
        let closing = panels
        guard !closing.isEmpty else { return }
        panels.removeAll()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            for p in closing { p.animator().alphaValue = 0 }
        }, completionHandler: {
            Task { @MainActor in
                for p in closing {
                    p.orderOut(nil)
                    p.contentView = nil          // 释放场景与渲染器，避免退出后还挂着两个全屏 Metal 图层
                }
                self.onStop?()
            }
        })
    }
}
