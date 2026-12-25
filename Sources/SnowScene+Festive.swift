import Cocoa
import SpriteKit

extension SnowScene {
    // MARK: Garlands (top fairy lights)

    static let garlandPalettes: [[NSColor]] = [
        // 0 经典（暖夜圣诞：正红 / 暖金 / 冬青绿 / 烛光暖白）
        [NSColor(calibratedRed: 1.0, green: 0.24, blue: 0.22, alpha: 1),
         NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.28, alpha: 1),
         NSColor(calibratedRed: 0.24, green: 0.84, blue: 0.40, alpha: 1),
         NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.68, alpha: 1)],
        // 1 暖光
        [NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.56, alpha: 1),
         NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.30, alpha: 1),
         NSColor(calibratedRed: 1.0, green: 0.93, blue: 0.78, alpha: 1)],
        // 2 冰晶
        [NSColor(calibratedRed: 0.62, green: 0.88, blue: 1.0, alpha: 1),
         NSColor(calibratedRed: 0.34, green: 0.70, blue: 1.0, alpha: 1),
         NSColor(calibratedRed: 0.94, green: 0.98, blue: 1.0, alpha: 1)],
        // 3 糖果
        [NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.52, alpha: 1),
         NSColor(calibratedRed: 0.32, green: 0.92, blue: 0.72, alpha: 1),
         NSColor(calibratedRed: 1.0, green: 0.70, blue: 0.85, alpha: 1),
         NSColor(calibratedRed: 0.98, green: 0.96, blue: 1.0, alpha: 1)],
    ]

    func rebuildGarlands() {
        garlandRoot.removeAllChildren()
        garlandBulbs.removeAll()
        for entry in windowGarlands.values { entry.node.removeFromParent() }
        windowGarlands.removeAll()

        garlandRoot.isHidden = !Cfg.garlandsEnabled
        guard Cfg.garlandsEnabled, size.width > 120 else { return }

        // 紧贴系统顶部状态栏（菜单栏）正下方分界线挂一条横跨桌面顶部的精致长彩灯（垂坠弧度稍大，柔和优雅）
        let barBottomY = display.visibleFrame.maxY - display.frame.minY
        let (barGarland, barBulbs) = makeWindowGarland(width: size.width + 20, sag: 18.0, swagTargetW: 148)
        barGarland.position = CGPoint(x: -10, y: barBottomY)
        barGarland.zPosition = 5.6
        garlandRoot.addChild(barGarland)
        garlandBulbs = barBulbs

        syncWindowGarlands()
    }

    func stepGarlands(_ dt: CGFloat) {
        guard Cfg.garlandsEnabled else { return }
        let freq = 1.2 + Cfg.garlandTwinkle * 7.8
        let amp = 0.22 + Cfg.garlandTwinkle * 0.65
        let musicBoost: CGFloat = HolidayPlayer.shared.isPlaying ? 1.45 : 1.0
        // 相位用累加而不是 t*freq：播放/暂停音乐或拖动"闪烁频率"时频率变化只改变后续速度，
        // 不会让所有灯泡的 sin 相位瞬间跳变（以前那样会让整条灯串同时"闪一下"）
        garlandPhase += dt * freq * musicBoost
        if garlandPhase > 4096 { garlandPhase = garlandPhase.truncatingRemainder(dividingBy: 2 * .pi) }

        let m = localMouse
        let mdx = m.x - lastGarlandMouse.x
        let mMoved = hasGarlandMouse && hypot(mdx, m.y - lastGarlandMouse.y) > 3.0
        lastGarlandMouse = m
        hasGarlandMouse = true

        func updateBulb(_ b: GarlandBulb) {
            if b.touchTarget > 0 { b.touchTarget = max(0, b.touchTarget - dt * 0.9) }
            if mMoved, t - b.lastTouchT > 0.40, let parent = b.pivot.parent {
                let wp = parent.convert(b.pivot.position, to: self)
                // 命中范围收窄到灯珠周围 12pt（原来 20pt 会一路盖到菜单栏上，光标点左上角菜单就误触发）
                if hypot(m.x - wp.x, m.y - (wp.y - 5.5)) < 12 {
                    b.lastTouchT = t
                    b.touchTarget = 1.0       // 只抬高目标值，实际亮度由下方平滑包络逼近，绝不单帧阶跃
                    let swingDir: CGFloat = mdx >= 0 ? 1.0 : -1.0
                    b.pivot.removeAction(forKey: "touchSwing")
                    b.pivot.run(.sequence([
                        .rotate(toAngle: swingDir * 0.30, duration: 0.14),
                        .rotate(toAngle: -swingDir * 0.18, duration: 0.16),
                        .rotate(toAngle: swingDir * 0.09, duration: 0.13),
                        .rotate(toAngle: -swingDir * 0.04, duration: 0.12),
                        .rotate(toAngle: 0, duration: 0.12),
                    ]), withKey: "touchSwing")
                    // 从被触摸的彩灯处迸发 2 颗迷你光尘星星
                    // 用复用径向光斑纹理的 SKSpriteNode，而不是每次新建带 glowWidth 的 SKShapeNode：
                    // 后者要现场光栅化光晕贴图，SKRenderer 会偶发把光晕贴图丢一帧（整颗灯瞬间渲染成纯色方块，肉眼即"闪一下"）
                    if let tex = bulbTex {
                        let dustCol = b.baseColor.blended(withFraction: 0.45, of: .white) ?? b.baseColor
                        for _ in 0..<2 {
                            let sp = SKSpriteNode(texture: tex)
                            let d = CGFloat.random(in: 6.5...9.5)
                            sp.size = CGSize(width: d, height: d)
                            sp.color = dustCol
                            sp.colorBlendFactor = 1.0
                            sp.blendMode = .add
                            sp.alpha = 0.95
                            sp.position = CGPoint(x: wp.x, y: wp.y - 5)
                            sp.zPosition = 20
                            world.addChild(sp)
                            sp.run(.sequence([
                                .group([.moveBy(x: CGFloat.random(in: -18...18), y: CGFloat.random(in: -22...(-6)), duration: 0.55),
                                        .fadeOut(withDuration: 0.55), .scale(to: 0.25, duration: 0.55)]),
                                .removeFromParent()
                            ]))
                        }
                    }
                }
            }
            // 显示值按指数包络逼近目标：起亮约 0.13s、回落更柔，肉眼是"亮起来/暗下去"而不是"闪一下"
            let ease: CGFloat = b.touchTarget > b.touchBoost ? 8.0 : 2.2
            b.touchBoost += (b.touchTarget - b.touchBoost) * min(1, dt * ease)

            let s = 0.5 + 0.5 * sin(garlandPhase + b.phase)
            let glowA = max(0.18, min(1.0, (1.0 - amp) + amp * s + b.touchBoost * 0.65))
            b.sprite.alpha = glowA
            b.sprite.setScale(0.85 + 0.28 * s + b.touchBoost * 0.55)
            b.core.alpha = min(1.0, 0.55 + 0.45 * glowA + b.touchBoost * 0.35)
        }

        for b in garlandBulbs { updateBulb(b) }
        for entry in windowGarlands.values {
            for b in entry.bulbs { updateBulb(b) }
        }
    }

    /// 无论是否已授权辅助功能：当开启「Dock 放大震落积雪」时，光标划入 Dock 图标区域触发放大即立刻将全部 Dock 积雪、雪球与雪人震落！
    func stepDockHoverShake() {
        guard Cfg.dockHoverDropSnow, Cfg.snowOnDock, let p = dockPile, let dr = dockRect else {
            wasMouseInDock = false
            return
        }
        let m = localMouse
        // 光标进入 Dock 图标区（y 覆盖放大后上弹的图标高度，x 覆盖整个 Dock 宽度，排除正拖动雪球/伙伴/圣诞树）
        let inDock = (dragBall == nil && draggedBuddy == nil && draggedTree == nil)
            && m.y >= 0 && m.y <= dr.maxY + 18
            && m.x >= dr.minX && m.x <= dr.maxX
        let movedEnough = hypot(m.x - lastDockHoverMouse.x, m.y - lastDockHoverMouse.y) > 10
        if inDock && (!wasMouseInDock || (t - lastDockHoverShakeT > 0.45 && movedEnough)) {
            let hasSnow = p.h.contains(where: { $0 > 0.8 })
            let dockBalls = balls.filter { !$0.falling && !$0.dragging && base(of: $0).pile === p }
            if hasSnow || !dockBalls.isEmpty {
                lastDockHoverShakeT = t
                for b in dockBalls {
                    removeDecor(stackOf: b)
                    b.drop(vel: CGVector(dx: rnd(-120, 120), dy: rnd(140, 260)))
                }
                if hasSnow {
                    release(p, vel: CGVector(dx: rnd(-80, 80), dy: 215), id: SnowScene.dockID)
                    p.redraw()
                }
            }
        }
        if inDock { lastDockHoverMouse = m }
        wasMouseInDock = inDock
    }

    /// 为桌面顶部或应用窗口顶部边缘打造精致的圣诞彩灯串（深松绿弧线 + 鎏金灯座 + 水滴玻珠 + 高光点 + 径向辉光）
    func makeWindowGarland(width w: CGFloat, sag: CGFloat = 11.0, swagTargetW: CGFloat = 112) -> (SKNode, [GarlandBulb]) {
        let root = SKNode()
        root.zPosition = 5.4
        guard let bTex = bulbTex, w >= 110 else { return (root, []) }

        let inset: CGFloat = 14
        let span = max(40, w - inset * 2)
        let swags = max(2, Int((span / swagTargetW).rounded()))
        let stepW = span / CGFloat(swags)

        let wirePath = CGMutablePath()
        wirePath.move(to: CGPoint(x: inset, y: -1))
        for i in 0..<swags {
            let x0 = inset + CGFloat(i) * stepW
            let x1 = x0 + stepW
            wirePath.addQuadCurve(to: CGPoint(x: x1, y: -1), control: CGPoint(x: (x0 + x1) * 0.5, y: -1 - sag * 2))
        }
        let wire = SKShapeNode(path: wirePath)
        wire.strokeColor = NSColor(calibratedRed: 0.09, green: 0.24, blue: 0.14, alpha: 0.92)
        wire.lineWidth = 1.45
        wire.lineCap = .round
        wire.zPosition = 0
        root.addChild(wire)

        let palette = Self.garlandPalettes[max(0, min(Cfg.garlandPreset, Self.garlandPalettes.count - 1))]
        let bulbsPerSwag = 4
        var bulbs: [GarlandBulb] = []
        var idx = 0
        for i in 0..<swags {
            let x0 = inset + CGFloat(i) * stepW
            for k in 0..<bulbsPerSwag {
                let u = (CGFloat(k) + 0.5) / CGFloat(bulbsPerSwag)
                let x = x0 + u * stepW
                // 精确匹配二次贝塞尔曲线在 u 处的真实纵坐标，确保每个灯座严丝合缝挂在弧线上
                let y = -1 - 4 * u * (1 - u) * sag
                let col = palette[idx % palette.count]

                // 以灯座为支点的独立节点，支持光标划过时弹性钟摆摇晃
                let pivot = SKNode()
                pivot.position = CGPoint(x: x, y: y)
                pivot.zPosition = 0.8
                root.addChild(pivot)

                // 迷你鎏金灯头
                let cap = SKShapeNode(rectOf: CGSize(width: 2.8, height: 2.4), cornerRadius: 0.8)
                cap.fillColor = NSColor(calibratedRed: 0.78, green: 0.66, blue: 0.34, alpha: 0.95)
                cap.strokeColor = .clear
                cap.position = CGPoint(x: 0, y: -1.5)
                cap.zPosition = 0.2
                pivot.addChild(cap)

                // 径向柔和光晕
                let glow = SKSpriteNode(texture: bTex)
                glow.size = CGSize(width: 22, height: 22)
                glow.color = col
                glow.colorBlendFactor = 1.0
                glow.blendMode = .add
                glow.alpha = 0.72
                glow.position = CGPoint(x: 0, y: -5.2)
                glow.zPosition = 0.4
                pivot.addChild(glow)

                // 精致水滴形玻璃灯泡 + 白色高光点
                let bulb = SKShapeNode(ellipseOf: CGSize(width: 4.8, height: 6.8))
                bulb.fillColor = col.blended(withFraction: 0.28, of: .white) ?? col
                bulb.strokeColor = col.withAlphaComponent(0.65)
                bulb.lineWidth = 0.5
                bulb.position = CGPoint(x: 0, y: -5.5)
                bulb.zPosition = 0.8
                pivot.addChild(bulb)

                let spec = SKShapeNode(circleOfRadius: 0.95)
                spec.fillColor = NSColor(white: 1.0, alpha: 0.88)
                spec.strokeColor = .clear
                spec.position = CGPoint(x: -0.8, y: -4.2)
                spec.zPosition = 1.0
                pivot.addChild(spec)

                bulbs.append(GarlandBulb(pivot: pivot, sprite: glow, core: bulb, baseColor: col, phase: CGFloat(idx) * 0.85))
                idx += 1
            }
        }
        return (root, bulbs)
    }

    func syncWindowGarlands() {
        if !Cfg.garlandsEnabled {
            for entry in windowGarlands.values { entry.node.removeFromParent() }
            windowGarlands.removeAll()
            return
        }
        let activeIDs = Set(order.prefix(8).map { $0.id })
        for (id, entry) in windowGarlands where !activeIDs.contains(id) {
            entry.node.removeFromParent()
            windowGarlands.removeValue(forKey: id)
        }
        for item in order.prefix(8) {
            let r = item.rect
            // 仅给顶部未被遮挡的可见窗口挂载精致彩灯
            let topMid = CGPoint(x: r.midX, y: r.maxY - 2)
            var occluded = false
            for front in order {
                if front.id == item.id { break }
                if front.rect.contains(topMid) { occluded = true; break }
            }
            if occluded || r.width < 140 || r.maxY > size.height - 16 {
                windowGarlands[item.id]?.node.isHidden = true
                continue
            }
            if let existing = windowGarlands[item.id], abs(existing.width - r.width) < 4 {
                existing.node.isHidden = false
                existing.node.position = CGPoint(x: r.minX, y: r.maxY)
            } else {
                windowGarlands[item.id]?.node.removeFromParent()
                let (node, bulbs) = makeWindowGarland(width: r.width)
                node.position = CGPoint(x: r.minX, y: r.maxY)
                world.addChild(node)
                windowGarlands[item.id] = (node, r.width, bulbs)
            }
        }
    }

    // MARK: 彩蛋动画：偶遇圣诞流星划过夜空

    func stepMeteor(_ dt: CGFloat) {
        meteorAcc -= dt
        guard meteorAcc <= 0, !Cfg.saveBattery else { return }
        meteorAcc = rnd(26, 46)

        let leftToRight = Bool.random()
        let startX = leftToRight ? rnd(size.width * 0.06, size.width * 0.48) : rnd(size.width * 0.52, size.width * 0.94)
        let startY = rnd(size.height * 0.70, size.height * 0.95)
        let dx: CGFloat = (leftToRight ? 1 : -1) * rnd(320, 500)
        let dy: CGFloat = -rnd(115, 195)

        let meteor = SKNode()
        meteor.position = CGPoint(x: startX, y: startY)
        meteor.zPosition = 18

        // 拖尾：全部复用径向光斑纹理的精灵（锚点在流星头一端，旋转到行进方向），不再运行时新建 SKShapeNode 描边。
        // 旧版用 glowWidth 描边时，SKRenderer 的离屏光晕通道偶发把拖尾渲染成横贯屏幕的巨大楔形亮带（"长条闪烁"，仅 1 帧）；
        // 第 3 步清掉 glowWidth 后改为纯精灵实现，彻底不走形状光栅化/离屏模糊这条路。
        let tailLen = hypot(dx, dy) * 0.44
        let angle = atan2(dy, dx)

        // 外层冰蓝极光晕
        let tailHalo = makeGlowSprite(texture: glowTex,
                                      color: NSColor(calibratedRed: 0.58, green: 0.88, blue: 1.0, alpha: 1),
                                      size: CGSize(width: tailLen, height: 18), alpha: 0.5)
        tailHalo.anchorPoint = CGPoint(x: 1, y: 0.5)
        tailHalo.zRotation = angle
        meteor.addChild(tailHalo)

        // 内层亮核
        let tailCore = makeGlowSprite(texture: glowTex,
                                      color: NSColor(calibratedRed: 1.0, green: 0.98, blue: 0.86, alpha: 1),
                                      size: CGSize(width: tailLen * 0.88, height: 5.6), alpha: 0.92)
        tailCore.anchorPoint = CGPoint(x: 1, y: 0.5)
        tailCore.zRotation = angle
        tailCore.zPosition = 1
        meteor.addChild(tailCore)

        // 流星头：复用径向纹理的精灵（原 半径4.2 实心 + glowWidth 8.5 = 总半径约 12.7）
        let head = makeGlowSprite(texture: glowTex,
                                  color: NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.72, alpha: 1),
                                  size: CGSize(width: 25.5, height: 25.5))
        head.zPosition = 2
        meteor.addChild(head)

        world.addChild(meteor)
        let move = SKAction.moveBy(x: dx, y: dy, duration: 1.05)
        move.timingMode = .easeOut
        let trailDust = SKAction.repeat(.sequence([
            .wait(forDuration: 0.06),
            .run { [weak self, weak meteor] in
                guard let self = self, let m = meteor else { return }
                let r = rnd(1.4, 2.8)
                let sp = makeGlowSprite(texture: self.glowTex,
                                        color: Bool.random() ? NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.56, alpha: 0.95) : .white,
                                        size: CGSize(width: (r + 2.5) * 2, height: (r + 2.5) * 2))
                sp.position = CGPoint(x: m.position.x + rnd(-4, 4), y: m.position.y + rnd(-4, 4))
                sp.zPosition = 17
                self.world.addChild(sp)
                sp.run(.sequence([.group([.fadeOut(withDuration: 0.5), .scale(to: 0.2, duration: 0.5)]), .removeFromParent()]))
            }
        ]), count: 14)
        meteor.run(.sequence([.group([move, trailDust, .sequence([.wait(forDuration: 0.45), .fadeOut(withDuration: 0.60)])]), .removeFromParent()]))
    }

    // MARK: 圣诞树装饰（Dock / 屏幕底部）

    func setChristmasTrees(_ on: Bool, placement: Int) {
        Cfg.christmasTreesEnabled = on
        Cfg.christmasTreePlacement = placement
        rebuildTrees()
    }

    func rebuildTrees() {
        treeRoot.removeAllChildren()
        trees.removeAll()
        treeRoot.isHidden = !Cfg.christmasTreesEnabled
        guard Cfg.christmasTreesEnabled, size.width > 200 else { return }

        let mode = Cfg.christmasTreePlacement   // 0: 仅 Dock, 1: 仅屏幕底部, 2: Dock + 底部
        if (mode == 0 || mode == 2), let dr = dockRect, dr.width > 120 {
            let topY = dr.maxY + Cfg.dockTopOffset - 1
            for (frac, phase) in [(CGFloat(0.03), 0.0), (CGFloat(0.97), 1.7)] {
                let x = dr.minX + max(20, min(dr.width - 20, dr.width * frac))
                let node = makeChristmasTree(scale: 0.84, phase: phase)
                node.position = CGPoint(x: x, y: topY)
                treeRoot.addChild(node)
                trees.append(ChristmasTree(node: node, onDock: true, anchorFrac: frac, baseScale: 0.84, x: x, y: topY))
            }
        }
        if mode == 1 || mode == 2 {
            let leftMargin: CGFloat = min(92, size.width * 0.12)
            let leftX = dockRect.map { max(46, min(leftMargin, $0.minX - 48)) } ?? leftMargin
            let rightX = dockRect.map { min(size.width - 46, max(size.width - leftMargin, $0.maxX + 48)) } ?? (size.width - leftMargin)
            for (x, frac, phase) in [(leftX, leftX / max(1, size.width), 0.8), (rightX, rightX / max(1, size.width), 2.5)] {
                let node = makeChristmasTree(scale: 1.12, phase: phase)
                node.position = CGPoint(x: x, y: 2)
                treeRoot.addChild(node)
                trees.append(ChristmasTree(node: node, onDock: false, anchorFrac: frac, baseScale: 1.12, x: x, y: 2))
            }
        }
    }

    /// Dock 尺寸随鼠标放大变化时，仅更新目标坐标让现有圣诞树丝滑插值跟随（不销毁重建、不卡顿跳变）
    func syncTreeTargets() {
        guard Cfg.christmasTreesEnabled else { return }
        if trees.isEmpty { rebuildTrees(); return }
        let dr = dockRect
        for tr in trees where !tr.falling && !tr.removing {
            if tr.onDock, let dr = dr, dr.width > 80 {
                let inset: CGFloat = 12
                let usable = max(10, dr.width - inset * 2)
                tr.targetX = dr.minX + inset + usable * tr.anchorFrac
                tr.targetY = dr.maxY + Cfg.dockTopOffset - 1
            } else if !tr.onDock {
                tr.targetY = 2
                tr.targetX = max(36, min(size.width - 36, size.width * tr.anchorFrac))
            }
        }
    }

    func addExtraTree() {
        Cfg.christmasTreesEnabled = true
        treeRoot.isHidden = false
        let wantDock = (Cfg.christmasTreePlacement == 0 || (Cfg.christmasTreePlacement == 2 && Bool.random())) && dockRect != nil
        let tr: ChristmasTree
        if wantDock, let dr = dockRect, dr.width > 120 {
            let frac = CGFloat.random(in: 0.14...0.86)
            let inset: CGFloat = 12
            let x = dr.minX + inset + max(10, dr.width - inset * 2) * frac
            let y = dr.maxY + Cfg.dockTopOffset - 1
            let node = makeChristmasTree(scale: 0.72, phase: Double.random(in: 0...2.5))
            node.position = CGPoint(x: x, y: y)
            node.setScale(0.1)
            treeRoot.addChild(node)
            tr = ChristmasTree(node: node, onDock: true, anchorFrac: frac, baseScale: 0.72, x: x, y: y)
        } else {
            let sideLeft = Bool.random()
            let x: CGFloat
            if let dr = dockRect {
                x = sideLeft ? rnd(36, max(54, min(140, dr.minX - 24)))
                             : rnd(min(size.width - 54, max(size.width - 140, dr.maxX + 24)), size.width - 36)
            } else {
                x = rnd(50, max(70, size.width - 50))
            }
            let node = makeChristmasTree(scale: 0.92, phase: Double.random(in: 0...2.5))
            node.position = CGPoint(x: x, y: 2)
            node.setScale(0.1)
            treeRoot.addChild(node)
            tr = ChristmasTree(node: node, onDock: false, anchorFrac: x / max(1, size.width), baseScale: 0.92, x: x, y: 2)
        }
        tr.currentScale = 0.1
        trees.append(tr)
        spawnBurstParticles(at: CGPoint(x: tr.targetX, y: tr.targetY + 36), hearts: true)
    }

    func clearTreesOneByOne() {
        let targets = trees.filter { !$0.removing }
        guard !targets.isEmpty else { return }
        for (idx, tr) in targets.enumerated() {
            tr.removing = true
            let delay = Double(idx) * 0.18
            tr.node.run(.sequence([
                .wait(forDuration: delay),
                .run { [weak self] in
                    self?.spawnBurstParticles(at: CGPoint(x: tr.node.position.x, y: tr.node.position.y + 34), hearts: true)
                },
                .group([
                    .scale(to: 0.05, duration: 0.24),
                    .rotate(byAngle: 0.55, duration: 0.24),
                    .fadeOut(withDuration: 0.24),
                ]),
                .removeFromParent(),
                .run { [weak self] in
                    self?.trees.removeAll { $0 === tr }
                }
            ]))
        }
    }

    func treeAt(_ m: CGPoint) -> ChristmasTree? {
        guard Cfg.christmasTreesEnabled else { return nil }
        for tr in trees.reversed() where !tr.removing && !tr.falling {
            let p = tr.node.position
            let h = 76 * tr.currentScale
            let hw = 28 * tr.currentScale
            if abs(m.x - p.x) <= hw && m.y >= p.y && m.y <= p.y + h {
                return tr
            }
        }
        return nil
    }

    func triggerTreeTap(_ tr: ChristmasTree) {
        tr.node.run(.sequence([
            .rotate(toAngle: 0.11, duration: 0.08),
            .rotate(toAngle: -0.11, duration: 0.10),
            .rotate(toAngle: 0.06, duration: 0.08),
            .rotate(toAngle: 0, duration: 0.08),
        ]))
        let top = CGPoint(x: tr.node.position.x, y: tr.node.position.y + 46 * tr.currentScale)
        spawnBurstParticles(at: top, hearts: true)
        for _ in 0..<8 {
            spawnClump(at: CGPoint(x: tr.node.position.x + rnd(-16, 16), y: tr.node.position.y + rnd(18, 52) * tr.currentScale),
                       vel: CGVector(dx: rnd(-85, 85), dy: rnd(45, 130)),
                       sourceID: SnowScene.dockID, discardOnLanding: true)
        }
        // 原创三连点圣诞树彩蛋：释放「星愿极光光环 + 漫天金星雪暴」
        if t - tr.lastTapTime < 2.4 { tr.tapCombo += 1 } else { tr.tapCombo = 1 }
        tr.lastTapTime = t
        if tr.tapCombo >= 3 {
            tr.tapCombo = 0
            // 光环：主描边 + 宽淡描边模拟柔光（不用 glowWidth），放进容器一起缩放/淡出
            let ringNode = SKNode()
            ringNode.position = top
            ringNode.zPosition = 20
            let ringHalo = SKShapeNode(circleOfRadius: 16)
            ringHalo.strokeColor = NSColor(calibratedRed: 0.36, green: 0.96, blue: 0.78, alpha: 0.20)
            ringHalo.fillColor = .clear
            ringHalo.lineWidth = 11.0
            ringNode.addChild(ringHalo)
            let ring = SKShapeNode(circleOfRadius: 16)
            ring.strokeColor = NSColor(calibratedRed: 0.36, green: 0.96, blue: 0.78, alpha: 0.88)
            ring.fillColor = .clear
            ring.lineWidth = 3.0
            ringNode.addChild(ring)
            addChild(ringNode)
            ringNode.run(.sequence([.group([.scale(to: 5.5, duration: 0.85), .fadeOut(withDuration: 0.85)]), .removeFromParent()]))
            for _ in 0..<18 {
                spawnBurstParticles(at: CGPoint(x: top.x + rnd(-26, 26), y: top.y + rnd(-10, 26)), hearts: false)
            }
            if allowsAudio && Cfg.jingle { Jingle.shared.play() }
        }
    }

    /// 卡通伙伴将小礼盒挂到圣诞树上：单轮礼物掉落每棵树最多挂 3 个，需三轮掉落才能挂满 9 个达到更高上限后缤纷掉落并缩回原尺寸
    func canTreeAcceptGift(_ tr: ChristmasTree, waveID: Int) -> Bool {
        guard !tr.falling, !tr.removing else { return false }
        if waveID > 0 && tr.lastWaveID == waveID && tr.hungInWave >= 3 { return false }
        return tr.giftsHung.count < 9
    }

    func hangGiftOnTree(_ tr: ChristmasTree, style: Int, waveID: Int = 0) {
        if waveID > 0 {
            if tr.lastWaveID != waveID {
                tr.lastWaveID = waveID
                tr.hungInWave = 1
            } else {
                tr.hungInWave += 1
            }
        }
        let slots: [CGPoint] = [
            CGPoint(x: -14, y: 20),
            CGPoint(x: 13,  y: 23),
            CGPoint(x: 0,   y: 28),
            CGPoint(x: -11, y: 36),
            CGPoint(x: 11,  y: 40),
            CGPoint(x: -6,  y: 48),
            CGPoint(x: 7,   y: 52),
            CGPoint(x: -3,  y: 58),
            CGPoint(x: 4,   y: 63),
        ]
        let slot = slots[tr.giftsHung.count % slots.count]
        let (miniGift, _) = makeChristmasGiftBox(style: style)
        miniGift.setScale(0.54)
        miniGift.position = slot
        miniGift.zPosition = 2.8
        tr.node.addChild(miniGift)
        miniGift.run(.sequence([.scale(to: 0.72, duration: 0.12), .scale(to: 0.54, duration: 0.12)]))
        tr.giftsHung.append(miniGift)

        tr.targetScale = min(tr.baseScale * 2.26, tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14))
        triggerTreeTap(tr)

        // 达到更高上限高度（挂满 9 个礼物，需三轮圣诞老人掉礼）：礼盒华丽抖落并带掉落特效，圣诞树随后缩小复原
        if tr.giftsHung.count >= 9 {
            let treeWorldPos = tr.node.position
            let sc = tr.currentScale
            let hungCopy = tr.giftsHung
            tr.giftsHung.removeAll()
            tr.hungInWave = 0
            tr.node.run(.sequence([
                .wait(forDuration: 0.65),
                .run { [weak self] in
                    guard let self = self else { return }
                    self.spawnBurstParticles(at: CGPoint(x: treeWorldPos.x, y: treeWorldPos.y + 62 * sc), hearts: true)
                    for (idx, gNode) in hungCopy.enumerated() {
                        let wp = CGPoint(x: treeWorldPos.x + gNode.position.x * sc,
                                         y: treeWorldPos.y + gNode.position.y * sc)
                        gNode.removeFromParent()
                        let (fallingBox, halfH) = self.makeChristmasGiftBox(style: idx)
                        fallingBox.setScale(0.76)
                        fallingBox.position = wp
                        fallingBox.zPosition = 8.0
                        self.world.addChild(fallingBox)
                        let dg = DroppedGift(
                            node: fallingBox,
                            vel: CGVector(dx: rnd(-95, 95), dy: rnd(90, 175)),
                            rotVel: rnd(-4.5, 4.5),
                            halfH: halfH * 0.76,
                            waveID: 0
                        )
                        self.droppedGifts.append(dg)
                    }
                    tr.targetScale = tr.baseScale
                }
            ]))
        }
    }

    func pushTreeOffDock(_ tr: ChristmasTree, dir: CGFloat) {
        guard tr.onDock, !tr.falling, !tr.removing else { return }
        tr.onDock = false
        tr.falling = true
        tr.vx = dir * rnd(110, 175)
        tr.vy = rnd(140, 210)
        tr.rotVel = -dir * rnd(2.2, 3.6)
        spawnBurstParticles(at: CGPoint(x: tr.node.position.x, y: tr.node.position.y + 30), hearts: false)
    }

    func stepTrees(_ dt: CGFloat) {
        let posBlend = 1 - pow(0.0004, dt)
        let scaleBlend = 1 - pow(0.003, dt)
        for tr in trees where !tr.removing {
            if tr === draggedTree { continue }
            if tr.falling {
                let prevY = tr.node.position.y
                tr.vy -= Cfg.gravity * 0.65 * dt
                var p = tr.node.position
                p.x += tr.vx * dt
                p.y += tr.vy * dt
                tr.node.zRotation += tr.rotVel * dt

                var landedOnPile: Pile? = nil
                if tr.vy < 0 {
                    if let d = dockPile, d.width > 80,
                       p.x >= d.minX + 12 && p.x <= d.minX + d.width - 12 && prevY >= d.topY - 4 && p.y <= d.topY - 1 {
                        tr.onDock = true
                        tr.windowPile = nil
                        let inset: CGFloat = 12
                        let usable = max(10, d.width - inset * 2)
                        tr.anchorFrac = max(0, min(1, (p.x - (d.minX + inset)) / usable))
                        tr.baseScale = 0.84
                        tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                        tr.targetX = p.x
                        tr.targetY = d.topY + Cfg.dockTopOffset - 1
                        p.y = tr.targetY
                        landedOnPile = d
                    } else {
                        for item in order {
                            guard let wp = piles[item.id], wp.width > 70,
                                  p.x >= wp.minX + 16 && p.x <= wp.minX + wp.width - 16,
                                  let c = wp.col(at: p.x), !wp.occ[c],
                                  prevY >= wp.topY - 4 && p.y <= wp.topY - 1 else { continue }
                            tr.onDock = false
                            tr.windowPile = wp
                            tr.windowOffsetX = p.x - wp.minX
                            tr.baseScale = 0.80
                            tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                            tr.targetX = p.x
                            tr.targetY = wp.topY - 1
                            p.y = tr.targetY
                            landedOnPile = wp
                            break
                        }
                    }
                }
                if landedOnPile != nil {
                    tr.falling = false
                    tr.vx = 0; tr.vy = 0; tr.rotVel = 0
                    tr.node.run(.rotate(toAngle: 0, duration: 0.22))
                    for _ in 0..<8 {
                        spawnClump(at: CGPoint(x: p.x + rnd(-16, 16), y: p.y + 6),
                                   vel: CGVector(dx: rnd(-90, 90), dy: rnd(50, 140)),
                                   sourceID: -3, discardOnLanding: true)
                    }
                } else if p.y <= 2 {
                    p.y = 2
                    tr.falling = false
                    tr.onDock = false
                    tr.windowPile = nil
                    tr.baseScale = 1.12
                    tr.targetScale = tr.baseScale * (1.0 + CGFloat(tr.giftsHung.count) * 0.14)
                    tr.vx = 0; tr.vy = 0; tr.rotVel = 0
                    tr.targetX = max(36, min(size.width - 36, p.x))
                    tr.targetY = 2
                    tr.anchorFrac = tr.targetX / max(1, size.width)
                    tr.node.run(.rotate(toAngle: 0, duration: 0.22))
                    for _ in 0..<8 {
                        spawnClump(at: CGPoint(x: p.x + rnd(-16, 16), y: 8),
                                   vel: CGVector(dx: rnd(-90, 90), dy: rnd(50, 140)),
                                   sourceID: -3, discardOnLanding: true)
                    }
                }
                tr.node.position = p
            } else {
                if let wp = tr.windowPile {
                    if piles.values.contains(where: { $0 === wp }),
                       tr.windowOffsetX >= 12 && tr.windowOffsetX <= wp.width - 12 {
                        tr.targetX = wp.minX + tr.windowOffsetX
                        tr.targetY = wp.topY - 1
                        tr.node.isHidden = wp.col(at: tr.targetX).map { wp.occ[$0] } ?? false
                    } else {
                        tr.windowPile = nil
                        tr.node.isHidden = false
                        tr.falling = true
                        tr.vx = rnd(-30, 30); tr.vy = 25; tr.rotVel = rnd(-1.2, 1.2)
                    }
                }
                var p = tr.node.position
                p.x += (tr.targetX - p.x) * posBlend
                p.y += (tr.targetY - p.y) * posBlend
                tr.node.position = p
            }
            if abs(tr.currentScale - tr.targetScale) > 0.002 {
                tr.currentScale += (tr.targetScale - tr.currentScale) * scaleBlend
                tr.node.setScale(tr.currentScale)
            }
        }
    }

    func makeChristmasTree(scale: CGFloat, phase: Double) -> SKNode {
        let root = SKNode()
        root.setScale(scale)

        func addShape(_ s: SKShapeNode, fill: NSColor, stroke: NSColor = .clear, lw: CGFloat = 0, z: CGFloat = 0) {
            s.fillColor = fill
            s.strokeColor = stroke
            s.lineWidth = lw
            s.zPosition = z
            root.addChild(s)
        }

        // 树干 + 底部礼盒
        let trunk = SKShapeNode(rectOf: CGSize(width: 11, height: 14), cornerRadius: 2)
        trunk.position = CGPoint(x: 0, y: 7)
        addShape(trunk, fill: NSColor(red: 0.44, green: 0.25, blue: 0.13, alpha: 1), z: 0.2)

        let giftColors: [(CGFloat, CGFloat, CGFloat, NSColor, NSColor)] = [
            (-15, 5, 11, NSColor(red: 0.86, green: 0.20, blue: 0.24, alpha: 1), NSColor(red: 0.98, green: 0.80, blue: 0.28, alpha: 1)),
            (14, 4.5, 10, NSColor(red: 0.14, green: 0.50, blue: 0.28, alpha: 1), NSColor(red: 0.98, green: 0.80, blue: 0.28, alpha: 1)),
        ]
        for (gx, gy, gs, boxCol, ribCol) in giftColors {
            let box = SKShapeNode(rectOf: CGSize(width: gs, height: gs * 0.86), cornerRadius: 1.5)
            box.position = CGPoint(x: gx, y: gy)
            addShape(box, fill: boxCol, z: 2.2)
            let rib = SKShapeNode(rectOf: CGSize(width: 2.2, height: gs * 0.86))
            rib.position = CGPoint(x: gx, y: gy)
            addShape(rib, fill: ribCol, z: 2.3)
        }

        // 三层蓬松松树冠（深冬青绿 + 枝梢薄雪点缀）
        let tiers: [(bottomY: CGFloat, topY: CGFloat, halfW: CGFloat, col: NSColor)] = [
            (11, 38, 28, NSColor(red: 0.08, green: 0.36, blue: 0.20, alpha: 1)),
            (28, 56, 22, NSColor(red: 0.10, green: 0.44, blue: 0.25, alpha: 1)),
            (46, 72, 15, NSColor(red: 0.13, green: 0.52, blue: 0.29, alpha: 1)),
        ]
        for (idx, t) in tiers.enumerated() {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: t.topY))
            p.addQuadCurve(to: CGPoint(x: t.halfW, y: t.bottomY),
                           control: CGPoint(x: t.halfW * 0.52, y: (t.bottomY + t.topY) * 0.5 - 2))
            p.addQuadCurve(to: CGPoint(x: 0, y: t.bottomY + 3.5),
                           control: CGPoint(x: t.halfW * 0.45, y: t.bottomY - 2))
            p.addQuadCurve(to: CGPoint(x: -t.halfW, y: t.bottomY),
                           control: CGPoint(x: -t.halfW * 0.45, y: t.bottomY - 2))
            p.addQuadCurve(to: CGPoint(x: 0, y: t.topY),
                           control: CGPoint(x: -t.halfW * 0.52, y: (t.bottomY + t.topY) * 0.5 - 2))
            p.closeSubpath()
            addShape(SKShapeNode(path: p), fill: t.col,
                     stroke: NSColor(red: 0.05, green: 0.22, blue: 0.12, alpha: 0.55), lw: 1, z: CGFloat(idx) * 0.2 + 0.5)

            // 枝边薄雪高光
            let snowEdge = CGMutablePath()
            snowEdge.move(to: CGPoint(x: -t.halfW * 0.82, y: t.bottomY + 2.2))
            snowEdge.addQuadCurve(to: CGPoint(x: -t.halfW * 0.18, y: t.bottomY + 6.0),
                                  control: CGPoint(x: -t.halfW * 0.45, y: t.bottomY + 1.5))
            snowEdge.move(to: CGPoint(x: t.halfW * 0.20, y: t.bottomY + 5.8))
            snowEdge.addQuadCurve(to: CGPoint(x: t.halfW * 0.80, y: t.bottomY + 2.0),
                                  control: CGPoint(x: t.halfW * 0.50, y: t.bottomY + 1.2))
            let se = SKShapeNode(path: snowEdge)
            se.strokeColor = NSColor(white: 0.96, alpha: 0.78)
            se.lineWidth = 2.0
            se.lineCap = .round
            se.zPosition = CGFloat(idx) * 0.2 + 0.65
            root.addChild(se)
        }

        // 树顶金色五角星（微闪呼吸动画）
        let starPath = CGMutablePath()
        let starCenter = CGPoint(x: 0, y: 76)
        for i in 0..<10 {
            let angle = CGFloat(i) * .pi / 5.0 - .pi / 2.0
            let r: CGFloat = i.isMultiple(of: 2) ? 7.2 : 3.2
            let pt = CGPoint(x: starCenter.x + cos(angle) * r, y: starCenter.y - sin(angle) * r)
            if i == 0 { starPath.move(to: pt) } else { starPath.addLine(to: pt) }
        }
        starPath.closeSubpath()
        let star = SKShapeNode(path: starPath)
        star.fillColor = NSColor(red: 1.0, green: 0.84, blue: 0.22, alpha: 1)
        star.strokeColor = NSColor(red: 1.0, green: 0.95, blue: 0.65, alpha: 0.9)
        star.lineWidth = 0.8
        star.zPosition = 2.5
        root.addChild(star)
        let pulse = SKAction.repeatForever(.sequence([
            .scale(to: 1.14, duration: 0.9),
            .scale(to: 0.94, duration: 0.9)
        ]))
        star.run(.sequence([.wait(forDuration: phase), pulse]))

        // 彩球小灯装饰
        let bulbs: [(CGFloat, CGFloat, NSColor)] = [
            (-12, 20, .systemRed),
            (6, 23, NSColor(red: 1.0, green: 0.84, blue: 0.24, alpha: 1)),
            (16, 17, NSColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1)),
            (-8, 37, NSColor(red: 1.0, green: 0.84, blue: 0.24, alpha: 1)),
            (9, 41, .systemRed),
            (0, 56, NSColor(red: 1.0, green: 0.92, blue: 0.66, alpha: 1)),
        ]
        for (i, (bx, by, col)) in bulbs.enumerated() {
            let dot = SKShapeNode(circleOfRadius: 2.3)
            dot.fillColor = col
            dot.strokeColor = .clear
            dot.position = CGPoint(x: bx, y: by)
            dot.zPosition = 2.4
            root.addChild(dot)
            if let bt = bulbTex {
                let g = SKSpriteNode(texture: bt)
                g.size = CGSize(width: 11, height: 11)
                g.color = col
                g.colorBlendFactor = 1.0
                g.alpha = 0.72
                g.blendMode = .add
                g.position = dot.position
                g.zPosition = 2.35
                root.addChild(g)
                let tw = SKAction.repeatForever(.sequence([
                    .fadeAlpha(to: 0.25, duration: 0.55 + Double(i % 3) * 0.18),
                    .fadeAlpha(to: 0.95, duration: 0.55 + Double(i % 3) * 0.18)
                ]))
                g.run(.sequence([.wait(forDuration: phase + Double(i) * 0.22), tw]))
            }
        }
        return root
    }

    // MARK: Auto-clear snowplow

    /// Mean fill level (0...1) of the visible ground columns
    func groundFullness() -> CGFloat {
        guard let g = ground else { return 0 }
        var sum: CGFloat = 0
        var n = 0
        for c in 0..<g.count where !g.occ[c] && g.caps[c] > 1 {
            sum += g.h[c] / g.caps[c]
            n += 1
        }
        return n > 0 ? sum / CGFloat(n) : 0
    }

    /// 某个积雪面的平均堆积程度（0...1，按有效列 h/cap 平均）
    func pileFill(_ p: Pile) -> CGFloat {
        var sum: CGFloat = 0
        var n = 0
        for c in 0..<p.count where !p.occ[c] && p.caps[c] > 1 {
            sum += p.h[c] / p.caps[c]
            n += 1
        }
        return n > 0 ? sum / CGFloat(n) : 0
    }

    /// 本屏 Dock / 窗口上是否有"值得出动小推车"的厚积雪（地面另算，不走这里）
    /// 门槛与地面一致（85% 满），避免才落了薄薄一层就每 15 秒出一辆车刷屏
    func localSurfaceDirty() -> Bool {
        if let d = dockPile, pileFill(d) >= 0.85 { return true }
        for (_, p) in piles where pileFill(p) >= 0.85 { return true }
        return false
    }

    func startCleanup(force: Bool = false) {
        cleanupLocalOnly = false
        beginCleanup(force: force, relayWave: nil, relaySpeed: nil)
    }

    /// 隔壁屏的铲雪车刚铲出它的左缘：本屏接过同一辆车、同一道雪脊，继续一路向左铲（跨屏一镜到底）
    @discardableResult
    func continuePlow(waveMass: CGFloat, speed: CGFloat) -> Bool {
        if cleanupActive {
            // 跨屏接力优先：本屏正在跑"只清 Dock/窗口"的局部小推车时，隔壁的大车已经
            // 碾到交界处，必须立刻让道。否则 guard 会拒绝接力，两屏就退化成各铲各的。
            guard cleanupLocalOnly else { return false }
            for s in sweepers {
                s.node.removeAllActions()
                s.node.run(.fadeOut(withDuration: 0.15))
                s.frostedNode?.removeAllActions()
                s.frostedNode?.run(.fadeOut(withDuration: 0.15))
            }
            sweepers.removeAll()
            cleanupActive = false
        }
        cleanupLocalOnly = false
        beginCleanup(force: true, relayWave: waveMass, relaySpeed: speed)
        print("PLOW_RELAY display=\(display?.id ?? 0) wave=\(Int(waveMass)) speed=\(Int(speed))")
        return true
    }

    private func beginCleanup(force: Bool, relayWave: CGFloat?, relaySpeed: CGFloat?) {
        guard !cleanupActive else { return }
        cleanupActive = true
        if !cleanupLocalOnly { lastSweepT = t }

        func setupGroundDockOcclusion() -> SKEffectNode? {
            groundOutsideDockCrop?.removeFromParent()
            groundOutsideDockCrop = nil
            groundInsideDockCrop?.removeFromParent()
            groundInsideDockCrop = nil
            guard let gr = dockGlassRect ?? dockRect, size.width > 40 else { return nil }

            // 保留 Dock 胶囊底边与屏幕最底部之间的物理缝隙（约 5 pt），缝隙内的小推车轮底依然清晰可见
            let pillBottomY = max(5.0, gr.minY)
            let pillRect = CGRect(x: gr.minX, y: pillBottomY, width: gr.width, height: max(12, gr.maxY - pillBottomY))
            let isLiquidGlassDock: Bool
            if #available(macOS 26.0, *) {
                isLiquidGlassDock = true
            } else {
                isLiquidGlassDock = false
            }
            let cornerR = isLiquidGlassDock ? min(19, pillRect.height * 0.26) : min(15, pillRect.height * 0.22)
            let stripH: CGFloat = max(140, gr.maxY + 40)
            let screenW = size.width

            let outsideMaskImg = NSImage(size: NSSize(width: screenW, height: stripH), flipped: false) { _ in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
                let p = CGMutablePath()
                p.addRect(CGRect(x: 0, y: 0, width: screenW, height: stripH))
                p.addRoundedRect(in: pillRect, cornerWidth: cornerR, cornerHeight: cornerR)
                ctx.addPath(p)
                ctx.setFillColor(.white)
                ctx.fillPath(using: .evenOdd)
                return true
            }
            let outsideMask = SKSpriteNode(texture: SKTexture(image: outsideMaskImg))
            outsideMask.anchorPoint = .zero
            outsideMask.position = .zero
            let outCrop = SKCropNode()
            outCrop.maskNode = outsideMask
            outCrop.zPosition = 500
            world.addChild(outCrop)
            groundOutsideDockCrop = outCrop

            let insideMask = SKShapeNode(path: CGPath(roundedRect: pillRect, cornerWidth: cornerR, cornerHeight: cornerR, transform: nil))
            insideMask.fillColor = .white
            insideMask.strokeColor = .clear
            let inCrop = SKCropNode()
            inCrop.maskNode = insideMask
            inCrop.zPosition = 499
            let blur = SKEffectNode()
            blur.shouldEnableEffects = true
            blur.filter = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: isLiquidGlassDock ? 5.5 : 7.5])
            blur.alpha = isLiquidGlassDock ? 0.36 : 0.22
            inCrop.addChild(blur)
            world.addChild(inCrop)
            groundInsideDockCrop = inCrop
            return blur
        }

        let groundBlurLayer: SKEffectNode? = (ground != nil) ? setupGroundDockOcclusion() : nil

        func addSweeper(for surface: CleanupSurface, pile: Pile, scale: CGFloat, alwaysRun: Bool = false) {
            var isRelay = false
            if case .ground = surface { isRelay = relayWave != nil }
            if !alwaysRun && !isRelay && !pile.h.contains(where: { $0 > 0.4 }) { return }
            let margin = 78 * scale
            let frontOffset = 42 * scale
            let startX: CGFloat
            let endX: CGFloat
            if case .ground = surface {
                // 接力：车身从本屏右缘外一点点接上（铲尖正好压在交界处），保证与隔壁屏那一帧位置完全连续
                startX = isRelay ? size.width + frontOffset : pile.minX + pile.width + margin
                endX = pile.minX - margin
            } else {
                // 窗口与 Dock：直接从右侧表面实处驶出、铲尖抵达左缘即刻倾泻掉头坠落，绝不在表面外悬空行驶
                startX = pile.minX + max(20 * scale, pile.width - 18 * scale)
                endX = pile.minX + 4 * scale
            }
            let baseDuration = min(Cfg.sweepDuration, max(1.8, Cfg.sweepDuration * pile.width / max(1, size.width)))
            let speedMul = max(0.45, Cfg.plowSpeedScale)
            let nativeSpeed = (endX - startX) / baseDuration
            let baseSpeed = relaySpeed.map { $0 / speedMul } ?? nativeSpeed
            let initialSpeed = relaySpeed ?? (nativeSpeed * speedMul)
            let (s, wave) = makeSnowplow(style: Cfg.plowStyle)
            s.xScale = -scale
            s.yScale = scale
            s.position = CGPoint(x: startX, y: pile.topY)

            var frostedNode: SKNode? = nil
            var frostedWave: SKShapeNode? = nil
            if case .ground = surface, let outCrop = groundOutsideDockCrop, let blur = groundBlurLayer {
                outCrop.addChild(s)
                let (fs, fw) = makeSnowplow(style: Cfg.plowStyle)
                fs.xScale = -scale
                fs.yScale = scale
                fs.position = s.position
                blur.addChild(fs)
                frostedNode = fs
                frostedWave = fw
            } else {
                s.zPosition = 500
                if isRelay {
                    s.alpha = 1
                } else {
                    s.alpha = 0
                    s.run(.fadeIn(withDuration: 0.16))
                }
                world.addChild(s)
                if !isRelay { spawnBurstParticles(at: CGPoint(x: startX, y: pile.topY + 14), hearts: false) }
            }
            sweepers.append(ActiveSweeper(node: s, pushWave: wave, frostedNode: frostedNode, frostedWave: frostedWave,
                                          surface: surface,
                                          prevFrontX: startX - frontOffset, frontOffset: frontOffset,
                                          baseSpeed: baseSpeed, speed: initialSpeed, endX: endX,
                                          waveMass: min(32, relayWave ?? 0)))
        }

        if !cleanupLocalOnly, let g = ground { addSweeper(for: .ground, pile: g, scale: 1, alwaysRun: force) }
        // 接力大车驶入本屏时，Dock 小推车同时出动（仅此时出现，平时不再单独出发）
        if let d = dockPile { addSweeper(for: .dock, pile: d, scale: 0.78, alwaysRun: force) }
        for (id, p) in piles { addSweeper(for: .window(id), pile: p, scale: 0.65) }
        if CommandLine.arguments.contains("--diagnostics") {
            print("PLOW_START display=\(display?.id ?? 0) force=\(force) n=\(sweepers.count) relay=\(relayWave == nil ? "no" : "yes") ground=\(ground != nil ? 1 : 0) dock=\(dockPile != nil ? 1 : 0)")
        }
        if sweepers.isEmpty {
            finishCleanup()
        } else if relayWave == nil && !cleanupLocalOnly {
            Stats.shared.addPlowTrip()
        }
    }

    /// 调配模式：切换涂装颜色时，若已有推车在运行则原地即时变色并闪星，否则立刻出动一辆所选配色推车
    func previewPlowStyle() {
        if cleanupActive && !sweepers.isEmpty {
            for idx in sweepers.indices {
                let old = sweepers[idx].node
                let (newNode, newWave) = makeSnowplow(style: Cfg.plowStyle)
                newNode.position = old.position
                newNode.xScale = old.xScale
                newNode.yScale = old.yScale
                newNode.zPosition = old.zPosition
                newWave.path = sweepers[idx].pushWave.path
                let parentNode = old.parent ?? world
                old.removeAllActions()
                old.removeFromParent()
                parentNode.addChild(newNode)
                sweepers[idx].node = newNode
                sweepers[idx].pushWave = newWave
                if let oldF = sweepers[idx].frostedNode {
                    let fParent = oldF.parent ?? world
                    let (fn, fw) = makeSnowplow(style: Cfg.plowStyle)
                    fn.position = oldF.position
                    fn.xScale = oldF.xScale
                    fn.yScale = oldF.yScale
                    fw.path = sweepers[idx].pushWave.path
                    oldF.removeAllActions()
                    oldF.removeFromParent()
                    fParent.addChild(fn)
                    sweepers[idx].frostedNode = fn
                    sweepers[idx].frostedWave = fw
                }
                spawnBurstParticles(at: CGPoint(x: newNode.position.x, y: newNode.position.y + 18), hearts: true)
            }
        } else {
            startCleanup(force: true)
        }
    }

    /// 调配模式：调节推车速度时，实时改变在途推车车速；若场上无车且调配开启则立即出车预览
    func updatePlowSpeedLive(spawnIfIdle: Bool) {
        let mul = max(0.45, Cfg.plowSpeedScale)
        if cleanupActive && !sweepers.isEmpty {
            for idx in sweepers.indices {
                sweepers[idx].speed = sweepers[idx].baseSpeed * mul
            }
        } else if spawnIfIdle && Cfg.plowLivePreview {
            startCleanup(force: true)
        }
    }

    func cleanupPile(for surface: CleanupSurface) -> Pile? {
        switch surface {
        case .ground: return ground
        case .dock: return dockPile
        case .window(let id): return piles[id]
        }
    }

    func burstCleanupColumns(in p: Pile, on surface: CleanupSurface,
                             from prevX: CGFloat, to front: CGFloat, budget: inout CGFloat) -> CGFloat {
        let sourceID: Int
        switch surface {
        case .ground: sourceID = -4
        case .dock: sourceID = SnowScene.dockID
        case .window(let id): sourceID = id
        }
        let loX = min(prevX, front), hiX = max(prevX, front)
        var collected: CGFloat = 0
        for c in 0..<p.count {
            let x = p.colX(c)
            guard x >= loX, x < hiX, !p.occ[c], p.h[c] > 0.4 else { continue }
            let hh = p.h[c]
            collected += hh
            p.h[c] = 0
            p.dirty = true
            var amount = hh / 4.5
            while amount > 0, budget > 0 {
                if amount < 1 && CGFloat.random(in: 0...1) > amount { break }
                spawnClump(at: CGPoint(x: x + rnd(-2, 2), y: p.topY + rnd(0, min(14, hh))),
                           vel: CGVector(dx: rnd(-320, -140), dy: rnd(90, 220)),
                           sourceID: sourceID, canSettle: false, discardOnLanding: true)
                amount -= 1
                budget -= 1
            }
        }
        return collected
    }

    func poofBalls(from prevX: CGFloat, to front: CGFloat, on surface: Pile) {
        let loX = min(prevX, front), hiX = max(prevX, front)
        var victims: Set<ObjectIdentifier> = []
        for b in balls where !b.dragging && !b.falling && b.pile === surface && b.x >= loX && b.x <= hiX {
            for part in stack(from: b) { victims.insert(ObjectIdentifier(part)) }
        }
        guard !victims.isEmpty else { return }
        var i = balls.count - 1
        while i >= 0 {
            let b = balls[i]
            if victims.contains(ObjectIdentifier(b)) {
                b.vel = CGVector(dx: rnd(-340, -180), dy: rnd(80, 200))
                b.decor?.removeFromParent(); b.decor = nil
                poof(b)
                b.node.removeFromParent()
                balls.remove(at: i)
            }
            i -= 1
        }
    }

    func finishCleanup() {
        cleanupActive = false
        // 局部清扫（只清 Dock/窗口）收车时不能顺手把地面雪也抹掉
        let keepGround = cleanupLocalOnly
        cleanupLocalOnly = false
        cleanupGraceUntil = t + 1.2
        for p in piles.values { p.clear(); p.redraw() }
        dockPile?.clear()
        dockPile?.redraw()
        if !keepGround {
            ground?.clear()
            ground?.redraw()
        }
        for sweeper in sweepers {
            sweeper.node.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
            sweeper.frostedNode?.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
        }
        sweepers.removeAll()
        if let outC = groundOutsideDockCrop {
            groundOutsideDockCrop = nil
            outC.run(.sequence([.wait(forDuration: 0.35), .removeFromParent()]))
        }
        if let inC = groundInsideDockCrop {
            groundInsideDockCrop = nil
            inC.run(.sequence([.wait(forDuration: 0.35), .removeFromParent()]))
        }
    }

    /// Yellow snowplow trucks drive across every snowy surface, pushing a growing snow wave
    /// ahead of the blade and clearing piles and snowballs in their path.
    func stepCleanup(_ dt: CGFloat) {
        guard !sweepers.isEmpty else { finishCleanup(); return }
        var budget = CGFloat(max(0, Cfg.maxClumps - flakes.count + Cfg.effectiveTargetFlakes))
        var finished: [Int] = []
        for i in sweepers.indices {
            guard let p = cleanupPile(for: sweepers[i].surface) else {
                sweepers[i].node.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
                finished.append(i)
                continue
            }
            let step = sweepers[i].speed * dt
            sweepers[i].node.position.x += step
            sweepers[i].frostedNode?.position = sweepers[i].node.position

            // 已把车交给左邻屏：本屏这辆只剩"滑出画面"的收尾，完全出界后静默退役
            if sweepers[i].handedOff {
                if sweepers[i].node.position.x <= -150 {
                    sweepers[i].node.removeFromParent()
                    sweepers[i].frostedNode?.removeFromParent()
                    finished.append(i)
                }
                continue
            }

            // 铲尖刚碾过本屏左缘：同一辆车、同一道雪脊立刻交给左邻屏从它的右缘接着铲（跨屏一镜到底）
            if case .ground = sweepers[i].surface, let exitCb = onPlowExit,
               sweepers[i].node.position.x - sweepers[i].frontOffset <= 0 {
                if exitCb(max(0, sweepers[i].waveMass), sweepers[i].speed) {
                    sweepers[i].handedOff = true
                    sweepers[i].waveMass = 0
                    sweepers[i].pushWave.path = nil
                    sweepers[i].frostedWave?.path = nil
                    continue
                }
            }

            let front = sweepers[i].node.position.x - sweepers[i].frontOffset
            let gathered = burstCleanupColumns(in: p, on: sweepers[i].surface,
                                               from: sweepers[i].prevFrontX, to: front, budget: &budget)
            poofBalls(from: sweepers[i].prevFrontX, to: front, on: p)
            sweepers[i].prevFrontX = front

            // Update snow ridge pushed in front of the plow blade (clamped to window/Dock edge so pushed snow cascades down instead of floating in mid-air)
            var waveM = max(0, min(32, sweepers[i].waveMass * (1 - dt * 1.4) + gathered * 0.28))
            var w = 18 + waveM * 1.5
            let h = 5 + waveM * 0.72
            if case .ground = sweepers[i].surface {
                // ground spans full screen width
            } else {
                let sc = max(0.2, abs(sweepers[i].node.xScale))
                let maxLocalX = (sweepers[i].node.position.x - p.minX) / sc
                if maxLocalX < 37 + w {
                    let shed = min(waveM, max(4.0, waveM * 9.0) * dt)
                    waveM = max(0, waveM - shed)
                    let dropCount = min(6, max(1, Int(ceil(shed * 0.9))))
                    for _ in 0..<dropCount where budget > 0 {
                        spawnClump(at: CGPoint(x: p.minX - rnd(0, 6), y: p.topY + rnd(0, 8)),
                                   vel: CGVector(dx: rnd(-95, -22), dy: rnd(-35, 35)),
                                   sourceID: -3, canSettle: true, settleBelowY: p.topY)
                        budget -= 1
                    }
                    w = max(0, min(w, maxLocalX - 37))
                }
            }
            sweepers[i].waveMass = waveM
            if waveM > 0.6 && w >= 3 {
                let wp = CGMutablePath()
                wp.move(to: CGPoint(x: 37, y: 0))
                wp.addQuadCurve(to: CGPoint(x: 37 + w * 0.45, y: h), control: CGPoint(x: 37 + w * 0.15, y: h * 0.9))
                wp.addQuadCurve(to: CGPoint(x: 37 + w, y: 0), control: CGPoint(x: 37 + w * 0.78, y: h * 0.65))
                wp.closeSubpath()
                sweepers[i].pushWave.path = wp
                sweepers[i].frostedWave?.path = wp
            } else {
                sweepers[i].pushWave.path = nil
                sweepers[i].frostedWave?.path = nil
            }

            if sweepers[i].node.position.x <= sweepers[i].endX {
                let swNode = sweepers[i].node
                switch sweepers[i].surface {
                case .window(_), .dock:
                    // 铲雪车刚离开窗口或 Dock 左缘时：余雪瀑布倾泻 + 车头立刻下沉前倾翻落消散
                    swNode.removeAllActions()
                    sweepers[i].pushWave.path = nil
                    let dropPt = swNode.position
                    for _ in 0..<12 {
                        spawnClump(at: CGPoint(x: p.minX + rnd(-5, 4), y: p.topY + rnd(2, 12)),
                                   vel: CGVector(dx: rnd(-110, -25), dy: rnd(-20, 65)),
                                   sourceID: -3, canSettle: true, settleBelowY: p.topY)
                    }
                    spawnBurstParticles(at: CGPoint(x: dropPt.x - 10, y: dropPt.y + 12), hearts: false)
                    let sc = max(0.3, abs(swNode.xScale))
                    let arc = CGMutablePath()
                    arc.move(to: dropPt)
                    arc.addQuadCurve(to: CGPoint(x: dropPt.x - 54 * sc, y: max(-40, dropPt.y - 210)),
                                     control: CGPoint(x: dropPt.x - 24 * sc, y: dropPt.y - 2))
                    let follow = SKAction.follow(arc, asOffset: false, orientToPath: false, duration: 0.72)
                    follow.timingMode = .easeIn
                    let tumble = SKAction.rotate(byAngle: 0.96, duration: 0.72)
                    let shrink = SKAction.group([.scaleX(to: -sc * 0.55, duration: 0.72),
                                                 .scaleY(to: sc * 0.55, duration: 0.72)])
                    let fade = SKAction.sequence([.wait(forDuration: 0.32), .fadeOut(withDuration: 0.40)])
                    swNode.run(.sequence([.group([follow, tumble, shrink, fade]), .removeFromParent()]))
                case .ground:
                    swNode.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
                    sweepers[i].frostedNode?.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
                }
                finished.append(i)
            }
        }
        for i in finished.reversed() { sweepers.remove(at: i) }
        if sweepers.isEmpty { finishCleanup() }
    }

    /// Four cute festive snowplow styles facing +x (caller flips xScale = -scale to drive right-to-left).
    /// 0: 经典工程黄  1: 圣诞红快车  2: 姜饼糖果车  3: 冰晶雪橇铲
    func makeSnowplow(style: Int = 0) -> (SKNode, SKShapeNode) {
        let n = SKNode()

        func shape(_ s: SKShapeNode, _ color: NSColor, _ pos: CGPoint, z: CGFloat = 0) -> SKShapeNode {
            s.fillColor = color
            s.strokeColor = .clear
            s.position = pos
            s.zPosition = z
            return s
        }

        let (bodyMain, bodyTrim, bedAccent, beaconCol, glassCol, bladeCol, bladeEdgeCol): (NSColor, NSColor, NSColor, NSColor, NSColor, NSColor, NSColor) = {
            switch style {
            case 1: // 圣诞红快车
                return (NSColor(calibratedRed: 0.86, green: 0.16, blue: 0.20, alpha: 1),
                        NSColor(calibratedRed: 0.96, green: 0.78, blue: 0.24, alpha: 1),
                        NSColor(calibratedRed: 0.14, green: 0.54, blue: 0.30, alpha: 1),
                        NSColor(calibratedRed: 1.00, green: 0.86, blue: 0.28, alpha: 1),
                        NSColor(calibratedRed: 0.72, green: 0.90, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.94, green: 0.80, blue: 0.36, alpha: 1),
                        NSColor(calibratedRed: 0.72, green: 0.52, blue: 0.14, alpha: 1))
            case 2: // 姜饼糖果车
                return (NSColor(calibratedRed: 0.74, green: 0.44, blue: 0.22, alpha: 1),
                        NSColor(calibratedRed: 0.99, green: 0.97, blue: 0.94, alpha: 1),
                        NSColor(calibratedRed: 0.90, green: 0.22, blue: 0.28, alpha: 1),
                        NSColor(calibratedRed: 1.00, green: 0.46, blue: 0.62, alpha: 1),
                        NSColor(calibratedRed: 0.76, green: 0.92, blue: 0.98, alpha: 1),
                        NSColor(calibratedRed: 0.98, green: 0.95, blue: 0.92, alpha: 1),
                        NSColor(calibratedRed: 0.88, green: 0.22, blue: 0.28, alpha: 1))
            case 3: // 冰晶雪橇铲
                return (NSColor(calibratedRed: 0.32, green: 0.72, blue: 0.96, alpha: 1),
                        NSColor(calibratedRed: 0.86, green: 0.96, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.20, green: 0.48, blue: 0.80, alpha: 1),
                        NSColor(calibratedRed: 0.68, green: 0.94, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.90, green: 0.98, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.82, green: 0.94, blue: 1.00, alpha: 1),
                        NSColor(calibratedRed: 0.42, green: 0.72, blue: 0.92, alpha: 1))
            default: // 0 经典工程黄
                return (NSColor(calibratedRed: 0.98, green: 0.76, blue: 0.14, alpha: 1),
                        NSColor(calibratedRed: 0.85, green: 0.60, blue: 0.08, alpha: 1),
                        NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.22, alpha: 1),
                        NSColor(calibratedRed: 1.00, green: 0.45, blue: 0.08, alpha: 1),
                        NSColor(calibratedRed: 0.66, green: 0.84, blue: 0.98, alpha: 1),
                        NSColor(calibratedRed: 0.76, green: 0.80, blue: 0.86, alpha: 1),
                        NSColor(calibratedRed: 0.52, green: 0.56, blue: 0.62, alpha: 1))
            }
        }()

        let charcoal = NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.22, alpha: 1)
        let tire = NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.15, alpha: 1)
        let hub = NSColor(calibratedRed: 0.62, green: 0.66, blue: 0.72, alpha: 1)

        // Cargo load in truck bed (gifts on Santa Red, snow mound on others)
        if style == 1 {
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 11, height: 10), cornerRadius: 1.5),
                             NSColor(calibratedRed: 0.14, green: 0.60, blue: 0.34, alpha: 1), CGPoint(x: -24, y: 27), z: 1))
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 2.5, height: 10)),
                             bodyTrim, CGPoint(x: -24, y: 27), z: 1.5))
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 12, height: 12), cornerRadius: 1.5),
                             bodyTrim, CGPoint(x: -11, y: 28), z: 1))
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 2.5, height: 12)),
                             bodyMain, CGPoint(x: -11, y: 28), z: 1.5))
        } else {
            let loadPath = CGMutablePath()
            loadPath.move(to: CGPoint(x: -32, y: 24))
            loadPath.addQuadCurve(to: CGPoint(x: -4, y: 24), control: CGPoint(x: -18, y: 31))
            loadPath.closeSubpath()
            n.addChild(shape(SKShapeNode(path: loadPath), NSColor(calibratedWhite: 0.98, alpha: 1), .zero, z: 1))
        }

        // Rear bed
        let bed = shape(SKShapeNode(rectOf: CGSize(width: 32, height: 16), cornerRadius: 3.5), bodyMain, CGPoint(x: -18, y: 16), z: 2)
        n.addChild(bed)

        if style == 2 {
            // Gingerbread candy-cane stripes + icing scallops
            for sx in [-27.0, -19.0, -11.0] as [CGFloat] {
                let stripe = SKShapeNode(rectOf: CGSize(width: 3.5, height: 9), cornerRadius: 1)
                stripe.zRotation = -0.38
                n.addChild(shape(stripe, bedAccent, CGPoint(x: sx, y: 13), z: 3))
            }
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 32, height: 3), cornerRadius: 1.5), bodyTrim, CGPoint(x: -18, y: 23), z: 3))
            for cx in [-26.0, -18.0, -10.0] as [CGFloat] {
                let gumdrop = shape(SKShapeNode(circleOfRadius: 1.8), cx == -18 ? NSColor.systemGreen : bedAccent, CGPoint(x: cx, y: 20), z: 3.5)
                n.addChild(gumdrop)
            }
        } else if style == 1 {
            // Santa Red gold belt + holly wreath on side
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 32, height: 3), cornerRadius: 1.2), bodyTrim, CGPoint(x: -18, y: 16), z: 3))
            let wreath = SKShapeNode(circleOfRadius: 4.5)
            wreath.fillColor = .clear
            wreath.strokeColor = bedAccent
            wreath.lineWidth = 2.4
            wreath.position = CGPoint(x: -18, y: 16)
            wreath.zPosition = 3.5
            n.addChild(wreath)
            n.addChild(shape(SKShapeNode(circleOfRadius: 1.3), bodyMain, CGPoint(x: -18, y: 20), z: 4))
        } else if style == 3 {
            // Ice crystal stripe + snow sparkles
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 32, height: 3.5), cornerRadius: 1.5), bodyTrim, CGPoint(x: -18, y: 16), z: 3))
            for sx in [-25.0, -18.0, -11.0] as [CGFloat] {
                n.addChild(shape(SKShapeNode(circleOfRadius: 1.6), .white, CGPoint(x: sx, y: 16), z: 3.5))
            }
        } else {
            for sx in [-27.0, -19.0, -11.0] as [CGFloat] {
                let stripe = SKShapeNode(rectOf: CGSize(width: 3.5, height: 9), cornerRadius: 1)
                stripe.zRotation = -0.38
                n.addChild(shape(stripe, bedAccent, CGPoint(x: sx, y: 13), z: 3))
            }
        }

        // Cab
        n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 24, height: 22), cornerRadius: 4.5), bodyMain, CGPoint(x: 11, y: 19), z: 2))
        n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 23, height: 3.5), cornerRadius: 1.7), bodyTrim, CGPoint(x: 11, y: 29.2), z: 3))
        n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 12, height: 10), cornerRadius: 2), glassCol, CGPoint(x: 15, y: 22), z: 3))

        // Roof beacon：柔光晕改用复用径向纹理精灵（原 半径6.5 + glowWidth 4.5 = 总半径 11）
        let beaconGlow = makeGlowSprite(texture: glowTex, color: beaconCol,
                                        size: CGSize(width: 22, height: 22), alpha: 0.85)
        beaconGlow.position = CGPoint(x: 12, y: 33.5)
        beaconGlow.zPosition = 4
        n.addChild(beaconGlow)
        n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 5.5, height: 4.2), cornerRadius: 1.5), beaconCol, CGPoint(x: 12, y: 32.5), z: 5))
        beaconGlow.run(.repeatForever(.sequence([.fadeAlpha(to: 0.95, duration: 0.26),
                                                 .fadeAlpha(to: 0.16, duration: 0.26)])))

        // Chassis / runners
        if style == 3 {
            // Sleigh runners on Ice Crystal style
            let runner = CGMutablePath()
            runner.move(to: CGPoint(x: -35, y: 2))
            runner.addLine(to: CGPoint(x: 24, y: 2))
            runner.addQuadCurve(to: CGPoint(x: 31, y: 8), control: CGPoint(x: 30, y: 2))
            let rNode = SKShapeNode(path: runner)
            rNode.strokeColor = bodyTrim
            rNode.lineWidth = 3.2
            rNode.lineCap = .round
            rNode.zPosition = 4
            n.addChild(rNode)
            for sx in [-20.0, 14.0] as [CGFloat] {
                n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 3, height: 6), cornerRadius: 1), bodyTrim, CGPoint(x: sx, y: 5), z: 3))
            }
        } else {
            n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 60, height: 5), cornerRadius: 2), charcoal, CGPoint(x: -4, y: 7), z: 3))
            for wx in [-20.0, 14.0] as [CGFloat] {
                let w = SKNode()
                w.position = CGPoint(x: wx, y: 5.5)
                w.zPosition = 4
                w.addChild(shape(SKShapeNode(circleOfRadius: 5.5), tire, .zero))
                w.addChild(shape(SKShapeNode(circleOfRadius: 2.3), hub, .zero, z: 1))
                let spoke = shape(SKShapeNode(rectOf: CGSize(width: 3.5, height: 1)), tire, .zero, z: 2)
                w.addChild(spoke)
                w.run(.repeatForever(.rotate(byAngle: -.pi * 2, duration: 0.45 / Double(max(0.5, Cfg.plowSpeedScale)))))
                n.addChild(w)
            }
        }

        // Front plow arm & curved blade
        n.addChild(shape(SKShapeNode(rectOf: CGSize(width: 14, height: 3.5), cornerRadius: 1.5), bladeEdgeCol, CGPoint(x: 28, y: 6), z: 2))
        let bladePath = CGMutablePath()
        bladePath.move(to: CGPoint(x: 32, y: 18))
        bladePath.addQuadCurve(to: CGPoint(x: 39, y: 0.5), control: CGPoint(x: 34, y: 7))
        bladePath.addLine(to: CGPoint(x: 35, y: 0.5))
        bladePath.addQuadCurve(to: CGPoint(x: 29, y: 17), control: CGPoint(x: 31, y: 7))
        bladePath.closeSubpath()
        let blade = shape(SKShapeNode(path: bladePath), bladeCol, .zero, z: 4)
        blade.strokeColor = bladeEdgeCol
        blade.lineWidth = 0.8
        n.addChild(blade)

        // Snow ridge wave pushed in front of blade
        let wave = SKShapeNode()
        wave.fillColor = NSColor(calibratedWhite: 0.99, alpha: 0.97)
        wave.strokeColor = NSColor(calibratedRed: 0.78, green: 0.85, blue: 0.96, alpha: 0.7)
        wave.lineWidth = 0.6
        wave.zPosition = 5
        n.addChild(wave)

        // Subtle engine vibration bounce
        n.run(.repeatForever(.sequence([.moveBy(x: 0, y: 0.8, duration: 0.09),
                                        .moveBy(x: 0, y: -0.8, duration: 0.09)])))
        return (n, wave)
    }

    // MARK: Extra actions (Build Snowman, Shake It Off, Snow Burst)

    func buildRandomSnowman() {
        // 75% 概率优先在 Dock 顶部空位生成，25% 在屏幕底部空位生成（若 Dock 不可用则回落到地面）
        var targetPile: Pile? = nil
        var targetX: CGFloat = size.width * 0.5

        func pickOpenColumn(in p: Pile, minGap: CGFloat, margin: Int) -> Int? {
            guard p.count > margin * 2 else { return nil }
            var candidates: [Int] = []
            for c in margin..<(p.count - margin) where !p.occ[c] {
                let x = p.colX(c)
                if !balls.contains(where: { !$0.falling && abs($0.x - x) < minGap }) {
                    candidates.append(c)
                }
            }
            return candidates.randomElement()
        }

        let preferDock = (dockPile != nil) && (Double.random(in: 0...1) < 0.75)
        if preferDock, let d = dockPile, let pick = pickOpenColumn(in: d, minGap: 44, margin: 8) {
            targetPile = d
            targetX = d.colX(pick)
        }
        if targetPile == nil, let g = ground, let pick = pickOpenColumn(in: g, minGap: 55, margin: 14) {
            targetPile = g
            targetX = g.colX(pick)
        }
        if targetPile == nil, let d = dockPile, d.count > 20 {
            let pick = Int.random(in: 8..<(d.count - 8))
            targetPile = d
            targetX = d.colX(pick)
        }
        if targetPile == nil, let g = ground {
            targetPile = g
            targetX = rnd(80, max(90, size.width - 80))
        }
        guard let pile = targetPile else { return }

        let radii: [CGFloat] = pile === dockPile ? [17, 12.5, 9] : [22, 16, 11.5]
        var st: [Snowball] = []
        for (idx, r) in radii.enumerated() {
            let b = Snowball(body: ballTex!, specks: speckTex!)
            b.r = r
            b.x = targetX
            if idx == 0 {
                b.pile = pile
                b.y = pile.topY + r - 1.5
            } else {
                let under = st[idx - 1]
                b.below = under
                b.y = under.y + under.r + r * 0.82
            }
            b.node.zPosition = 6.5 + CGFloat(idx) * 0.3
            b.layout()
            b.node.setScale(0.2)
            b.node.run(.sequence([.wait(forDuration: Double(idx) * 0.08),
                                  .scale(to: 1.08, duration: 0.14),
                                  .scale(to: 1.0, duration: 0.08)]))
            world.addChild(b.node)
            balls.append(b)
            st.append(b)
        }
        makeSnowman(st)
        trimBalls()
    }

    func shakeItOff() {
        for (id, p) in piles {
            release(p, vel: CGVector(dx: rnd(-260, 260), dy: rnd(260, 440)), id: id)
            p.redraw()
        }
        if let d = dockPile {
            release(d, vel: CGVector(dx: rnd(-240, 240), dy: rnd(240, 400)), id: SnowScene.dockID)
            d.redraw()
        }
        if let g = ground {
            release(g, vel: CGVector(dx: rnd(-220, 220), dy: rnd(280, 460)), id: -4)
            g.redraw()
        }
        for b in balls where !b.falling && !b.dragging {
            removeDecor(stackOf: b)
            b.drop(vel: CGVector(dx: rnd(-220, 220), dy: rnd(200, 380)), keepStack: false, burst: true)
        }
    }

    func snowBurst() {
        let count = Cfg.saveBattery ? 110 : 220
        for _ in 0..<count {
            spawnFlake(y: size.height + rnd(4, 240), burst: true)
        }
    }

    func syncDriftDepth() {
        for p in piles.values { p.updateMaxH(Cfg.windowPileMax); p.redraw() }
        dockPile?.updateMaxH(Cfg.dockPileMax)
        dockPile?.redraw()
        ground?.updateMaxH(Cfg.groundPileMax)
        ground?.redraw()
    }

    func setSnowOnWindows(_ on: Bool) {
        Cfg.snowOnWindows = on
        if !on {
            for (id, p) in piles {
                release(p, vel: .zero, id: id)
                p.remove()
            }
            piles.removeAll()
            lastRect.removeAll()
            order.removeAll()
            computeOcclusion()
            ground?.redraw()
        }
    }

    func setSnowOnDock(_ on: Bool) {
        Cfg.snowOnDock = on
        if !on {
            if let p = dockPile {
                release(p, vel: .zero, id: SnowScene.dockID)
                p.remove()
                dockPile = nil
            }
            if !Cfg.christmasTreesEnabled && !Cfg.dockBuddyEnabled {
                dockRect = nil
            }
            dockIsEstimated = false
            computeOcclusion()
            ground?.redraw()
            onDockStatusChange?()
        } else {
            dockAcc = 1.0
        }
    }

    // MARK: Reindeer flyby

    /// 跨屏飞行参数：从左侧边缘进入并向右飞（主屏发起 & 邻居接力共用）
    /// - fromLeft: 是否从左边缘进入向右飞；nil=保持旧的随机方向（手动触发用）
    /// - inheritedSanta/inheritedDrop/inheritedCount: 从上一屏继承的状态，保证整段旅程是一头带礼物的圣诞老人
    /// - yFraction: 飞行高度（占屏高比例），跨屏时沿用让高度连贯
    /// - playSound: 只有第一屏响铃，接力屏静音
    func startReindeer(forceWithSanta: Bool? = nil, userInitiated: Bool = false,
                       fromLeft: Bool? = nil, inheritedSanta: Bool? = nil,
                       inheritedDrop: Bool? = nil, inheritedCount: Int? = nil,
                       yFraction: CGFloat? = nil, playSound: Bool = true,
                       isRelay: Bool = false) {
        let withSanta = inheritedSanta ?? forceWithSanta ?? Cfg.santaWithReindeer
        if forceWithSanta != nil || inheritedSanta != nil {
            reindeer?.removeAllActions()
            reindeer?.removeFromParent()
            reindeer = nil
        } else {
            guard !cleanupActive, reindeer == nil else { return }
        }
        lastReindeerT = t
        let r = makeReindeer(withSanta: withSanta)
        // 跨屏接力固定从左向右；手动触发仍用随机方向
        let leftToRight = fromLeft ?? Bool.random()
        reindeerDir = leftToRight ? 1 : -1
        santaDropAcc = 0.22
        if let inherited = inheritedDrop {
            santaDropActiveThisFlight = inherited
        } else if withSanta {
            santaFlightCount += 1
            // 前五次登场掉礼概率较高，之后平滑递减并无限趋近于 50%
            let dropChance = 0.50 + 0.48 * pow(0.74, Double(santaFlightCount - 1))
            santaDropActiveThisFlight = Double.random(in: 0..<1) < dropChance
        } else {
            santaDropActiveThisFlight = false
        }
        if let count = inheritedCount { santaFlightCount = count }
        let margin: CGFloat = withSanta ? 210 : 140
        // 高度用比例，跨屏时按各自屏高换算，视觉连贯
        let yFrac = yFraction ?? rnd(0.78, 0.90)
        reindeerHandoffFired = false
        reindeerSantaThisFlight = withSanta
        reindeerYFrac = yFrac
        // 接力进场的这一屏从本屏左缘（x=0）起步，正好接住上一屏右缘的位置，不留空档
        let startX: CGFloat = leftToRight ? (isRelay ? 0 : -margin) : size.width + margin
        r.position = CGPoint(x: startX, y: size.height * yFrac)
        r.xScale = leftToRight ? 1 : -1
        r.zPosition = 600
        world.addChild(r)
        reindeer = r
        NotificationCenter.default.post(name: Notification.Name("SnowTaleReindeerRelay"),
                                        object: "TAKEOFF on display \(display?.id ?? 0) leftToRight=\(leftToRight) santa=\(withSanta) inherited=\(inheritedSanta != nil)")
        // 雪橇起飞不再播登场提示音（按要求移除），只保留「🔔 铃」开关控制的普通铃声
        if playSound && Cfg.jingle && (allowsAudio || userInitiated) {
            Jingle.shared.play()
        }

        // 接力改在 update 里按位置精确触发（见 SnowScene.update），这里只负责飞完整段动画
        let fly = SKAction.moveTo(x: leftToRight ? size.width + margin : -margin,
                                  duration: TimeInterval(Cfg.reindeerFlightDuration))
        // 接力进场的那一屏用 easeOut 起步：保持上一屏飞出时的速度，衔接更顺
        fly.timingMode = isRelay ? .easeOut : .easeInEaseOut
        let wobble = SKAction.repeat(.sequence([.moveBy(x: 0, y: 6, duration: 0.75),
                                                .moveBy(x: 0, y: -6, duration: 0.75)]),
                                     count: max(1, Int(ceil(Cfg.reindeerFlightDuration / 1.5))))
        r.run(.sequence([.group([fly, wobble]), .run { [weak self, weak r] in
            guard let self = self, let r = r else { return }
            r.removeFromParent()
            if self.reindeer === r { self.reindeer = nil }
        }]))
    }

    func makeReindeer(withSanta: Bool) -> SKNode {
        let n = SKNode()
        let rig = SKNode()
        n.addChild(rig)

        func shape(_ s: SKShapeNode, _ color: NSColor, _ pos: CGPoint, z: CGFloat = 0) -> SKShapeNode {
            s.fillColor = color
            s.strokeColor = .clear
            s.position = pos
            s.zPosition = z
            return s
        }

        let brown = NSColor(red: 0.48, green: 0.27, blue: 0.13, alpha: 1)
        let darkBrown = NSColor(red: 0.34, green: 0.18, blue: 0.09, alpha: 1)
        let midBrown = NSColor(red: 0.41, green: 0.22, blue: 0.11, alpha: 1)
        let antlerBrown = NSColor(red: 0.24, green: 0.12, blue: 0.06, alpha: 1)
        let belly = NSColor(red: 0.76, green: 0.56, blue: 0.35, alpha: 1)
        let cream = NSColor(red: 0.90, green: 0.76, blue: 0.56, alpha: 1)
        let red = NSColor(red: 0.88, green: 0.12, blue: 0.14, alpha: 1)
        let deepRed = NSColor(red: 0.66, green: 0.08, blue: 0.10, alpha: 1)
        let gold = NSColor(red: 0.96, green: 0.74, blue: 0.22, alpha: 1)
        let green = NSColor(red: 0.12, green: 0.48, blue: 0.25, alpha: 1)
        let sackBrown = NSColor(red: 0.56, green: 0.36, blue: 0.18, alpha: 1)

        func makeDeer(color: NSColor, lead: Bool, phase: TimeInterval) -> SKNode {
            let deer = SKNode()
            let tailPath = CGMutablePath()
            tailPath.move(to: CGPoint(x: -31, y: 5))
            tailPath.addLine(to: CGPoint(x: -47, y: 13))
            tailPath.addLine(to: CGPoint(x: -42, y: -2))
            tailPath.closeSubpath()
            deer.addChild(shape(SKShapeNode(path: tailPath), cream, .zero, z: -1))
            deer.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 67, height: 34)), color, CGPoint(x: -2, y: 0)))
            deer.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 43, height: 14)), belly, CGPoint(x: 1, y: -6), z: 1))
            // 圣诞红金铃铛颈环
            let collar = shape(SKShapeNode(rectOf: CGSize(width: 11, height: 22), cornerRadius: 4), red, CGPoint(x: 25, y: 4), z: 1.5)
            collar.zRotation = -0.35
            deer.addChild(collar)
            deer.addChild(shape(SKShapeNode(circleOfRadius: 3.4), gold, CGPoint(x: 31, y: -5), z: 2))

            deer.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 27, height: 31)), color, CGPoint(x: 35, y: 11), z: 1))
            deer.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 25, height: 14)), cream, CGPoint(x: 50, y: 5), z: 2))
            deer.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 9, height: 14)), cream, CGPoint(x: 28, y: 24), z: 1))
            deer.addChild(shape(SKShapeNode(circleOfRadius: 2.1), antlerBrown, CGPoint(x: 42, y: 15), z: 3))

            for baseX in [29.0, 41.0] as [CGFloat] {
                let antler = SKNode()
                antler.position = CGPoint(x: baseX, y: 23)
                antler.zPosition = -1
                let stem = SKShapeNode(rectOf: CGSize(width: 3, height: 24), cornerRadius: 1.5)
                stem.zRotation = 0.12
                antler.addChild(shape(stem, antlerBrown, CGPoint(x: 0, y: 10)))
                for (y, angle, x) in [(9.0, -0.85, -5.0), (15.0, 0.8, 5.0), (21.0, -0.75, -5.0)] {
                    let branch = SKShapeNode(rectOf: CGSize(width: 2.5, height: 13), cornerRadius: 1.2)
                    branch.zRotation = CGFloat(angle)
                    antler.addChild(shape(branch, antlerBrown, CGPoint(x: CGFloat(x), y: CGFloat(y))))
                }
                deer.addChild(antler)
            }

            if lead {
                // 红鼻柔光晕：复用径向纹理精灵（原 半径8 + glowWidth 6 = 总半径 14）
                let glow = makeGlowSprite(texture: glowTex, color: red,
                                          size: CGSize(width: 28, height: 28), alpha: 0.6)
                glow.position = CGPoint(x: 63, y: 6); glow.zPosition = 2
                deer.addChild(glow)
                deer.addChild(shape(SKShapeNode(circleOfRadius: 4.4), red, CGPoint(x: 63, y: 6), z: 3))
            } else {
                deer.addChild(shape(SKShapeNode(circleOfRadius: 2.8), darkBrown, CGPoint(x: 62, y: 6), z: 3))
            }

            for (i, x) in [-24.0, -9.0, 9.0, 24.0].enumerated() {
                let leg = SKNode()
                leg.position = CGPoint(x: CGFloat(x), y: -10)
                leg.zPosition = -1
                leg.addChild(shape(SKShapeNode(rectOf: CGSize(width: 5, height: 26), cornerRadius: 2),
                                   color, CGPoint(x: 0, y: -11)))
                deer.addChild(leg)
                let a: CGFloat = i.isMultiple(of: 2) ? 0.72 : -0.72
                let gallop = SKAction.repeatForever(.sequence([.rotate(toAngle: a, duration: 0.17),
                                                               .rotate(toAngle: -a, duration: 0.17)]))
                leg.run(.sequence([.wait(forDuration: phase + Double(i) * 0.025), gallop]))
            }
            return deer
        }

        // 多匹驯鹿团队：领航鲁道夫 + 3 匹并驾齐驱的驯鹿（共 4 匹协同牵引）
        let deerSpecs: [(pos: CGPoint, scale: CGFloat, color: NSColor, lead: Bool, phase: TimeInterval, z: CGFloat)] = withSanta ? [
            (CGPoint(x: 12,  y: -2), 0.82, darkBrown, false, 0.10, 0.8),
            (CGPoint(x: 34,  y:  9), 0.78, midBrown,  false, 0.04, 1.0),
            (CGPoint(x: 84,  y:  4), 0.76, darkBrown, false, 0.12, 1.4),
            (CGPoint(x: 128, y: 15), 0.74, brown,     true,  0.00, 1.8),
        ] : [
            (CGPoint(x: 15,  y:  0), 0.82, darkBrown, false, 0.08, 1.0),
            (CGPoint(x: 78,  y: 13), 0.72, brown,     true,  0.00, 2.0),
        ]

        let reinPath = CGMutablePath()
        for spec in deerSpecs {
            reinPath.move(to: CGPoint(x: -46, y: 12))
            reinPath.addQuadCurve(to: CGPoint(x: spec.pos.x + 28 * spec.scale, y: spec.pos.y + 8 * spec.scale),
                                  control: CGPoint(x: (spec.pos.x - 46) * 0.5, y: spec.pos.y - 6))
        }
        let reins = SKShapeNode(path: reinPath)
        reins.strokeColor = gold
        reins.lineWidth = 1.6
        reins.lineCap = .round
        reins.zPosition = 0.5
        rig.addChild(reins)

        for spec in deerSpecs {
            let d = makeDeer(color: spec.color, lead: spec.lead, phase: spec.phase)
            d.position = spec.pos
            d.setScale(spec.scale)
            d.zPosition = spec.z
            rig.addChild(d)
        }

        // 复古红金雕花圣诞雪橇
        let sleighBody = CGMutablePath()
        sleighBody.move(to: CGPoint(x: -130, y: 12))
        sleighBody.addQuadCurve(to: CGPoint(x: -44, y: 10), control: CGPoint(x: -88, y: 4))
        sleighBody.addQuadCurve(to: CGPoint(x: -34, y: -19), control: CGPoint(x: -36, y: -8))
        sleighBody.addLine(to: CGPoint(x: -116, y: -19))
        sleighBody.addQuadCurve(to: CGPoint(x: -130, y: 12), control: CGPoint(x: -129, y: -4))
        sleighBody.closeSubpath()
        rig.addChild(shape(SKShapeNode(path: sleighBody), red, .zero, z: 3))

        let trim = SKShapeNode(rectOf: CGSize(width: 86, height: 5.5), cornerRadius: 2.8)
        rig.addChild(shape(trim, gold, CGPoint(x: -86, y: 9), z: 4))
        let back = SKShapeNode(rectOf: CGSize(width: 11, height: 56), cornerRadius: 5.5)
        back.zRotation = -0.14
        rig.addChild(shape(back, deepRed, CGPoint(x: -124, y: 22), z: 3))

        let runnerPath = CGMutablePath()
        runnerPath.move(to: CGPoint(x: -132, y: -31))
        runnerPath.addCurve(to: CGPoint(x: -42, y: -31), control1: CGPoint(x: -112, y: -38), control2: CGPoint(x: -64, y: -38))
        runnerPath.addQuadCurve(to: CGPoint(x: -24, y: -14), control: CGPoint(x: -22, y: -32))
        let runner = SKShapeNode(path: runnerPath)
        runner.strokeColor = gold
        runner.lineWidth = 5
        runner.lineCap = .round
        runner.zPosition = 2
        rig.addChild(runner)
        for x in [-108.0, -52.0] as [CGFloat] {
            let strut = SKShapeNode(rectOf: CGSize(width: 4, height: 18), cornerRadius: 2)
            rig.addChild(shape(strut, gold, CGPoint(x: x, y: -23), z: 2))
        }

        func addGift(at p: CGPoint, size: CGSize, color: NSColor, ribbon: NSColor) {
            let gift = SKNode()
            gift.position = p
            gift.zPosition = 2.4
            gift.addChild(shape(SKShapeNode(rectOf: size, cornerRadius: 2), color, .zero))
            gift.addChild(shape(SKShapeNode(rectOf: CGSize(width: 4, height: size.height)), ribbon, .zero, z: 1))
            gift.addChild(shape(SKShapeNode(rectOf: CGSize(width: size.width, height: 4)), ribbon, .zero, z: 1))
            rig.addChild(gift)
        }

        if withSanta {
            // 鼓鼓囊囊装满礼物的经典圣诞麻袋
            rig.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 34, height: 34)), sackBrown, CGPoint(x: -102, y: 18), z: 2.2))
            addGift(at: CGPoint(x: -108, y: 31), size: CGSize(width: 15, height: 14), color: green, ribbon: gold)
            addGift(at: CGPoint(x: -94, y: 29), size: CGSize(width: 14, height: 16), color: cream, ribbon: red)

            // 还原经典的写实圣诞老人形象：白毛皮领大红棉袄、宽腰带金扣、分层浓密白胡须与红帽白毛球
            let santa = SKNode()
            santa.position = CGPoint(x: -66, y: 20)
            santa.zPosition = 3.5

            // 宽大红色圣诞外套 + 胸前/袖口白色蓬松毛皮滚边
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 32, height: 30)), red, CGPoint(x: -1, y: -2), z: 0))
            santa.addChild(shape(SKShapeNode(rectOf: CGSize(width: 5.5, height: 24), cornerRadius: 2.5), .white, CGPoint(x: 4, y: -2), z: 0.6))
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 24, height: 8)), .white, CGPoint(x: 0, y: 10), z: 0.8))
            santa.addChild(shape(SKShapeNode(rectOf: CGSize(width: 28, height: 5.5), cornerRadius: 2),
                                 NSColor(white: 0.10, alpha: 1), CGPoint(x: -1, y: -6), z: 1))
            santa.addChild(shape(SKShapeNode(rectOf: CGSize(width: 7.5, height: 6.5), cornerRadius: 1.2),
                                 gold, CGPoint(x: 4, y: -6), z: 1.2))

            // 圆润红润笑脸 + 浓密大白胡须 + 弯翘小胡子 + 双眼眉
            let face = NSColor(red: 0.99, green: 0.82, blue: 0.72, alpha: 1)
            santa.addChild(shape(SKShapeNode(circleOfRadius: 10.5), face, CGPoint(x: 1, y: 16), z: 1.2))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 2.6), red.withAlphaComponent(0.45), CGPoint(x: 2.5, y: 14), z: 1.6))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 2.6), red.withAlphaComponent(0.45), CGPoint(x: 8.5, y: 14), z: 1.6))
            // 浓密大胡须
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 22, height: 18)), .white, CGPoint(x: 3, y: 7), z: 2.0))
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 14, height: 11)), .white, CGPoint(x: 5, y: 2), z: 2.1))
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 13, height: 5)), .white, CGPoint(x: 6, y: 12), z: 2.5))
            // 眉眼鼻
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 4.5, height: 2)), .white, CGPoint(x: 2, y: 21), z: 2.5))
            santa.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 4.5, height: 2)), .white, CGPoint(x: 7.5, y: 21), z: 2.5))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 1.4), NSColor(white: 0.14, alpha: 1), CGPoint(x: 2.8, y: 18.5), z: 2.5))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 1.4), NSColor(white: 0.14, alpha: 1), CGPoint(x: 7.5, y: 18.5), z: 2.5))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 2.4), red, CGPoint(x: 7.8, y: 15.2), z: 2.8))

            // 垂坠感十足的经典红帽 + 蓬松白毛边与大白毛球
            let hatP = CGMutablePath()
            hatP.move(to: CGPoint(x: -9, y: 21))
            hatP.addLine(to: CGPoint(x: 11, y: 21))
            hatP.addQuadCurve(to: CGPoint(x: -16, y: 31), control: CGPoint(x: -2, y: 38))
            hatP.closeSubpath()
            santa.addChild(shape(SKShapeNode(path: hatP), red, .zero, z: 3))
            santa.addChild(shape(SKShapeNode(rectOf: CGSize(width: 22, height: 6), cornerRadius: 3), .white, CGPoint(x: 1, y: 21), z: 3.3))
            santa.addChild(shape(SKShapeNode(circleOfRadius: 4.0), .white, CGPoint(x: -16, y: 31), z: 3.4))

            // 一手拉着金色缰绳，另一手热情挥舞招呼
            let reinArm = SKNode()
            reinArm.position = CGPoint(x: 8, y: 4)
            reinArm.zPosition = 3.5
            reinArm.addChild(shape(SKShapeNode(rectOf: CGSize(width: 17, height: 6.5), cornerRadius: 3), red, CGPoint(x: 7, y: 0)))
            reinArm.addChild(shape(SKShapeNode(circleOfRadius: 3.8), .white, CGPoint(x: 16, y: 0), z: 1))
            santa.addChild(reinArm)

            let waveArm = SKNode()
            waveArm.position = CGPoint(x: -4, y: 8)
            waveArm.zPosition = 3.6
            waveArm.addChild(shape(SKShapeNode(rectOf: CGSize(width: 15, height: 6), cornerRadius: 3), red, CGPoint(x: -6, y: 6)))
            waveArm.addChild(shape(SKShapeNode(circleOfRadius: 3.5), .white, CGPoint(x: -13, y: 11), z: 1))
            waveArm.run(.repeatForever(.sequence([.rotate(toAngle: 0.25, duration: 0.42),
                                                  .rotate(toAngle: -0.18, duration: 0.42)])))
            santa.addChild(waveArm)
            rig.addChild(santa)
        } else {
            addGift(at: CGPoint(x: -94, y: 18), size: CGSize(width: 24, height: 25), color: green, ribbon: cream)
            addGift(at: CGPoint(x: -68, y: 16), size: CGSize(width: 27, height: 21), color: cream, ribbon: red)
        }

        // 3D 立体层次与柔光光晕（让雪橇、圣诞老人与四匹驯鹿呈现体积光影而非扁平贴图）
        if withSanta {
            // 椭圆柔光：复用径向纹理精灵拉伸成椭圆（原 240×92 椭圆 + glowWidth 18 → 外沿约 276×128）
            let aura = makeGlowSprite(texture: glowTex,
                                      color: NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.38, alpha: 1),
                                      size: CGSize(width: 284, height: 128), alpha: 0.24)
            aura.position = CGPoint(x: -10, y: 8)
            aura.zPosition = -2
            rig.addChild(aura)

            // 雪橇内侧阴影 + 顶部高光金属光泽
            let innerShadow = SKShapeNode(ellipseOf: CGSize(width: 78, height: 18))
            innerShadow.fillColor = NSColor(calibratedWhite: 0, alpha: 0.28)
            innerShadow.strokeColor = .clear
            innerShadow.position = CGPoint(x: -86, y: -12)
            innerShadow.zPosition = 3.1
            rig.addChild(innerShadow)

            let highlight = SKShapeNode(rectOf: CGSize(width: 68, height: 2.5), cornerRadius: 1.2)
            highlight.fillColor = NSColor(calibratedRed: 1.0, green: 0.94, blue: 0.72, alpha: 0.85)
            highlight.strokeColor = .clear
            highlight.position = CGPoint(x: -84, y: 10.5)
            highlight.zPosition = 4.2
            rig.addChild(highlight)

            // 持续尾随雪橇滑板的璀璨金色星尘粒子
            let sparkleTrail = SKAction.repeatForever(.sequence([
                .wait(forDuration: 0.09),
                .run { [weak self, weak n] in
                    guard let self = self, let n = n else { return }
                    let r = rnd(1.4, 3.0)
                    let dot = makeGlowSprite(texture: self.glowTex,
                                             color: Bool.random()
                                                ? NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.34, alpha: 0.92)
                                                : NSColor(calibratedRed: 0.82, green: 0.94, blue: 1.0, alpha: 0.88),
                                             size: CGSize(width: (r + 2.5) * 2, height: (r + 2.5) * 2))
                    dot.position = CGPoint(x: n.position.x - n.xScale * rnd(68, 92),
                                           y: n.position.y + rnd(-22, 16))
                    dot.zPosition = 595
                    self.world.addChild(dot)
                    dot.run(.sequence([
                        .group([.moveBy(x: -n.xScale * rnd(24, 52), y: rnd(-20, 12), duration: 0.55),
                                .fadeOut(withDuration: 0.55),
                                .scale(to: 0.2, duration: 0.55)]),
                        .removeFromParent()
                    ]))
                }
            ]))
            n.run(sparkleTrail)
        }

        rig.setScale(withSanta ? 0.76 : 0.62)
        rig.run(.repeatForever(.sequence([.group([.moveBy(x: 0, y: 5, duration: 0.45),
                                                  .rotate(toAngle: 0.04, duration: 0.45)]),
                                         .group([.moveBy(x: 0, y: -5, duration: 0.45),
                                                  .rotate(toAngle: -0.04, duration: 0.45)])])))
        return n
    }

    // MARK: 圣诞老人抛洒圣诞礼盒

    func makeChristmasGiftBox(style: Int) -> (SKNode, CGFloat) {
        let g = SKNode()
        let sizes: [CGSize] = [
            CGSize(width: 18, height: 16),
            CGSize(width: 21, height: 15),
            CGSize(width: 16, height: 19),
            CGSize(width: 20, height: 18),
        ]
        let sz = sizes[style % sizes.count]

        // 4 种经典圣诞礼物盒配色
        let themes: [(box: NSColor, lid: NSColor, ribbon: NSColor, dot: NSColor)] = [
            // 圣诞红金盒
            (NSColor(red: 0.86, green: 0.14, blue: 0.18, alpha: 1),
             NSColor(red: 0.94, green: 0.22, blue: 0.24, alpha: 1),
             NSColor(red: 0.98, green: 0.80, blue: 0.24, alpha: 1),
             .white),
            // 冬青绿红盒
            (NSColor(red: 0.11, green: 0.50, blue: 0.28, alpha: 1),
             NSColor(red: 0.16, green: 0.58, blue: 0.34, alpha: 1),
             NSColor(red: 0.90, green: 0.18, blue: 0.22, alpha: 1),
             NSColor(red: 0.98, green: 0.86, blue: 0.40, alpha: 1)),
            // 暖星金红盒
            (NSColor(red: 0.96, green: 0.76, blue: 0.28, alpha: 1),
             NSColor(red: 1.00, green: 0.84, blue: 0.38, alpha: 1),
             NSColor(red: 0.84, green: 0.12, blue: 0.18, alpha: 1),
             .white),
            // 冰雪奶油糖果盒
            (NSColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1),
             NSColor(red: 0.90, green: 0.16, blue: 0.22, alpha: 1),
             NSColor(red: 0.14, green: 0.56, blue: 0.32, alpha: 1),
             NSColor(red: 0.90, green: 0.16, blue: 0.22, alpha: 1)),
        ]
        let th = themes[style % themes.count]

        func add(_ s: SKShapeNode, _ fill: NSColor, _ pos: CGPoint, z: CGFloat = 0) {
            s.fillColor = fill
            s.strokeColor = NSColor(white: 0, alpha: 0.16)
            s.lineWidth = 0.6
            s.position = pos
            s.zPosition = z
            g.addChild(s)
        }

        // 盒身 + 微突出的礼盒盖 + 波点装饰
        add(SKShapeNode(rectOf: sz, cornerRadius: 2.5), th.box, .zero, z: 0)
        let lid = SKShapeNode(rectOf: CGSize(width: sz.width + 2.4, height: 4.5), cornerRadius: 1.5)
        add(lid, th.lid, CGPoint(x: 0, y: sz.height * 0.5 - 1.8), z: 0.5)

        for dx in [-sz.width * 0.26, sz.width * 0.26] {
            let dot = SKShapeNode(circleOfRadius: 1.4)
            dot.fillColor = th.dot.withAlphaComponent(0.75)
            dot.strokeColor = .clear
            dot.position = CGPoint(x: dx, y: -sz.height * 0.14)
            dot.zPosition = 0.6
            g.addChild(dot)
        }

        // 十字丝带 + 立体蝴蝶结
        let vRib = SKShapeNode(rectOf: CGSize(width: 3.6, height: sz.height + 2.4))
        vRib.fillColor = th.ribbon; vRib.strokeColor = .clear; vRib.zPosition = 1
        g.addChild(vRib)
        let hRib = SKShapeNode(rectOf: CGSize(width: sz.width + 1.8, height: 3.2))
        hRib.fillColor = th.ribbon; hRib.strokeColor = .clear; hRib.position = CGPoint(x: 0, y: -1); hRib.zPosition = 1
        g.addChild(hRib)

        let topY = sz.height * 0.5 + 1.4
        for sx in [-1.0, 1.0] as [CGFloat] {
            let loop = SKShapeNode(ellipseOf: CGSize(width: 6.5, height: 4.2))
            loop.fillColor = th.ribbon
            loop.strokeColor = NSColor(white: 1, alpha: 0.35)
            loop.lineWidth = 0.5
            loop.position = CGPoint(x: sx * 3.5, y: topY + 1.2)
            loop.zRotation = sx * -0.35
            loop.zPosition = 1.4
            g.addChild(loop)
        }
        let knot = SKShapeNode(circleOfRadius: 2.0)
        knot.fillColor = th.ribbon; knot.strokeColor = .clear
        knot.position = CGPoint(x: 0, y: topY + 0.4); knot.zPosition = 1.6
        g.addChild(knot)

        return (g, sz.height * 0.5)
    }

    func stepSantaGifts(_ dt: CGFloat) {
        // 1) 当圣诞老人驾驯鹿经过屏幕时，按渐近概率撒下成批圣诞包装礼物
        if let r = reindeer, santaDropActiveThisFlight {
            let rx = r.position.x
            let ry = r.position.y
            if rx > 10 && rx < size.width - 10 {
                santaDropAcc += dt
                if santaDropAcc >= 0.28 {
                    santaDropAcc = 0
                    let batch = Int.random(in: 2...3)
                    for _ in 0..<batch {
                        guard droppedGifts.count < 72 else { break }
                        let style = Int.random(in: 0...3)
                        let (node, halfH) = makeChristmasGiftBox(style: style)
                        node.position = CGPoint(x: rx - reindeerDir * rnd(32, 58) + rnd(-12, 12),
                                                y: ry - rnd(4, 14))
                        node.zPosition = 7.2
                        world.addChild(node)
                        let gift = DroppedGift(
                            node: node,
                            vel: CGVector(dx: reindeerDir * rnd(-55, 75) + rnd(-45, 45),
                                          dy: rnd(20, 95)),
                            rotVel: rnd(-3.4, 3.4),
                            halfH: halfH,
                            waveID: santaFlightCount
                        )
                        droppedGifts.append(gift)
                    }
                    //  sleigh 金星抛洒小火花
                    spawnBurstParticles(at: CGPoint(x: rx - reindeerDir * 44, y: ry - 2), hearts: true)
                }
            }
        }

        // 2) 更新掉落/停放礼盒物理
        var i = droppedGifts.count - 1
        while i >= 0 {
            let g = droppedGifts[i]
            if !g.resting {
                let prevY = g.node.position.y
                g.vel.dy -= Cfg.gravity * 0.34 * dt
                g.vel.dx += Cfg.windBias * 28 * dt
                var np = CGPoint(x: g.node.position.x + g.vel.dx * dt,
                                 y: g.node.position.y + g.vel.dy * dt)
                g.node.zRotation += g.rotVel * dt

                if g.vel.dy < 0, let surf = landingSurface(x: np.x, from: prevY - g.halfH + 1, to: np.y - g.halfH) {
                    let sy = (surf.col(at: np.x).map { surf.surface($0) } ?? surf.topY) + g.halfH - 1
                    np.y = max(np.y, sy)
                    if !g.bounced && abs(g.vel.dy) > 95 {
                        g.bounced = true
                        g.vel.dy = abs(g.vel.dy) * 0.28
                        g.vel.dx *= 0.45
                        g.rotVel *= 0.25
                    } else {
                        g.resting = true
                        g.restingPile = surf
                        g.vel = .zero
                        g.rotVel = 0
                        g.node.run(.rotate(toAngle: 0, duration: 0.14))
                        for _ in 0..<4 {
                            spawnClump(at: CGPoint(x: np.x + rnd(-6, 6), y: sy),
                                       vel: CGVector(dx: rnd(-50, 50), dy: rnd(30, 80)),
                                       sourceID: -3, discardOnLanding: true)
                        }
                    }
                }
                g.node.position = np
                if np.y < -45 || np.x < -60 || np.x > size.width + 60 {
                    g.node.removeFromParent()
                    droppedGifts.remove(at: i)
                }
            } else {
                if let rp = g.restingPile {
                    let valid = (rp === ground) || (rp === dockPile) || piles.values.contains(where: { $0 === rp })
                    if valid, let c = rp.col(at: g.node.position.x) {
                        g.node.isHidden = rp.occ[c]
                    } else {
                        g.resting = false
                        g.bounced = false
                        g.restingPile = nil
                        g.node.isHidden = false
                        g.vel = CGVector(dx: rnd(-25, 25), dy: 10)
                    }
                }
                g.restAge += dt
                if g.restAge > 36.0 && !g.fadeStarted {
                    g.fadeStarted = true
                    g.node.run(.sequence([.fadeOut(withDuration: 0.8), .removeFromParent()]))
                    droppedGifts.remove(at: i)
                }
            }
            i -= 1
        }
    }
}
