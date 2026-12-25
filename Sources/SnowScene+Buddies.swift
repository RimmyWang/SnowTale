import Cocoa
import SpriteKit

extension SnowScene {
    // MARK: - 圣诞桌面卡通伙伴群（6 位原创角色：小萌狗 / 小企鹅 / 小麋鹿 / 姜饼人 / 北极熊 / 小精灵）

    /// 彻底清掉本屏所有伙伴（含从隔壁屏走过来的访客），关掉宠物后不留"站桩"残留
    func removeAllBuddies() {
        for b in buddies {
            b.ladderNode?.removeFromParent()
            b.parachuteNode?.removeFromParent()
            b.root.removeAllActions()
            b.root.removeFromParent()
        }
        buddies.removeAll()
        draggedBuddy = nil
    }

    func setupBuddiesIfNeeded() {
        while Cfg.buddyCounts.count < BuddyKind.allCases.count { Cfg.buddyCounts.append(1) }
        if !Cfg.dockBuddyEnabled {
            if !buddies.isEmpty { removeAllBuddies() }
            return
        }
        guard buddies.isEmpty else { return }
        if Cfg.buddyCounts.reduce(0, +) == 0 {
            Cfg.buddyCounts = Array(repeating: 1, count: BuddyKind.allCases.count)
        }
        for (idx, kind) in BuddyKind.allCases.enumerated() {
            let cnt = max(0, min(3, Cfg.buddyCounts[idx]))
            for nth in 0..<cnt {
                spawnSingleBuddy(kind: kind, nth: nth, animatePop: false)
            }
        }
    }

    @discardableResult
    func spawnSingleBuddy(kind: BuddyKind, nth: Int = 0, animatePop: Bool = true) -> SnowBuddy {
        let dockTop = dockPile?.topY ?? 0
        let dockL = dockPile?.minX ?? size.width * 0.24
        let dockW = dockPile?.width ?? size.width * 0.52
        let prefersDock = (kind == .puppy || kind == .penguin || kind == .elf)
        let side: CGFloat = (kind == .puppy || kind == .reindeer || (kind == .polarBear && nth % 2 == 0)) ? -1 : 1
        let x: CGFloat
        let y: CGFloat
        if prefersDock {
            let baseFrac: CGFloat = (kind == .puppy ? 0.20 : (kind == .elf ? 0.50 : 0.80))
            let jitter = CGFloat(nth) * (kind == .penguin ? -0.10 : 0.10) + (animatePop ? rnd(-0.06, 0.06) : 0)
            let frac = max(0.08, min(0.92, baseFrac + jitter))
            x = dockL + dockW * frac
            y = dockTop
        } else {
            let offset = CGFloat(nth) * 34 + (animatePop ? rnd(0, 22) : 0)
            x = side < 0 ? min(size.width * 0.42, 68 + offset) : max(size.width * 0.58, size.width - 68 - offset)
            y = 0
        }
        let speedMap: [BuddyKind: CGFloat] = [
            .puppy: 46, .penguin: 38, .reindeer: 48, .gingerbread: 44, .polarBear: 40, .elf: 52
        ]
        let spd = (speedMap[kind] ?? 44) + rnd(-4, 5)
        let dir: CGFloat = (nth % 2 == 0) ? (side < 0 ? 1 : -1) : (side < 0 ? -1 : 1)
        let (root, body, pawF) = makeBuddyNode(kind: kind)
        root.position = CGPoint(x: x, y: y)
        root.zPosition = 9
        world.addChild(root)
        let buddy = SnowBuddy(kind: kind, root: root, body: body, pawF: pawF,
                              x: x, y: y, dir: dir, speed: spd,
                              prefersDock: prefersDock, groundSide: side, offset: rnd(0, 2.8))
        buddies.append(buddy)
        if animatePop {
            root.setScale(0.1)
            root.run(.sequence([.scale(to: 1.18, duration: 0.16), .scale(to: 1.0, duration: 0.12)]))
            spawnBurstParticles(at: CGPoint(x: x, y: y + 26), hearts: true)
        }
        return buddy
    }

    /// 自由选择保留/移除某位圣诞伙伴，或增加更多同款伙伴（每种 0...3 位，总计最多 14 位）
    func adjustBuddyCount(kind: BuddyKind, delta: Int) {
        let idx = kind.rawValue
        while Cfg.buddyCounts.count < BuddyKind.allCases.count { Cfg.buddyCounts.append(1) }
        guard Cfg.buddyCounts.indices.contains(idx) else { return }
        if delta > 0 {
            let total = Cfg.buddyCounts.reduce(0, +)
            guard Cfg.buddyCounts[idx] < 3, total < 14 else { return }
            if !Cfg.dockBuddyEnabled {
                Cfg.dockBuddyEnabled = true
                setupBuddiesIfNeeded()
            }
            let existing = buddies.filter { $0.kind == kind }.count
            Cfg.buddyCounts[idx] = min(3, existing + 1)
            spawnSingleBuddy(kind: kind, nth: existing, animatePop: true)
        } else if delta < 0 {
            guard Cfg.buddyCounts[idx] > 0 else { return }
            Cfg.buddyCounts[idx] -= 1
            if let rmIdx = buddies.lastIndex(where: { $0.kind == kind }) {
                let b = buddies.remove(at: rmIdx)
                if draggedBuddy === b { draggedBuddy = nil }
                b.ladderNode?.removeFromParent()
                b.parachuteNode?.removeFromParent()
                spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 22), hearts: false)
                b.root.removeAllActions()
                b.root.run(.sequence([
                    .group([.scale(to: 0.08, duration: 0.22), .fadeOut(withDuration: 0.22)]),
                    .removeFromParent()
                ]))
            }
            if Cfg.buddyCounts.reduce(0, +) == 0 {
                Cfg.dockBuddyEnabled = false
                // 数量清零自动关闭时，本屏可能还留着跨屏访客，一并清掉
                if !buddies.isEmpty { removeAllBuddies() }
            }
        }
    }

    /// Reconcile local nodes after the shared counts have been changed once.
    func syncBuddyCounts() {
        if !Cfg.dockBuddyEnabled { setupBuddiesIfNeeded(); return }
        for kind in BuddyKind.allCases {
            let desired = Cfg.buddyCounts[kind.rawValue]
            // 跨屏走过来的伙伴不参与这里的删除，否则会被当成"多余的"清掉
            while buddies.filter({ $0.kind == kind && !$0.isVisitor }).count > desired {
                guard let idx = buddies.lastIndex(where: { $0.kind == kind && !$0.isVisitor }) else { break }
                let buddy = buddies.remove(at: idx)
                if draggedBuddy === buddy { draggedBuddy = nil }
                buddy.ladderNode?.removeFromParent()
                buddy.parachuteNode?.removeFromParent()
                buddy.root.removeAllActions()
                buddy.root.removeFromParent()
            }
            var count = buddies.filter { $0.kind == kind }.count
            while count < desired {
                spawnSingleBuddy(kind: kind, nth: count)
                count += 1
            }
        }
    }

    func setDockBuddyEnabled(_ on: Bool) {
        Cfg.dockBuddyEnabled = on
        setupBuddiesIfNeeded()
    }

    /// 创建 4 位原创圣诞冬季卡通伙伴（完全原创矢量绘制，零版权侵权风险）
    func makeBuddyNode(kind: BuddyKind) -> (SKNode, SKNode, SKNode) {
        let root = SKNode()
        let scaler = SKNode()
        scaler.setScale(1.24)
        let body = SKNode()
        scaler.addChild(body)
        root.addChild(scaler)

        func shape(_ s: SKShapeNode, _ c: NSColor, _ p: CGPoint, z: CGFloat = 0) -> SKShapeNode {
            s.fillColor = c
            s.strokeColor = .clear
            s.position = p
            s.zPosition = z
            return s
        }

        let pawF = SKNode()
        let red = NSColor(calibratedRed: 0.88, green: 0.16, blue: 0.22, alpha: 1)
        let green = NSColor(calibratedRed: 0.16, green: 0.62, blue: 0.34, alpha: 1)
        let gold = NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.26, alpha: 1)
        let dark = NSColor(calibratedWhite: 0.12, alpha: 1)
        let cheek = NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.70, alpha: 0.74)

        switch kind {
        case .puppy:
            let fur = NSColor(calibratedWhite: 0.98, alpha: 1)
            let shade = NSColor(calibratedRed: 0.89, green: 0.92, blue: 0.97, alpha: 1)
            let earWarm = NSColor(calibratedRed: 0.93, green: 0.81, blue: 0.68, alpha: 1)

            let tail = SKNode()
            tail.position = CGPoint(x: -11, y: 12); tail.zPosition = -0.5
            let tailBall = shape(SKShapeNode(ellipseOf: CGSize(width: 9, height: 12)), shade, CGPoint(x: -2, y: 5))
            tailBall.zRotation = 0.45
            tail.addChild(tailBall); body.addChild(tail)
            tail.run(.repeatForever(.sequence([.rotate(toAngle: 0.28, duration: 0.18), .rotate(toAngle: -0.22, duration: 0.18)])))

            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 5)), shade, CGPoint(x: -6, y: 3), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 5)), fur, CGPoint(x: 6, y: 3), z: 2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 22, height: 17)), fur, CGPoint(x: -1, y: 10), z: 1))

            pawF.position = CGPoint(x: 7, y: 11); pawF.zPosition = 3
            pawF.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 5.5)), fur, CGPoint(x: 3, y: -2)))
            body.addChild(pawF)

            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 17, height: 5), cornerRadius: 2.5), red, CGPoint(x: 2, y: 17), z: 3.5))
            let scarfTail = shape(SKShapeNode(rectOf: CGSize(width: 4.5, height: 9), cornerRadius: 2), green, CGPoint(x: -4, y: 13), z: 3.6)
            scarfTail.zRotation = 0.22; body.addChild(scarfTail)

            let head = SKNode(); head.position = CGPoint(x: 3, y: 24); head.zPosition = 4; body.addChild(head)
            for sx in [-1.0, 1.0] as [CGFloat] {
                let ear = shape(SKShapeNode(ellipseOf: CGSize(width: 7.5, height: 11)), earWarm, CGPoint(x: sx * 10.5, y: 0), z: -0.2)
                ear.zRotation = sx * -0.24; head.addChild(ear)
            }
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 22, height: 19)), fur, .zero, z: 0))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.4), cheek, CGPoint(x: -3.5, y: -2.2), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.4), cheek, CGPoint(x: 8.5, y: -2.2), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 0.2, y: 1.5), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 6.8, y: 1.5), z: 1.5))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 3.4, height: 2.4)), dark, CGPoint(x: 4.0, y: -0.6), z: 1.5))

            let hatCone = CGMutablePath()
            hatCone.move(to: CGPoint(x: -7, y: 8))
            hatCone.addQuadCurve(to: CGPoint(x: -9, y: 20), control: CGPoint(x: -3, y: 19))
            hatCone.addQuadCurve(to: CGPoint(x: 7, y: 8), control: CGPoint(x: 3, y: 16))
            hatCone.closeSubpath()
            head.addChild(shape(SKShapeNode(path: hatCone), red, .zero, z: 2))
            head.addChild(shape(SKShapeNode(rectOf: CGSize(width: 17, height: 4.5), cornerRadius: 2.2), fur, CGPoint(x: 0, y: 8), z: 2.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 3.2), fur, CGPoint(x: -9.5, y: 20), z: 2.6))

        case .penguin:
            let navy = NSColor(calibratedRed: 0.14, green: 0.21, blue: 0.36, alpha: 1)
            let white = NSColor(calibratedWhite: 0.99, alpha: 1)
            let orange = NSColor(calibratedRed: 0.98, green: 0.58, blue: 0.14, alpha: 1)

            // 橘色小脚丫 + 胖墩藏青企鹅身 + 奶白肚皮
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 4)), orange, CGPoint(x: -4, y: 2), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 4)), orange, CGPoint(x: 6, y: 2), z: 2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 24, height: 26)), navy, CGPoint(x: 0, y: 15), z: 1))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 16, height: 18)), white, CGPoint(x: 2, y: 13), z: 1.5))

            // 扇动小翅膀
            pawF.position = CGPoint(x: 5, y: 15); pawF.zPosition = 3
            let wing = shape(SKShapeNode(ellipseOf: CGSize(width: 7, height: 13)), navy, CGPoint(x: 5, y: -2))
            wing.zRotation = -0.35
            pawF.addChild(wing)
            body.addChild(pawF)
            pawF.run(.repeatForever(.sequence([.rotate(toAngle: 0.22, duration: 0.28), .rotate(toAngle: -0.14, duration: 0.28)])))

            // 暖金红条纹围巾
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 19, height: 4.5), cornerRadius: 2.2), red, CGPoint(x: 1, y: 22), z: 3.4))
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 4.5, height: 8), cornerRadius: 1.8), gold, CGPoint(x: -4, y: 17), z: 3.5))

            // 头部 + 可爱尖嘴 + 圣诞红耳罩
            let head = SKNode(); head.position = CGPoint(x: 1, y: 29); head.zPosition = 4; body.addChild(head)
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 20, height: 18)), navy, .zero, z: 0))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 15, height: 12)), white, CGPoint(x: 2.5, y: -1.5), z: 0.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.1), cheek, CGPoint(x: -1.5, y: -2.5), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.1), cheek, CGPoint(x: 7.5, y: -2.5), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.4), dark, CGPoint(x: 0.5, y: 1.0), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.4), dark, CGPoint(x: 6.5, y: 1.0), z: 1.5))
            let beak = CGMutablePath()
            beak.move(to: CGPoint(x: 5, y: -0.8)); beak.addLine(to: CGPoint(x: 11.5, y: -2.2)); beak.addLine(to: CGPoint(x: 5, y: -3.8)); beak.closeSubpath()
            head.addChild(shape(SKShapeNode(path: beak), orange, .zero, z: 2))
            head.addChild(shape(SKShapeNode(circleOfRadius: 4.2), red, CGPoint(x: -9, y: 1), z: 2.2))

        case .reindeer:
            let caramel = NSColor(calibratedRed: 0.58, green: 0.34, blue: 0.18, alpha: 1)
            let cream = NSColor(calibratedRed: 0.93, green: 0.82, blue: 0.66, alpha: 1)
            let antler = NSColor(calibratedRed: 0.92, green: 0.78, blue: 0.42, alpha: 1)

            // 小圆尾巴 + 四只小蹄
            body.addChild(shape(SKShapeNode(circleOfRadius: 4.2), cream, CGPoint(x: -11, y: 13), z: -0.2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 6, height: 6.5)), dark, CGPoint(x: -6, y: 3), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 6, height: 6.5)), dark, CGPoint(x: 6, y: 3), z: 2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 23, height: 17)), caramel, CGPoint(x: -1, y: 11), z: 1))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 13, height: 9)), cream, CGPoint(x: 1, y: 9), z: 1.3))

            pawF.position = CGPoint(x: 7, y: 10); pawF.zPosition = 3
            pawF.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 6.5, height: 5.5)), caramel, CGPoint(x: 3, y: -2)))
            body.addChild(pawF)

            // 绿项圈 + 金铃铛
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 15, height: 4), cornerRadius: 2), green, CGPoint(x: 2, y: 18), z: 3.4))
            body.addChild(shape(SKShapeNode(circleOfRadius: 3.0), gold, CGPoint(x: 7, y: 15.5), z: 3.6))

            // 头部 + 小分叉金鹿角 + 发光红鼻子
            let head = SKNode(); head.position = CGPoint(x: 3, y: 25); head.zPosition = 4; body.addChild(head)
            for sx in [-1.0, 1.0] as [CGFloat] {
                let stem = shape(SKShapeNode(rectOf: CGSize(width: 2.8, height: 12), cornerRadius: 1.4), antler, CGPoint(x: sx * 5, y: 12), z: -0.2)
                stem.zRotation = sx * -0.25; head.addChild(stem)
                let br = shape(SKShapeNode(rectOf: CGSize(width: 2.2, height: 6), cornerRadius: 1.1), antler, CGPoint(x: sx * 7.5, y: 14), z: -0.2)
                br.zRotation = sx * -0.8; head.addChild(br)
            }
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 20, height: 18)), caramel, .zero, z: 0))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 12, height: 9)), cream, CGPoint(x: 5, y: -3), z: 0.8))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 0.5, y: 2.0), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 6.8, y: 2.0), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 3.0), red, CGPoint(x: 9.5, y: -1.2), z: 2.2))

        case .gingerbread:
            let cookie = NSColor(calibratedRed: 0.72, green: 0.43, blue: 0.21, alpha: 1)
            let icing = NSColor(calibratedWhite: 0.99, alpha: 1)

            // 胖嘟嘟姜饼四肢 + 身体
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 7)), cookie, CGPoint(x: -5, y: 4), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 7)), cookie, CGPoint(x: 5, y: 4), z: 2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 21, height: 19)), cookie, CGPoint(x: 0, y: 12), z: 1))

            // 糖果纽扣 + 绿色小领结
            body.addChild(shape(SKShapeNode(circleOfRadius: 2.2), red, CGPoint(x: 2, y: 14), z: 2.2))
            body.addChild(shape(SKShapeNode(circleOfRadius: 2.2), green, CGPoint(x: 2, y: 8.5), z: 2.2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 10, height: 5)), green, CGPoint(x: 2, y: 19), z: 3.3))
            body.addChild(shape(SKShapeNode(circleOfRadius: 2.0), red, CGPoint(x: 2, y: 19), z: 3.4))

            pawF.position = CGPoint(x: 8, y: 13); pawF.zPosition = 3
            pawF.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 5.5)), cookie, CGPoint(x: 3, y: 0)))
            pawF.addChild(shape(SKShapeNode(rectOf: CGSize(width: 2.2, height: 5), cornerRadius: 1), icing, CGPoint(x: 4.5, y: 0), z: 1))
            body.addChild(pawF)

            // 姜饼圆脑袋 + 白糖霜发顶
            let head = SKNode(); head.position = CGPoint(x: 1, y: 27); head.zPosition = 4; body.addChild(head)
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 20, height: 18)), cookie, .zero, z: 0))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 14, height: 5)), icing, CGPoint(x: 0, y: 7.5), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.1), cheek, CGPoint(x: -2.5, y: -2), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.1), cheek, CGPoint(x: 7.5, y: -2), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), icing, CGPoint(x: 0, y: 1.5), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), icing, CGPoint(x: 6, y: 1.5), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 0.8), dark, CGPoint(x: 0.4, y: 1.5), z: 1.8))
            head.addChild(shape(SKShapeNode(circleOfRadius: 0.8), dark, CGPoint(x: 6.4, y: 1.5), z: 1.8))
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: 0, y: -3.2))
            smile.addQuadCurve(to: CGPoint(x: 6.5, y: -3.2), control: CGPoint(x: 3.2, y: -6.2))
            let sm = SKShapeNode(path: smile)
            sm.strokeColor = icing; sm.lineWidth = 1.6; sm.lineCap = .round; sm.zPosition = 1.8
            head.addChild(sm)

        case .polarBear:
            let fur = NSColor(calibratedRed: 0.98, green: 0.99, blue: 1.0, alpha: 1)
            let shade = NSColor(calibratedRed: 0.85, green: 0.91, blue: 0.97, alpha: 1)

            // 圆滚小尾巴 + 胖爪子 + 北极熊圆滚身材
            body.addChild(shape(SKShapeNode(circleOfRadius: 4.5), shade, CGPoint(x: -11, y: 12), z: -0.4))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 9, height: 6.5)), shade, CGPoint(x: -6, y: 3.5), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 9, height: 6.5)), fur, CGPoint(x: 6, y: 3.5), z: 2))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 24, height: 19)), fur, CGPoint(x: 0, y: 11), z: 1))

            pawF.position = CGPoint(x: 8, y: 12); pawF.zPosition = 3
            pawF.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 6)), fur, CGPoint(x: 3, y: -1)))
            body.addChild(pawF)

            // 圣诞正红围巾 + 金色小挂饰
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 19, height: 5), cornerRadius: 2.5), red, CGPoint(x: 1, y: 19), z: 3.4))
            let bScarf = shape(SKShapeNode(rectOf: CGSize(width: 4.5, height: 9), cornerRadius: 2), red, CGPoint(x: -4, y: 14), z: 3.5)
            bScarf.zRotation = 0.18; body.addChild(bScarf)

            // 熊头 + 圆耳朵 + 粉腮 + 绿金条纹冬日针织帽
            let head = SKNode(); head.position = CGPoint(x: 2, y: 26); head.zPosition = 4; body.addChild(head)
            for sx in [-1.0, 1.0] as [CGFloat] {
                head.addChild(shape(SKShapeNode(circleOfRadius: 4.2), fur, CGPoint(x: sx * 8.5, y: 7.5), z: -0.2))
                head.addChild(shape(SKShapeNode(circleOfRadius: 2.2), shade, CGPoint(x: sx * 8.5, y: 7.5), z: -0.1))
            }
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 22, height: 19)), fur, .zero, z: 0))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 11, height: 8)), shade, CGPoint(x: 3.5, y: -2.2), z: 0.6))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.3), cheek, CGPoint(x: -3.2, y: -2.0), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.3), cheek, CGPoint(x: 8.5, y: -2.0), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 0.2, y: 1.6), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.5), dark, CGPoint(x: 6.8, y: 1.6), z: 1.5))
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 3.8, height: 2.8)), dark, CGPoint(x: 4.2, y: -0.8), z: 1.6))

            let beanie = CGMutablePath()
            beanie.move(to: CGPoint(x: -7, y: 7))
            beanie.addQuadCurve(to: CGPoint(x: 7, y: 7), control: CGPoint(x: 0, y: 19))
            beanie.closeSubpath()
            head.addChild(shape(SKShapeNode(path: beanie), green, .zero, z: 2))
            head.addChild(shape(SKShapeNode(rectOf: CGSize(width: 15, height: 3.8), cornerRadius: 1.8), gold, CGPoint(x: 0, y: 7.2), z: 2.2))
            head.addChild(shape(SKShapeNode(circleOfRadius: 3.2), fur, CGPoint(x: 0, y: 15.5), z: 2.4))

        case .elf:
            let skin = NSColor(calibratedRed: 0.99, green: 0.85, blue: 0.74, alpha: 1)
            let boots = NSColor(calibratedRed: 0.36, green: 0.20, blue: 0.12, alpha: 1)

            // 翘头圣诞鞋 + 森林绿斗篷衣 + 金扣黑腰带
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8, height: 4.5)), boots, CGPoint(x: -4.5, y: 2.5), z: 0))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 8.5, height: 4.5)), boots, CGPoint(x: 5.5, y: 2.5), z: 2))
            let coat = CGMutablePath()
            coat.move(to: CGPoint(x: -10, y: 5))
            coat.addLine(to: CGPoint(x: -7, y: 20))
            coat.addLine(to: CGPoint(x: 7, y: 20))
            coat.addLine(to: CGPoint(x: 10, y: 5))
            coat.closeSubpath()
            body.addChild(shape(SKShapeNode(path: coat), green, .zero, z: 1))
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 17, height: 3.2), cornerRadius: 1), dark, CGPoint(x: 0, y: 11), z: 1.5))
            body.addChild(shape(SKShapeNode(rectOf: CGSize(width: 4.5, height: 4.2), cornerRadius: 0.8), gold, CGPoint(x: 1.5, y: 11), z: 1.8))
            body.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 18, height: 6)), red, CGPoint(x: 0, y: 19), z: 2.2))

            // 戴红手套挥动的小手
            pawF.position = CGPoint(x: 7, y: 15); pawF.zPosition = 3
            pawF.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 7.5, height: 4.5)), green, CGPoint(x: 2, y: -1)))
            pawF.addChild(shape(SKShapeNode(circleOfRadius: 2.6), red, CGPoint(x: 5.5, y: -1), z: 0.5))
            body.addChild(pawF)

            // 尖耳朵萌脸 + 弯曲小精灵圣诞帽 + 金铃铛
            let head = SKNode(); head.position = CGPoint(x: 0.5, y: 27); head.zPosition = 4; body.addChild(head)
            for sx in [-1.0, 1.0] as [CGFloat] {
                let ear = CGMutablePath()
                ear.move(to: CGPoint(x: sx * 7, y: -1)); ear.addLine(to: CGPoint(x: sx * 13.5, y: 3)); ear.addLine(to: CGPoint(x: sx * 7, y: 3.5)); ear.closeSubpath()
                head.addChild(shape(SKShapeNode(path: ear), skin, .zero, z: -0.2))
            }
            head.addChild(shape(SKShapeNode(ellipseOf: CGSize(width: 18, height: 16.5)), skin, .zero, z: 0))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.0), cheek, CGPoint(x: -2.8, y: -2.0), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.0), cheek, CGPoint(x: 6.6, y: -2.0), z: 1))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.4), dark, CGPoint(x: -0.6, y: 1.2), z: 1.5))
            head.addChild(shape(SKShapeNode(circleOfRadius: 1.4), dark, CGPoint(x: 5.0, y: 1.2), z: 1.5))
            let elfSmile = CGMutablePath()
            elfSmile.move(to: CGPoint(x: 0, y: -2.8))
            elfSmile.addQuadCurve(to: CGPoint(x: 5.0, y: -2.8), control: CGPoint(x: 2.5, y: -5.2))
            let esm = SKShapeNode(path: elfSmile)
            esm.strokeColor = dark; esm.lineWidth = 1.3; esm.lineCap = .round; esm.zPosition = 1.6
            head.addChild(esm)

            let eHat = CGMutablePath()
            eHat.move(to: CGPoint(x: -8, y: 6))
            eHat.addQuadCurve(to: CGPoint(x: -10, y: 19), control: CGPoint(x: -2, y: 18))
            eHat.addQuadCurve(to: CGPoint(x: 8, y: 6), control: CGPoint(x: 4, y: 15))
            eHat.closeSubpath()
            head.addChild(shape(SKShapeNode(path: eHat), green, .zero, z: 2))
            head.addChild(shape(SKShapeNode(rectOf: CGSize(width: 17, height: 4), cornerRadius: 2), red, CGPoint(x: 0, y: 6.5), z: 2.4))
            head.addChild(shape(SKShapeNode(circleOfRadius: 2.7), gold, CGPoint(x: -10.5, y: 19), z: 2.6))
        }

        return (root, body, pawF)
    }

    func buddySurfaceBounds(for b: SnowBuddy) -> (pile: Pile?, minX: CGFloat, maxX: CGFloat, topY: CGFloat) {
        if let wp = b.windowPile {
            if piles.values.contains(where: { $0 === wp }) && wp.width > 60 {
                return (wp, wp.minX + 16, wp.minX + wp.width - 16, wp.topY)
            }
            b.windowPile = nil
            b.falling = true
        }
        if b.prefersDock, let d = dockPile, d.width > 60 {
            return (d, d.minX + 18, d.minX + d.width - 18, d.topY)
        }
        if let dr = dockRect {
            let safeSpan = min(148, size.width * 0.14)
            if b.groundSide < 0 {
                let hi = max(62, min(safeSpan, dr.minX - 24))
                return (ground, 28, hi, ground?.topY ?? 0)
            } else {
                let lo = min(size.width - 62, max(size.width - safeSpan, dr.maxX + 24))
                return (ground, lo, max(lo + 20, size.width - 28), ground?.topY ?? 0)
            }
        }
        return (ground, 40, max(60, size.width - 40), ground?.topY ?? 0)
    }

    func buddyAt(_ m: CGPoint) -> SnowBuddy? {
        guard Cfg.dockBuddyEnabled else { return nil }
        for b in buddies.reversed() where !b.root.isHidden {
            let cx = b.wallSide != 0 ? (b.wallSide < 0 ? b.x + 22 : b.x - 22) : b.x
            let cy = b.wallSide != 0 ? b.y : (b.y + 22)
            let dx = m.x - cx
            let dy = m.y - cy
            if dx * dx + dy * dy <= 34 * 34 { return b }
        }
        return nil
    }

    func spawnBurstParticles(at center: CGPoint, hearts: Bool) {
        let count = hearts ? 8 : 10
        for i in 0..<count {
            let angle = (CGFloat(i) / CGFloat(count)) * .pi * 2 + rnd(-0.2, 0.2)
            let dist = rnd(24, 46)
            let node: SKNode
            if hearts && i.isMultiple(of: 2) {
                let lbl = SKLabelNode(text: i % 4 == 0 ? "★" : "♥")
                lbl.fontSize = rnd(11, 15)
                lbl.fontColor = i % 4 == 0
                    ? NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.26, alpha: 1)
                    : NSColor(calibratedRed: 1.0, green: 0.44, blue: 0.62, alpha: 1)
                node = lbl
            } else {
                let dot = SKShapeNode(circleOfRadius: rnd(2.2, 4.0))
                dot.fillColor = NSColor(calibratedWhite: 0.99, alpha: 0.95)
                dot.strokeColor = .clear
                node = dot
            }
            node.position = center
            node.zPosition = 12
            world.addChild(node)
            let move = SKAction.moveBy(x: cos(angle) * dist, y: abs(sin(angle)) * dist + 14, duration: 0.48)
            move.timingMode = .easeOut
            node.run(.sequence([.group([move, .fadeOut(withDuration: 0.48)]), .removeFromParent()]))
        }
    }

    func spawnFireworkBurst(at center: CGPoint) {
        let palette: [NSColor] = [
            .systemRed,
            NSColor(calibratedRed: 1.0, green: 0.84, blue: 0.26, alpha: 1),
            NSColor(calibratedRed: 0.26, green: 0.88, blue: 0.54, alpha: 1),
            NSColor(calibratedRed: 0.45, green: 0.84, blue: 1.0, alpha: 1),
        ]
        for i in 0..<18 {
            let angle = (CGFloat(i) / 18.0) * .pi * 2 + rnd(-0.1, 0.1)
            let dist = rnd(42, 76)
            let col = palette[i % palette.count]
            let r = rnd(2.2, 3.8)
            let spark = makeGlowSprite(texture: glowTex, color: col,
                                       size: CGSize(width: (r + 2.0) * 2, height: (r + 2.0) * 2))
            spark.position = center; spark.zPosition = 14
            world.addChild(spark)
            let move = SKAction.moveBy(x: cos(angle) * dist, y: sin(angle) * dist + 10, duration: 0.65)
            move.timingMode = .easeOut
            spark.run(.sequence([.group([move, .fadeOut(withDuration: 0.65)]), .removeFromParent()]))
        }
    }

    func triggerBuddyReaction(_ b: SnowBuddy) {
        // 彩蛋：2 秒内连击 3 次触发「圣诞狂欢礼花 + 全员一起跳跃」
        if t - b.lastTapT < 2.0 { b.tapCount += 1 } else { b.tapCount = 1 }
        b.lastTapT = t
        if b.tapCount >= 3 {
            b.tapCount = 0
            spawnFireworkBurst(at: CGPoint(x: b.x, y: b.y + 52))
            for peer in buddies {
                if peer.vy <= 1 { peer.vy = 240; peer.falling = true }
                spawnBurstParticles(at: CGPoint(x: peer.x, y: peer.y + 26), hearts: true)
            }
            return
        }
        b.reactionIndex = (b.reactionIndex + 1) % 3
        switch b.reactionIndex {
        case 0:
            // 开心大跳 + 360° 旋转 + 红心金星特效
            if b.vy <= 1 { b.vy = 260; b.falling = true }
            b.body.run(.sequence([.rotate(byAngle: .pi * 2, duration: 0.46),
                                  .run { b.body.zRotation = 0 }]))
            spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 26), hearts: true)
        case 1:
            // 软萌弹跳 + 扬起雪花
            b.body.run(.sequence([.scaleY(to: 0.76, duration: 0.08),
                                  .scaleY(to: 1.12, duration: 0.12),
                                  .scaleY(to: 1.0, duration: 0.08)]))
            spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 14), hearts: false)
            for _ in 0..<8 {
                spawnClump(at: CGPoint(x: b.x + rnd(-10, 10), y: b.y + 10),
                           vel: CGVector(dx: rnd(-110, 110), dy: rnd(90, 190)),
                           sourceID: SnowScene.dockID, discardOnLanding: true)
            }
        default:
            // 蹦起顺手朝前方抛出一颗雪球
            if b.vy <= 1 { b.vy = 195; b.falling = true }
            buddyTossSnowball(b, towardX: b.x + b.dir * rnd(130, 240))
            spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 28), hearts: true)
        }
        b.root.xScale = b.dir
    }

    func makeMiniPrizeNode(kind: Int) -> SKNode {
        let node = SKNode()
        let glow = SKShapeNode(circleOfRadius: 12)
        glow.fillColor = NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.42, alpha: 0.34)
        glow.strokeColor = .clear
        glow.zPosition = -1
        node.addChild(glow)

        func addS(_ s: SKShapeNode, _ col: NSColor, _ pos: CGPoint, z: CGFloat = 0) {
            s.fillColor = col; s.strokeColor = .clear; s.position = pos; s.zPosition = z
            node.addChild(s)
        }
        let red = NSColor(calibratedRed: 0.90, green: 0.16, blue: 0.22, alpha: 1)
        let gold = NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.24, alpha: 1)
        let brown = NSColor(calibratedRed: 0.62, green: 0.38, blue: 0.20, alpha: 1)

        switch kind % 4 {
        case 0: // 迷你泰迪熊礼物
            addS(SKShapeNode(circleOfRadius: 5.8), brown, CGPoint(x: 0, y: 1))
            addS(SKShapeNode(circleOfRadius: 2.3), brown, CGPoint(x: -4.6, y: 6.2))
            addS(SKShapeNode(circleOfRadius: 2.3), brown, CGPoint(x: 4.6, y: 6.2))
            addS(SKShapeNode(ellipseOf: CGSize(width: 5.4, height: 4.2)), NSColor(calibratedRed: 0.94, green: 0.82, blue: 0.66, alpha: 1), CGPoint(x: 0, y: -0.4), z: 1)
            addS(SKShapeNode(circleOfRadius: 1.0), NSColor(white: 0.12, alpha: 1), CGPoint(x: -2.0, y: 2.4), z: 1.2)
            addS(SKShapeNode(circleOfRadius: 1.0), NSColor(white: 0.12, alpha: 1), CGPoint(x: 2.0, y: 2.4), z: 1.2)
            addS(SKShapeNode(ellipseOf: CGSize(width: 7, height: 3.2)), red, CGPoint(x: 0, y: -5.2), z: 1.4)
        case 1: // 圣诞红白拐杖糖
            let cane = CGMutablePath()
            cane.move(to: CGPoint(x: -1, y: -7))
            cane.addLine(to: CGPoint(x: -1, y: 4))
            cane.addArc(center: CGPoint(x: 2.2, y: 4), radius: 3.2, startAngle: .pi, endAngle: 0, clockwise: true)
            let caneNode = SKShapeNode(path: cane)
            caneNode.strokeColor = .white; caneNode.lineWidth = 3.4; caneNode.lineCap = .round; caneNode.zPosition = 0
            node.addChild(caneNode)
            for ry in [-4.0, 0.0, 4.0] as [CGFloat] {
                addS(SKShapeNode(rectOf: CGSize(width: 3.6, height: 1.8), cornerRadius: 0.6), red, CGPoint(x: -1, y: ry), z: 1)
            }
        case 2: // 圣诞许愿金色五角星
            let sp = CGMutablePath()
            for i in 0..<10 {
                let a = CGFloat(i) * .pi / 5.0 - .pi / 2.0
                let r: CGFloat = i.isMultiple(of: 2) ? 8.2 : 3.6
                let pt = CGPoint(x: cos(a) * r, y: -sin(a) * r)
                if i == 0 { sp.move(to: pt) } else { sp.addLine(to: pt) }
            }
            sp.closeSubpath()
            addS(SKShapeNode(path: sp), gold, .zero, z: 1)
        default: // 金色圣诞小铃铛
            let bell = CGMutablePath()
            bell.move(to: CGPoint(x: -6, y: -4)); bell.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: -5, y: 5))
            bell.addQuadCurve(to: CGPoint(x: 6, y: -4), control: CGPoint(x: 5, y: 5)); bell.closeSubpath()
            addS(SKShapeNode(path: bell), gold, .zero, z: 1)
            addS(SKShapeNode(circleOfRadius: 2.0), red, CGPoint(x: 0, y: -5.2), z: 0.8)
            addS(SKShapeNode(ellipseOf: CGSize(width: 7, height: 3)), red, CGPoint(x: 0, y: 6.2), z: 1.2)
        }
        return node
    }

    func unwrapGift(_ g: DroppedGift, at idx: Int, by b: SnowBuddy) {
        g.claimed = true
        let gx = g.node.position.x
        let gy = g.node.position.y
        if droppedGifts.indices.contains(idx) && droppedGifts[idx] === g {
            droppedGifts.remove(at: idx)
        }
        // 1) 礼盒原地砰然拆开弹出动画
        g.node.run(.sequence([
            .group([.scale(to: 1.45, duration: 0.14), .fadeOut(withDuration: 0.22)]),
            .removeFromParent()
        ]))
        spawnBurstParticles(at: CGPoint(x: gx, y: gy + 10), hearts: true)

        // 2) 拆出一份迷你圣诞小礼物向上欢快飘起展示
        let prize = makeMiniPrizeNode(kind: Int.random(in: 0...3))
        prize.position = CGPoint(x: gx, y: gy + 10)
        prize.zPosition = 13
        prize.setScale(0.2)
        world.addChild(prize)
        let rise = SKAction.moveBy(x: 0, y: 38, duration: 0.55)
        rise.timingMode = .easeOut
        let wiggle = SKAction.repeat(.sequence([
            .rotate(toAngle: 0.16, duration: 0.18),
            .rotate(toAngle: -0.16, duration: 0.18)
        ]), count: 4)
        prize.run(.sequence([
            .group([.scale(to: 1.15, duration: 0.25), rise]),
            wiggle,
            .fadeOut(withDuration: 0.35),
            .removeFromParent()
        ]))

        // 3) 卡通人物原地欢呼连跳两次、挥手冒爱心！
        b.dir = gx >= b.x ? 1 : -1
        b.root.xScale = b.dir
        b.action = .idle
        b.timer = 1.65
        b.pawF.run(.repeat(.sequence([
            .rotate(toAngle: 0.95, duration: 0.14),
            .rotate(toAngle: -0.25, duration: 0.14)
        ]), count: 4))
        b.body.run(.repeat(.sequence([
            .group([.moveBy(x: 0, y: 18, duration: 0.16), .scaleY(to: 1.12, duration: 0.16)]),
            .group([.moveBy(x: 0, y: -18, duration: 0.16), .scaleY(to: 0.90, duration: 0.16)]),
        ]), count: 3))
        b.body.run(.sequence([.scaleY(to: 1.0, duration: 1.0)]))
        spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 30), hearts: true)
    }

    /// 圣诞雪球大炮彩蛋：伙伴变出红金雪球大炮装填大雪球并轰向目标（圣诞树 / 雪人 / 其他伙伴），开炮后停留约 2 秒再消散
    /// 被隔壁屏飞来的雪球砸中后爬起来「隔空还击」：朝球的来向架炮打回去，形成两屏对射
    func counterFire(afterHit b: SnowBuddy, incomingDir: CGFloat) {
        guard Cfg.snowballsEnabled, Double.random(in: 0...1) < 0.55 else { return }
        // 球向右飞说明来自左邻屏，反击就该朝左打回去
        let backDir: CGFloat = incomingDir > 0 ? -1 : 1
        guard let nb: SnowScene = backDir > 0 ? neighborRight : neighborLeft else { return }
        // 对面挑一只靠交界处的伙伴当活靶子
        let cands = nb.buddies.filter { buddy in
            buddy.wallSide == 0 && !buddy.falling && buddy.enteringSide == 0
                && (backDir > 0 ? buddy.x < 460 : buddy.x > nb.size.width - 460)
        }
        guard let tgt = cands.randomElement() else { return }
        if CommandLine.arguments.contains("--diagnostics") {
            print("BALL_COUNTER display=\(display?.id ?? 0) dir=\(backDir) targetX=\(Int(tgt.x))")
        }
        // 换到本屏坐标系：两屏水平紧贴，横向直接相加；纵向按屏高比例换算
        let tx = backDir > 0 ? size.width + tgt.x : tgt.x - nb.size.width
        let ty = tgt.y * (size.height / max(1, nb.size.height))
        b.dir = backDir
        b.root.xScale = backDir
        b.cannonCooldown = rnd(14, 22)
        run(.sequence([.wait(forDuration: 1.0), .run { [weak self, weak b] in
            guard let self = self, let b = b, self.buddies.contains(where: { $0 === b }) else { return }
            self.fireSnowballCannon(by: b, toward: CGPoint(x: tx, y: ty))
        }]))
    }

    func fireSnowballCannon(by b: SnowBuddy, toward target: CGPoint) {
        guard Cfg.snowballsEnabled, let bt = ballTex, let st = speckTex else { return }
        if CommandLine.arguments.contains("--diagnostics"), target.x > size.width || target.x < 0 {
            print("BALL_AIM_CROSS display=\(display?.id ?? 0) targetX=\(Int(target.x)) fromX=\(Int(b.x))")
        }
        let dir: CGFloat = target.x >= b.x ? 1 : -1
        b.dir = dir
        b.root.xScale = dir
        b.lastShotT = t
        b.cannonActiveUntil = t + 2.8

        let cannonPos = CGPoint(x: b.x + dir * 26, y: b.y)
        let cannon = SKNode()
        cannon.position = cannonPos
        cannon.xScale = dir
        cannon.zPosition = 8.6

        let red = NSColor(calibratedRed: 0.84, green: 0.14, blue: 0.18, alpha: 1)
        let gold = NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.28, alpha: 1)
        let wood = NSColor(calibratedRed: 0.44, green: 0.25, blue: 0.12, alpha: 1)

        // 根据目标距离动态计算仰角 (0.34...0.70 rad)，确保炮口严格指向目标方向
        let rawDx = max(60, abs(target.x - cannonPos.x))
        let rawDy = target.y - (cannonPos.y + 16)
        let aimAngle = max(0.34, min(0.70, atan2(rawDy + rawDx * 0.42, rawDx)))

        let barrel = SKNode()
        barrel.position = CGPoint(x: 0, y: 11)
        barrel.zRotation = aimAngle
        // 尾部金球炮尾钮（区分炮尾与炮口）
        let cascabel = SKShapeNode(circleOfRadius: 3.4)
        cascabel.position = CGPoint(x: -6.5, y: 0)
        cascabel.fillColor = gold; cascabel.strokeColor = .clear
        barrel.addChild(cascabel)
        let tube = SKShapeNode(rectOf: CGSize(width: 24, height: 11), cornerRadius: 3.2)
        tube.position = CGPoint(x: 7, y: 0)
        tube.fillColor = red; tube.strokeColor = gold; tube.lineWidth = 1.4
        barrel.addChild(tube)
        let muzzle = SKShapeNode(rectOf: CGSize(width: 5, height: 14), cornerRadius: 2)
        muzzle.position = CGPoint(x: 19.5, y: 0)
        muzzle.fillColor = gold; muzzle.strokeColor = .clear
        barrel.addChild(muzzle)
        // 炮尾小引信火花：实心核 + 复用径向纹理的柔光晕（原 半径2.2 + glowWidth 4 = 总半径约 6.2）
        let fuseCol = NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.42, alpha: 1)
        let fuse = SKNode()
        fuse.position = CGPoint(x: -3, y: 7)
        let fuseCore = SKShapeNode(circleOfRadius: 2.2)
        fuseCore.fillColor = fuseCol; fuseCore.strokeColor = .clear
        fuse.addChild(fuseCore)
        let fuseHalo = makeGlowSprite(texture: glowTex, color: fuseCol,
                                      size: CGSize(width: 13, height: 13), alpha: 0.9)
        fuseHalo.zPosition = -0.1
        fuse.addChild(fuseHalo)
        barrel.addChild(fuse)
        cannon.addChild(barrel)

        // 木轮车架 + 金色轮毂
        let wheel = SKShapeNode(circleOfRadius: 7.5)
        wheel.position = CGPoint(x: -1, y: 7.5)
        wheel.fillColor = wood; wheel.strokeColor = gold; wheel.lineWidth = 1.8; wheel.zPosition = 2
        cannon.addChild(wheel)
        let hub = SKShapeNode(circleOfRadius: 2.5)
        hub.position = wheel.position
        hub.fillColor = gold; hub.strokeColor = .clear; hub.zPosition = 2.2
        cannon.addChild(hub)

        cannon.setScale(0.1)
        world.addChild(cannon)
        cannon.run(.sequence([.scale(to: 1.12, duration: 0.14), .scale(to: 1.0, duration: 0.10)]))
        spawnBurstParticles(at: CGPoint(x: cannonPos.x, y: cannonPos.y + 16), hearts: false)

        // 伙伴保持面向目标装填并后退看炮
        b.pawF.run(.sequence([.rotate(toAngle: 0.85, duration: 0.16), .rotate(toAngle: -0.25, duration: 0.16), .rotate(toAngle: 0, duration: 0.14)]))

        let muzzlePt = CGPoint(x: cannonPos.x + dir * cos(aimAngle) * 22,
                               y: cannonPos.y + 11 + sin(aimAngle) * 22)

        func emitSmokePuff() {
            let puff = SKShapeNode(circleOfRadius: rnd(3.2, 5.2))
            puff.fillColor = NSColor(calibratedWhite: 0.96, alpha: 0.55)
            puff.strokeColor = .clear
            puff.position = muzzlePt
            puff.zPosition = 8.9
            world.addChild(puff)
            puff.run(.sequence([
                .group([.moveBy(x: dir * rnd(8, 22), y: rnd(18, 36), duration: 0.75),
                        .scale(to: 2.0, duration: 0.75),
                        .fadeOut(withDuration: 0.75)]),
                .removeFromParent()
            ]))
        }

        cannon.run(.sequence([
            .wait(forDuration: 0.50),
            .run { [weak self] in
                guard let self = self else { return }
                fuse.removeFromParent()
                barrel.run(.sequence([.moveBy(x: -4.5, y: 0, duration: 0.06), .moveBy(x: 4.5, y: 0, duration: 0.16)]))
                cannon.run(.sequence([.moveBy(x: -dir * 4.5, y: 0, duration: 0.07), .moveBy(x: dir * 4.5, y: 0, duration: 0.18)]))
                self.spawnBurstParticles(at: muzzlePt, hearts: false)
                for _ in 0..<8 {
                    self.spawnClump(at: muzzlePt,
                                    vel: CGVector(dx: dir * rnd(70, 160), dy: rnd(40, 130)),
                                    sourceID: SnowScene.dockID, discardOnLanding: true)
                }

                // 按精准抛物线射向目标点（绝对从炮口前方发出，不再命中自身）
                let dx = target.x - muzzlePt.x
                let dy = target.y - muzzlePt.y
                let flightT = max(0.55, min(0.95, abs(dx) / 480.0 + 0.28))
                let vx = dx / flightT
                let vy = (dy + 0.5 * Cfg.gravity * flightT * flightT) / flightT

                let ball = Snowball(body: bt, specks: st)
                ball.shooter = b
                ball.isProjectile = true
                ball.r = 10.5
                ball.x = muzzlePt.x
                ball.y = muzzlePt.y
                ball.layout()
                ball.drop(vel: CGVector(dx: vx, dy: vy), keepStack: false, burst: true)
                self.world.addChild(ball.node)
                self.balls.append(ball)
                self.trimBalls()
            },
            // 开炮后原地停留约 1.85 秒并冒三缕余烟，然后再在星光中收回
            .run { emitSmokePuff() },
            .wait(forDuration: 0.55),
            .run { emitSmokePuff() },
            .wait(forDuration: 0.65),
            .run { emitSmokePuff() },
            .wait(forDuration: 0.65),
            .group([.scale(to: 0.1, duration: 0.24), .fadeOut(withDuration: 0.24)]),
            .removeFromParent()
        ]))
    }

    func buddyTossSnowball(_ b: SnowBuddy, towardX targetX: CGFloat) {
        guard Cfg.snowballsEnabled, let bt = ballTex, let st = speckTex else { return }
        let dir: CGFloat = targetX >= b.x ? 1 : -1
        b.dir = dir
        b.root.xScale = dir
        b.pawF.run(.sequence([.rotate(toAngle: 0.9, duration: 0.09),
                              .rotate(toAngle: -0.6, duration: 0.12),
                              .rotate(toAngle: 0, duration: 0.12)]))
        let ball = Snowball(body: bt, specks: st)
        ball.r = rnd(7, 10.5)
        ball.x = b.x + dir * 14
        ball.y = b.y + 18
        ball.layout()
        ball.shooter = b
        ball.drop(vel: CGVector(dx: dir * rnd(150, 240), dy: rnd(190, 270)), keepStack: false, burst: true)
        world.addChild(ball.node)
        balls.append(ball)
        trimBalls()
    }

    /// 魔法圣诞蝴蝶结小梯子：仅在卡通伙伴要从 Dock 下到地面或从地面爬上 Dock 时变出来斜搭在 Dock 边缘，用完即消散
    func makeChristmasLadder(from startPt: CGPoint, to endPt: CGPoint) -> SKNode {
        let root = SKNode()
        root.zPosition = 8.4
        let dx = endPt.x - startPt.x
        let dy = endPt.y - startPt.y
        let len = max(24, hypot(dx, dy))
        let nx = -dy / len
        let ny = dx / len
        let halfW: CGFloat = 7.2

        let p1L = CGPoint(x: startPt.x + nx * halfW, y: startPt.y + ny * halfW)
        let p2L = CGPoint(x: endPt.x + nx * halfW,   y: endPt.y + ny * halfW)
        let p1R = CGPoint(x: startPt.x - nx * halfW, y: startPt.y - ny * halfW)
        let p2R = CGPoint(x: endPt.x - nx * halfW,   y: endPt.y - ny * halfW)

        let woodCol = NSColor(calibratedRed: 0.62, green: 0.36, blue: 0.16, alpha: 0.96)
        let woodHi  = NSColor(calibratedRed: 0.86, green: 0.62, blue: 0.34, alpha: 0.92)
        let railP = CGMutablePath()
        railP.move(to: p1L); railP.addLine(to: p2L)
        railP.move(to: p1R); railP.addLine(to: p2R)
        let rails = SKShapeNode(path: railP)
        rails.strokeColor = woodCol
        rails.lineWidth = 2.8
        rails.lineCap = .round
        root.addChild(rails)

        // 梯阶横档
        let rungs = max(4, Int(len / 13.0))
        let rungP = CGMutablePath()
        for i in 1..<rungs {
            let f = CGFloat(i) / CGFloat(rungs)
            let cx = startPt.x + dx * f
            let cy = startPt.y + dy * f
            rungP.move(to: CGPoint(x: cx + nx * (halfW - 0.5), y: cy + ny * (halfW - 0.5)))
            rungP.addLine(to: CGPoint(x: cx - nx * (halfW - 0.5), y: cy - ny * (halfW - 0.5)))
        }
        let rungShape = SKShapeNode(path: rungP)
        rungShape.strokeColor = woodHi
        rungShape.lineWidth = 2.2
        rungShape.lineCap = .round
        root.addChild(rungShape)

        // 沿着整把梯子两侧扶手缠绕绿松枝与闪烁小彩灯，并在顶端两角与中段系上红金圣诞蝴蝶结
        let pineCol = NSColor(calibratedRed: 0.14, green: 0.48, blue: 0.24, alpha: 0.95)
        let red = NSColor(calibratedRed: 0.90, green: 0.16, blue: 0.22, alpha: 1)
        let gold = NSColor(calibratedRed: 0.98, green: 0.84, blue: 0.32, alpha: 1)

        // 两侧松枝藤蔓缠绕
        let vineP = CGMutablePath()
        for side in [-1.0, 1.0] as [CGFloat] {
            let sx = startPt.x + nx * (halfW + 0.6) * side
            let sy = startPt.y + ny * (halfW + 0.6) * side
            for step in 0...5 {
                let f = CGFloat(step) / 5.0
                let px = sx + dx * f + nx * (side * (step % 2 == 0 ? 2.2 : -1.2))
                let py = sy + dy * f + ny * (side * (step % 2 == 0 ? 2.2 : -1.2))
                if step == 0 { vineP.move(to: CGPoint(x: px, y: py)) } else { vineP.addLine(to: CGPoint(x: px, y: py)) }
            }
        }
        let vine = SKShapeNode(path: vineP)
        vine.strokeColor = pineCol; vine.lineWidth = 2.6; vine.lineCap = .round; vine.zPosition = 0.4
        root.addChild(vine)

        // 梯身点缀红/金迷你圣诞灯珠
        for k in 1...4 {
            let f = CGFloat(k) / 5.0
            let side: CGFloat = (k % 2 == 0) ? 1 : -1
            let lx = startPt.x + dx * f + nx * halfW * side
            let ly = startPt.y + dy * f + ny * halfW * side
            // 实心灯珠 + 复用径向纹理的柔光晕（原 半径1.9 + glowWidth 2.0 = 总半径约 3.9）
            let dotCol = (k % 2 == 0) ? gold : red
            let dot = SKShapeNode(circleOfRadius: 1.9)
            dot.position = CGPoint(x: lx, y: ly)
            dot.fillColor = dotCol
            dot.strokeColor = .clear; dot.zPosition = 0.8
            root.addChild(dot)
            let dotGlow = makeGlowSprite(texture: glowTex, color: dotCol,
                                         size: CGSize(width: 7.8, height: 7.8), alpha: 0.8)
            dotGlow.position = dot.position; dotGlow.zPosition = 0.7
            root.addChild(dotGlow)
        }

        func addBow(at pt: CGPoint, scale: CGFloat) {
            let pine = SKShapeNode(ellipseOf: CGSize(width: 12 * scale, height: 5.5 * scale))
            pine.position = pt; pine.fillColor = pineCol; pine.strokeColor = .clear; pine.zPosition = 0.6
            root.addChild(pine)
            let bowL = SKShapeNode(ellipseOf: CGSize(width: 6.4 * scale, height: 4.4 * scale))
            bowL.position = CGPoint(x: pt.x - 3.4 * scale, y: pt.y + 1.5 * scale); bowL.zRotation = 0.35
            bowL.fillColor = red; bowL.strokeColor = .clear; bowL.zPosition = 1.0
            let bowR = SKShapeNode(ellipseOf: CGSize(width: 6.4 * scale, height: 4.4 * scale))
            bowR.position = CGPoint(x: pt.x + 3.4 * scale, y: pt.y + 1.5 * scale); bowR.zRotation = -0.35
            bowR.fillColor = red; bowR.strokeColor = .clear; bowR.zPosition = 1.0
            let bowC = SKShapeNode(circleOfRadius: 2.0 * scale)
            bowC.position = CGPoint(x: pt.x, y: pt.y + 1.5 * scale)
            bowC.fillColor = gold; bowC.strokeColor = .clear; bowC.zPosition = 1.2
            root.addChild(bowL); root.addChild(bowR); root.addChild(bowC)
        }

        let topPt = startPt.y >= endPt.y ? startPt : endPt
        let botPt = startPt.y >= endPt.y ? endPt : startPt
        let midPt = CGPoint(x: (startPt.x + endPt.x) * 0.5, y: (startPt.y + endPt.y) * 0.5)
        // 梯顶左右两角 + 中段横档 + 梯底均装点红金圣诞蝴蝶结
        addBow(at: CGPoint(x: topPt.x + nx * halfW, y: topPt.y + ny * halfW), scale: 0.92)
        addBow(at: CGPoint(x: topPt.x - nx * halfW, y: topPt.y - ny * halfW), scale: 0.92)
        addBow(at: midPt, scale: 1.02)
        addBow(at: CGPoint(x: botPt.x + nx * halfW * 0.85, y: botPt.y + ny * halfW * 0.85), scale: 0.82)

        root.alpha = 0
        root.run(.fadeIn(withDuration: 0.18))
        return root
    }

    /// 红白相间圣诞降落伞（从高空缓缓飘落时自动展开，落地后轻轻飘散）
    func makeParachuteNode() -> SKNode {
        let root = SKNode()
        root.zPosition = -0.3

        let red = NSColor(calibratedRed: 0.88, green: 0.16, blue: 0.22, alpha: 0.96)
        let cream = NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.92, alpha: 0.96)
        let gold = NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.30, alpha: 1)

        // 四根伞绳连接到小人肩部
        let cordP = CGMutablePath()
        for cx in [-19.0, -7.5, 7.5, 19.0] as [CGFloat] {
            cordP.move(to: CGPoint(x: 0, y: 18))
            cordP.addLine(to: CGPoint(x: cx, y: 38))
        }
        let cords = SKShapeNode(path: cordP)
        cords.strokeColor = NSColor(calibratedWhite: 0.96, alpha: 0.72)
        cords.lineWidth = 1.0
        root.addChild(cords)

        // 伞盖弧面
        let dome = CGMutablePath()
        dome.move(to: CGPoint(x: -22, y: 38))
        dome.addQuadCurve(to: CGPoint(x: 22, y: 38), control: CGPoint(x: 0, y: 66))
        dome.addQuadCurve(to: CGPoint(x: 11, y: 38), control: CGPoint(x: 16.5, y: 41))
        dome.addQuadCurve(to: CGPoint(x: 0, y: 38), control: CGPoint(x: 5.5, y: 41))
        dome.addQuadCurve(to: CGPoint(x: -11, y: 38), control: CGPoint(x: -5.5, y: 41))
        dome.addQuadCurve(to: CGPoint(x: -22, y: 38), control: CGPoint(x: -16.5, y: 41))
        dome.closeSubpath()
        let canopy = SKShapeNode(path: dome)
        canopy.fillColor = red
        canopy.strokeColor = gold
        canopy.lineWidth = 1.2
        canopy.zPosition = 0.5
        root.addChild(canopy)

        // 中间奶油白条纹拼接面
        let stripeP = CGMutablePath()
        stripeP.move(to: CGPoint(x: -8.5, y: 38.5))
        stripeP.addQuadCurve(to: CGPoint(x: 8.5, y: 38.5), control: CGPoint(x: 0, y: 65))
        stripeP.closeSubpath()
        let stripe = SKShapeNode(path: stripeP)
        stripe.fillColor = cream
        stripe.strokeColor = .clear
        stripe.zPosition = 0.8
        root.addChild(stripe)

        // 伞顶小金星点缀
        let topGem = SKShapeNode(circleOfRadius: 2.6)
        topGem.position = CGPoint(x: 0, y: 53)
        topGem.fillColor = gold; topGem.strokeColor = .clear; topGem.zPosition = 1.0
        root.addChild(topGem)

        root.setScale(0.15)
        root.run(.sequence([.scale(to: 1.08, duration: 0.14), .scale(to: 1.0, duration: 0.10)]))
        return root
    }

    func removeParachute(_ b: SnowBuddy, floatAway: Bool) {
        guard let pn = b.parachuteNode else { b.hasParachute = false; return }
        b.parachuteNode = nil
        b.hasParachute = false
        if floatAway {
            let wp = b.root.convert(pn.position, to: world)
            pn.removeFromParent()
            pn.position = wp
            pn.zPosition = 11
            world.addChild(pn)
            pn.run(.sequence([
                .group([.moveBy(x: Cfg.windBias * 28 + rnd(-14, 14), y: 24, duration: 0.45),
                        .fadeOut(withDuration: 0.45), .scale(to: 0.65, duration: 0.45)]),
                .removeFromParent()
            ]))
        } else {
            pn.removeFromParent()
        }
    }

    func attachBuddyToWall(_ b: SnowBuddy, side: Int) {
        removeParachute(b, floatAway: false)
        if let ln = b.ladderNode { ln.removeFromParent(); b.ladderNode = nil }
        b.ladderProgress = -1
        b.windowPile = nil
        b.falling = false
        b.vx = 0; b.vy = 0
        b.wallSide = side
        b.x = side < 0 ? 2 : size.width - 2
        b.y = max(90, min(size.height - 95, b.y))
        b.dir = side < 0 ? 1 : -1
        b.root.xScale = b.dir
        b.body.zRotation = -.pi / 2
        b.wallTimer = rnd(5.5, 9.5)
        b.wallClimbDir = Bool.random() ? 1 : -1
        b.jellyWobbleT = 0.55
        spawnBurstParticles(at: CGPoint(x: side < 0 ? 16 : size.width - 16, y: b.y), hearts: true)
    }

    func stepBuddies(_ dt: CGFloat) {
        guard Cfg.dockBuddyEnabled else {
            if !buddies.isEmpty { removeAllBuddies() }
            return
        }
        setupBuddiesIfNeeded()
        let m = localMouse
        var crossOut: [(SnowBuddy, CGFloat)] = []

        for b in buddies {
            if b.jellyWobbleT > 0 { b.jellyWobbleT = max(0, b.jellyWobbleT - dt) }

            if b === draggedBuddy {
                if let ln = b.ladderNode { ln.removeFromParent(); b.ladderNode = nil }
                b.ladderProgress = -1
                let target = CGPoint(x: buddyDragTarget.x + buddyDragOffset.x, y: buddyDragTarget.y + buddyDragOffset.y)
                if dt > 0 {
                    let v = CGVector(dx: (target.x - b.x) / dt, dy: (target.y - b.y) / dt)
                    let blend = 1 - pow(0.72, dt * 60)
                    buddyDragVel = CGVector(dx: buddyDragVel.dx * (1 - blend) + v.dx * blend,
                                            dy: buddyDragVel.dy * (1 - blend) + v.dy * blend)
                }
                b.x = target.x
                b.y = target.y
                b.root.position = target
                // QQ 弹弹果冻物理形变（随拖拽速度拉伸并叠加阻尼回弹）
                let spd = hypot(buddyDragVel.dx, buddyDragVel.dy)
                let stretch = min(0.30, spd / 1500.0)
                let wob = sin(t * 26) * 0.11 * min(1, b.jellyWobbleT * 2.2 + stretch * 2.5)
                let sx: CGFloat = (abs(buddyDragVel.dx) > abs(buddyDragVel.dy) ? 1 + stretch : 1 - stretch * 0.6) + wob
                let sy: CGFloat = 1.0 / max(0.74, min(1.36, sx))
                b.body.xScale = sx
                b.body.yScale = sy
                b.body.zRotation = max(-0.40, min(0.40, -buddyDragVel.dx * 0.00055))
                b.pawF.zRotation = sin(t * 16) * 0.42
                continue
            }

            // 非拖拽时对 body 做阻尼果冻回弹
            if b.jellyWobbleT > 0 {
                let damp = b.jellyWobbleT / 0.60
                let wob = sin(t * 30) * 0.18 * damp
                b.body.xScale = 1.0 + wob
                b.body.yScale = 1.0 - wob * 0.85
            } else {
                b.body.xScale = 1.0
                b.body.yScale = 1.0
            }

            if b.ladderProgress >= 0 {
                b.ladderProgress += dt / 1.35
                let p = min(1.0, b.ladderProgress)
                b.x = b.ladderStart.x + (b.ladderEnd.x - b.ladderStart.x) * p
                b.y = b.ladderStart.y + (b.ladderEnd.y - b.ladderStart.y) * p
                b.dir = b.ladderEnd.x >= b.ladderStart.x ? 1 : -1
                b.root.xScale = b.dir
                b.body.position.y = abs(sin(p * .pi * 7)) * 3.5
                b.body.zRotation = sin(p * .pi * 7) * 0.08
                b.pawF.zRotation = sin(p * .pi * 10) * 0.35
                b.root.position = CGPoint(x: b.x, y: b.y)
                if p >= 1.0 {
                    b.ladderProgress = -1
                    b.prefersDock = b.ladderTargetPrefersDock
                    if !b.prefersDock {
                        b.groundSide = (b.x < size.width * 0.5) ? -1 : 1
                    }
                    b.ladderCooldown = rnd(6, 11)
                    b.body.position.y = 0
                    b.body.zRotation = 0
                    b.pawF.zRotation = 0
                    spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 22), hearts: false)
                    if let ln = b.ladderNode {
                        b.ladderNode = nil
                        ln.run(.sequence([.fadeOut(withDuration: 0.25), .removeFromParent()]))
                    }
                }
                continue
            }

            // 真正紧紧吸附在桌面左右垂直侧壁上攀爬卖萌，停留数秒后自己蹬壁跳下来！
            if b.wallSide != 0 {
                b.x = b.wallSide < 0 ? 2 : size.width - 2
                b.y += b.wallClimbDir * 20 * dt
                if b.y <= 90 { b.y = 90; b.wallClimbDir = 1 }
                else if b.y >= size.height - 95 { b.y = size.height - 95; b.wallClimbDir = -1 }
                b.dir = b.wallSide < 0 ? 1 : -1
                b.root.xScale = b.dir
                b.body.position.y = abs(sin(t * 7.5)) * 2.0
                // 脚底旋转 90° 紧紧踩/吸附在屏幕左右垂直边缘上
                b.body.zRotation = -.pi / 2
                b.pawF.zRotation = sin(t * 10.0) * 0.45
                b.root.position = CGPoint(x: b.x, y: b.y)
                b.wallTimer -= dt
                if b.wallTimer <= 0 {
                    let pushDir: CGFloat = b.wallSide < 0 ? 1 : -1
                    b.wallSide = 0
                    b.body.position.y = 0
                    b.body.zRotation = 0
                    b.x += pushDir * 14
                    b.vx = pushDir * rnd(105, 175)
                    b.vy = rnd(115, 190)
                    b.falling = true
                    b.wallCooldown = rnd(14, 24)
                    b.jellyWobbleT = 0.48
                }
                continue
            }

            let surf = buddySurfaceBounds(for: b)
            if b.falling {
                let prevY = b.y
                b.x += b.vx * dt
                b.vx *= pow(0.985, dt * 60)

                // 碰到屏幕顶部柔和反弹
                if b.y > size.height - 52 && b.vy > 0 {
                    b.y = size.height - 52
                    b.vy = -b.vy * 0.45
                    b.jellyWobbleT = 0.42
                }

                // 甩到桌面左右侧面自动吸住趴在侧壁！
                if b.y > 75 && ((b.x <= 18 && b.vx < -35) || (b.x >= size.width - 18 && b.vx > 35)) {
                    attachBuddyToWall(b, side: b.x < size.width * 0.5 ? -1 : 1)
                    b.root.position = CGPoint(x: b.x, y: b.y)
                    continue
                }
                if b.x < 16 { b.x = 16; b.vx = abs(b.vx) * 0.45 }
                else if b.x > size.width - 16 { b.x = size.width - 16; b.vx = -abs(b.vx) * 0.45 }

                // 从高处下落时展开圣诞降落伞缓缓飘落！
                if !b.hasParachute && b.vy < -75 && b.y > surf.topY + 150 {
                    b.hasParachute = true
                    let pn = makeParachuteNode()
                    b.root.addChild(pn)
                    b.parachuteNode = pn
                    spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 38), hearts: false)
                }

                if b.hasParachute {
                    let targetVy: CGFloat = -72
                    b.vy += (targetVy - b.vy) * min(1, dt * 6.5)
                    b.vx += (Cfg.windBias * 44 - b.vx * 0.85) * dt
                    let sway = sin(t * 3.1 + CGFloat(b.kind.rawValue)) * 0.14
                    b.body.zRotation = sway
                    b.parachuteNode?.zRotation = sway * 0.55
                } else {
                    b.vy -= Cfg.gravity * dt
                    b.body.zRotation = max(-0.36, min(0.36, -b.vx * 0.00085))
                }
                b.y += b.vy * dt

                // 降落检测：优先 Dock，其次任意桌面窗口顶部，最后屏幕底部
                var landedY: CGFloat? = nil
                if b.vy < 0 {
                    if let d = dockPile, b.x >= d.minX + 12 && b.x <= d.minX + d.width - 12 && prevY >= d.topY - 4 && b.y <= d.topY {
                        b.prefersDock = true
                        b.windowPile = nil
                        landedY = d.topY
                    } else {
                        for item in order {
                            if let wp = piles[item.id], wp.width > 60,
                               b.x >= wp.minX + 16 && b.x <= wp.minX + wp.width - 16,
                               let wc = wp.col(at: b.x), !wp.occ[wc],
                               prevY >= wp.topY - 4 && b.y <= wp.topY {
                                b.prefersDock = false
                                b.windowPile = wp
                                landedY = wp.topY
                                break
                            }
                        }
                        if landedY == nil {
                            let gTop = ground?.topY ?? 0
                            if b.y <= gTop {
                                b.prefersDock = false
                                b.windowPile = nil
                                b.groundSide = (b.x < size.width * 0.5) ? -1 : 1
                                landedY = gTop
                            }
                        }
                    }
                }
                if let ly = landedY {
                    b.y = ly
                    b.vx = 0; b.vy = 0
                    b.falling = false
                    b.body.zRotation = 0
                    b.jellyWobbleT = 0.55
                    removeParachute(b, floatAway: true)
                } else if b.y < -40 {
                    b.y = surf.topY
                    b.vx = 0; b.vy = 0
                    b.falling = false
                    b.body.zRotation = 0
                    removeParachute(b, floatAway: false)
                }
                if abs(b.vx) > 25 && !b.hasParachute {
                    b.dir = b.vx >= 0 ? 1 : -1
                    b.root.xScale = b.dir
                }
                b.root.position = CGPoint(x: b.x, y: b.y)
                continue
            }

            b.y = surf.topY
            // 刚从隔壁屏交接过来的伙伴：允许它从屏外自然走进画面，不要被台面边界一把拽回
            if b.enteringSide != 0 {
                let fullyInside = b.enteringSide < 0 ? b.x >= surf.minX : b.x <= surf.maxX
                if fullyInside { b.enteringSide = 0 }
            }
            // 正在跨屏走出去时不再钳制，否则永远到不了隔壁屏（会卡在边缘）
            if b.crossingOut == 0 && b.enteringSide == 0 {
                b.x = max(surf.minX, min(surf.maxX, b.x))
            }

            // 正在操控雪球大炮期间锁定姿态与朝向，防止反身对着自己
            if t < b.cannonActiveUntil {
                b.root.xScale = b.dir
                b.body.position.y = 0
                b.body.zRotation = 0
                b.root.position = CGPoint(x: b.x, y: b.y)
                continue
            }

            // 躲避迎面开来的铲雪车
            var dodged = false
            for sw in sweepers {
                if abs(sw.node.position.y - b.y) < 24 && abs(sw.node.position.x - b.x) < 62 {
                    b.vy = 280
                    b.falling = true
                    spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 18), hearts: false)
                    b.root.position = CGPoint(x: b.x, y: b.y)
                    dodged = true
                    break
                }
            }
            if dodged { continue }

            // 鼠标靠近时顽皮地抛雪球互动
            if Cfg.snowballsEnabled && t - b.lastThrowT > 4.5 && abs(m.x - b.x) < 135 && abs(m.y - b.y) < 85 && abs(m.x - b.x) > 28 {
                b.lastThrowT = t
                buddyTossSnowball(b, towardX: m.x)
            }

            b.timer -= dt
            b.snowmanCooldown -= dt
            b.treeCooldown -= dt
            b.snowmanInteractCooldown -= dt
            b.peerCooldown -= dt
            b.ladderCooldown -= dt
            b.cannonCooldown -= dt
            b.wallCooldown -= dt

            // 1) 与圣诞树联动：凑近摇晃小树掉下金星雪花，或调皮地把 Dock 上的圣诞树推下去
            if Cfg.christmasTreesEnabled && b.treeCooldown <= 0 {
                for tr in trees where !tr.falling && !tr.removing && abs(tr.node.position.x - b.x) < 30 && abs(tr.node.position.y - b.y) < 35 {
                    b.treeCooldown = rnd(9, 15)
                    b.dir = tr.node.position.x >= b.x ? 1 : -1
                    b.root.xScale = b.dir
                    if b.vy <= 1 { b.vy = 150; b.falling = true }
                    if tr.onDock && Double.random(in: 0...1) < 0.22 {
                        // 调皮地推倒 Dock 上的圣诞树滑落到桌面底部！
                        let pushDir: CGFloat = (tr.anchorFrac < 0.5) ? -1 : 1
                        pushTreeOffDock(tr, dir: pushDir)
                    } else {
                        triggerTreeTap(tr)
                    }
                    break
                }
            }

            // 2) 与雪人联动：欢呼跳跃、冒爱心，并逗得雪人晃动
            if Cfg.snowballsEnabled && b.snowmanInteractCooldown <= 0 {
                for ball in balls where ball.decor != nil && !ball.falling {
                    if abs(ball.x - b.x) < 34 && abs(ball.y - b.y) < 42 {
                        b.snowmanInteractCooldown = rnd(10, 16)
                        b.dir = ball.x >= b.x ? 1 : -1
                        b.root.xScale = b.dir
                        if b.vy <= 1 { b.vy = 170; b.falling = true }
                        spawnBurstParticles(at: CGPoint(x: (b.x + ball.x) * 0.5, y: b.y + 34), hearts: true)
                        for part in stack(from: base(of: ball)) {
                            part.node.run(.sequence([.moveBy(x: 0, y: 4, duration: 0.12), .moveBy(x: 0, y: -4, duration: 0.12)]))
                            part.decor?.run(.sequence([.rotate(toAngle: 0.10, duration: 0.10), .rotate(toAngle: -0.10, duration: 0.12), .rotate(toAngle: 0, duration: 0.10)]))
                        }
                        break
                    }
                }
            }

            // 3) 伙伴之间擦肩联动：打招呼冒爱心或互抛雪球
            if b.peerCooldown <= 0 {
                for other in buddies where other !== b && abs(other.y - b.y) < 25 && abs(other.x - b.x) < 32 {
                    b.peerCooldown = rnd(10, 16)
                    other.peerCooldown = rnd(10, 16)
                    b.dir = other.x >= b.x ? 1 : -1
                    other.dir = -b.dir
                    spawnBurstParticles(at: CGPoint(x: (b.x + other.x) * 0.5, y: b.y + 32), hearts: true)
                    if Cfg.snowballsEnabled && Bool.random() {
                        buddyTossSnowball(b, towardX: other.x + b.dir * 80)
                    } else {
                        if b.vy <= 1 { b.vy = 140; b.falling = true }
                        if other.vy <= 1 { other.vy = 140; other.falling = true }
                    }
                    break
                }
            }

            // 4) 与圣诞老人撒下的礼物互动：仅追逐当前所在台面可达的礼物（防边缘原地卡跑），可挂树或触发丰富互动动画！
            var foundGiftToOpen = false
            var rushingToGift = false
            for idx in droppedGifts.indices.reversed() {
                let g = droppedGifts[idx]
                guard g.resting, !g.claimed else { continue }
                let gx = g.node.position.x
                let dx = gx - b.x
                let dy = abs(g.node.position.y - b.y)
                guard dy < 44, abs(dx) < 360, gx >= surf.minX - 28, gx <= surf.maxX + 28 else { continue }
                let stuckAtEdge = (b.x <= surf.minX + 1.5 && dx < 0) || (b.x >= surf.maxX - 1.5 && dx > 0)
                if abs(dx) < 34 || (stuckAtEdge && abs(dx) < 75) {
                    let nearTree = Cfg.christmasTreesEnabled
                        ? trees.first(where: { canTreeAcceptGift($0, waveID: g.waveID) && abs($0.node.position.x - b.x) < 420 && abs($0.node.position.y - b.y) < 80 })
                        : nil
                    if let targetTree = nearTree, Double.random(in: 0...1) < 0.80 {
                        g.claimed = true
                        let startP = g.node.position
                        let wid = g.waveID
                        droppedGifts.remove(at: idx)
                        // 礼盒飞跃挂到圣诞树枝桠上，小树长大！
                        let arc = CGMutablePath()
                        let endP = CGPoint(x: targetTree.node.position.x, y: targetTree.node.position.y + 38 * targetTree.currentScale)
                        arc.move(to: startP)
                        arc.addQuadCurve(to: endP, control: CGPoint(x: (startP.x + endP.x) * 0.5, y: max(startP.y, endP.y) + 52))
                        let fly = SKAction.follow(arc, asOffset: false, orientToPath: false, duration: 0.38)
                        fly.timingMode = .easeInEaseOut
                        let styleIdx = Int.random(in: 0...3)
                        g.node.run(.sequence([
                            .group([fly, .scale(to: 0.5, duration: 0.38)]),
                            .removeFromParent(),
                            .run { [weak self] in self?.hangGiftOnTree(targetTree, style: styleIdx, waveID: wid) }
                        ]))
                        b.action = .stroll; b.timer = 0.6
                        if b.vy <= 1 { b.vy = 165; b.falling = true }
                        spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 28), hearts: true)
                    } else {
                        // 第一波树已挂满（或无树可挂）：与礼物触发丰富交互动画（顶礼盒转圈炫耀 / 送给附近雪人 / 拆开惊喜盲盒）
                        let nearSnowman = Cfg.snowballsEnabled
                            ? balls.first(where: { $0.decor != nil && !$0.falling && abs($0.x - b.x) < 280 && abs($0.y - b.y) < 70 })
                            : nil
                        let roll = Double.random(in: 0...1)
                        if let sm = nearSnowman, roll < 0.38 {
                            // 交互动画 A：将礼物欢快抛送给旁边的雪人，雪人开心摇晃冒爱心！
                            g.claimed = true
                            droppedGifts.remove(at: idx)
                            let startP = g.node.position
                            let endP = CGPoint(x: sm.x, y: sm.y + 18)
                            let arc = CGMutablePath()
                            arc.move(to: startP)
                            arc.addQuadCurve(to: endP, control: CGPoint(x: (startP.x + endP.x) * 0.5, y: max(startP.y, endP.y) + 46))
                            g.node.run(.sequence([
                                .group([.follow(arc, asOffset: false, orientToPath: false, duration: 0.42), .scale(to: 0.6, duration: 0.42)]),
                                .run { [weak self] in
                                    self?.spawnBurstParticles(at: endP, hearts: true)
                                    for part in (self?.stack(from: self?.base(of: sm) ?? sm) ?? []) {
                                        part.node.run(.sequence([.moveBy(x: 0, y: 5, duration: 0.12), .moveBy(x: 0, y: -5, duration: 0.12)]))
                                        part.decor?.run(.sequence([.rotate(toAngle: 0.14, duration: 0.10), .rotate(toAngle: -0.14, duration: 0.12), .rotate(toAngle: 0, duration: 0.10)]))
                                    }
                                },
                                .fadeOut(withDuration: 0.2),
                                .removeFromParent()
                            ]))
                            b.action = .stroll; b.timer = 0.8
                            if b.vy <= 1 { b.vy = 160; b.falling = true }
                        } else if roll < 0.70 {
                            // 交互动画 B：把礼盒顶在头顶原地欢呼转圈炫耀，随后礼盒化成漫天星辰！
                            g.claimed = true
                            droppedGifts.remove(at: idx)
                            g.node.removeFromParent()
                            g.node.position = CGPoint(x: 0, y: 40)
                            g.node.setScale(0.75)
                            b.root.addChild(g.node)
                            b.root.run(.sequence([
                                .moveBy(x: 0, y: 12, duration: 0.14), .moveBy(x: 0, y: -12, duration: 0.14),
                                .scaleX(to: -b.dir, duration: 0.14),
                                .moveBy(x: 0, y: 10, duration: 0.14), .moveBy(x: 0, y: -10, duration: 0.14),
                                .scaleX(to: b.dir, duration: 0.14),
                            ]))
                            g.node.run(.sequence([
                                .wait(forDuration: 0.85),
                                .run { [weak self] in
                                    self?.spawnBurstParticles(at: CGPoint(x: b.x, y: b.y + 44), hearts: true)
                                },
                                .group([.scale(to: 1.3, duration: 0.18), .fadeOut(withDuration: 0.18)]),
                                .removeFromParent()
                            ]))
                            b.action = .stroll; b.timer = 0.9
                        } else {
                            // 交互动画 C：拆开礼物盒蹦出隐藏小玩具
                            unwrapGift(g, at: idx, by: b)
                        }
                    }
                    foundGiftToOpen = true
                    break
                } else {
                    // 发现礼物后立刻取消发呆，急切加速小跑去捡！
                    b.action = .stroll
                    b.dir = dx >= 0 ? 1 : -1
                    rushingToGift = true
                    break
                }
            }
            if foundGiftToOpen { continue }

            // 2.5) 圣诞雪球大炮彩蛋：伙伴架起红金雪球炮装弹开炮，轰击圣诞树、雪人或其他伙伴！
            if Cfg.snowballsEnabled, !rushingToGift, b.cannonCooldown <= 0, b.action == .stroll, Double.random(in: 0...1) < 0.035 {
                var candTargets: [CGPoint] = []
                for tr in trees where !tr.falling && !tr.removing && abs(tr.node.position.x - b.x) > 75 && abs(tr.node.position.x - b.x) < 560 {
                    candTargets.append(CGPoint(x: tr.node.position.x, y: tr.node.position.y + 34 * tr.currentScale))
                }
                for ball in balls where ball.decor != nil && !ball.falling && abs(ball.x - b.x) > 75 && abs(ball.x - b.x) < 560 {
                    candTargets.append(CGPoint(x: ball.x, y: ball.y + 12))
                }
                for other in buddies where other !== b && abs(other.x - b.x) > 75 && abs(other.x - b.x) < 560 {
                    candTargets.append(CGPoint(x: other.x, y: other.y + 18))
                }
                // 跨屏对射：自己贴着交界、对面也有伙伴贴着它的交界 → 直接隔屏轰过去
                // 横向两屏紧贴可直接相加，纵向按屏高比例换算（主屏 1112 / 扩展屏 960）
                if b.x > size.width - 520, let nb = neighborRight {
                    for other in nb.buddies where other.wallSide == 0 && !other.falling && other.enteringSide == 0 && other.x < 520 {
                        let pt = CGPoint(x: size.width + other.x,
                                         y: other.y * (size.height / max(1, nb.size.height)) + 18)
                        candTargets.append(pt)
                        candTargets.append(pt)   // 双倍权重，让隔屏对打更容易发生
                    }
                }
                if b.x < 520, let nb = neighborLeft {
                    for other in nb.buddies where other.wallSide == 0 && !other.falling && other.enteringSide == 0 && other.x > nb.size.width - 520 {
                        let pt = CGPoint(x: other.x - nb.size.width,
                                         y: other.y * (size.height / max(1, nb.size.height)) + 18)
                        candTargets.append(pt)
                        candTargets.append(pt)
                    }
                }
                if let targetPt = candTargets.randomElement() {
                    b.cannonCooldown = rnd(12, 19)
                    b.action = .idle
                    b.timer = 2.8
                    fireSnowballCannon(by: b, toward: targetPt)
                    continue
                }
            }

            switch b.action {
            case .stroll:
                let moveSpeed = rushingToGift ? max(92, b.speed * 1.9) : b.speed
                b.x += b.dir * moveSpeed * dt
                // 跨屏：走到本屏真正的左右边缘、且隔壁有屏时，不原地掉头，直接走出去交给隔壁屏
                if b.crossingOut == 0, b.wallSide == 0, b.windowPile == nil, !rushingToGift, b.y < 26,
                   b.enteringSide == 0,
                   t - lastBuddyCrossT > 16,
                   (b.x <= surf.minX && surf.minX <= 42 && neighborLeft != nil)
                    || (b.x >= surf.maxX && surf.maxX >= size.width - 42 && neighborRight != nil) {
                    b.crossingOut = b.x <= surf.minX ? -1 : 1
                    b.dir = b.crossingOut
                }
                if b.crossingOut != 0 {
                    // 中途掉头/被别的事件改了朝向，就放弃这次跨屏，别拖着"出门"状态乱走
                    if b.dir != b.crossingOut { b.crossingOut = 0 }
                    // 继续往屏幕外走，等完全出界后在循环末尾统一交接
                    else if (b.crossingOut < 0 && b.x < -30) || (b.crossingOut > 0 && b.x > size.width + 30) {
                        crossOut.append((b, b.crossingOut))
                    }
                } else if b.x <= surf.minX || b.x >= surf.maxX {
                    let hitLeft = b.x <= surf.minX
                    b.x = hitLeft ? surf.minX : surf.maxX
                    // 地面伙伴靠近屏幕最左/最右边缘时，偶尔自动趴上去扒住侧面攀爬！
                    if !rushingToGift, !b.prefersDock, b.windowPile == nil, b.wallCooldown <= 0,
                       ((hitLeft && b.x <= 34) || (!hitLeft && b.x >= size.width - 34)),
                       Double.random(in: 0...1) < 0.45 {
                        b.y = 84
                        attachBuddyToWall(b, side: hitLeft ? -1 : 1)
                        b.wallClimbDir = 1
                        break
                    }
                    // 到达 Dock 边缘或靠近 Dock 的地面边缘时，偶尔变出「圣诞蝴蝶结魔法小梯子」上下 Dock！
                    if !rushingToGift, b.ladderCooldown <= 0, let d = dockPile, d.topY > 24 {
                        let canClimbDown = b.prefersDock && Double.random(in: 0...1) < 0.78
                        let canClimbUp   = !b.prefersDock && ((b.groundSide < 0 && !hitLeft) || (b.groundSide > 0 && hitLeft)) && Double.random(in: 0...1) < 0.78
                        if canClimbDown {
                            let edgeX = hitLeft ? (d.minX + 12) : (d.minX + d.width - 12)
                            let endX  = hitLeft ? max(24, d.minX - 28) : min(size.width - 24, d.minX + d.width + 28)
                            b.ladderStart = CGPoint(x: edgeX, y: d.topY)
                            b.ladderEnd   = CGPoint(x: endX, y: 2)
                            b.ladderTargetPrefersDock = false
                            b.ladderProgress = 0
                            let ladder = makeChristmasLadder(from: b.ladderStart, to: b.ladderEnd)
                            world.addChild(ladder)
                            b.ladderNode = ladder
                            spawnBurstParticles(at: CGPoint(x: edgeX, y: d.topY + 14), hearts: false)
                            break
                        } else if canClimbUp {
                            let nearLeft = b.groundSide < 0
                            let startX = nearLeft ? max(24, d.minX - 28) : min(size.width - 24, d.minX + d.width + 28)
                            let endX   = nearLeft ? (d.minX + 12) : (d.minX + d.width - 12)
                            b.ladderStart = CGPoint(x: startX, y: 2)
                            b.ladderEnd   = CGPoint(x: endX, y: d.topY)
                            b.ladderTargetPrefersDock = true
                            b.ladderProgress = 0
                            let ladder = makeChristmasLadder(from: b.ladderStart, to: b.ladderEnd)
                            world.addChild(ladder)
                            b.ladderNode = ladder
                            spawnBurstParticles(at: CGPoint(x: startX, y: 16), hearts: false)
                            break
                        }
                    }
                    b.dir = hitLeft ? 1 : -1
                }
                let phaseShift = CGFloat(b.kind.rawValue) * 1.4
                let danceMul: CGFloat = HolidayPlayer.shared.isPlaying ? 1.45 : (rushingToGift ? 1.55 : 1.0)
                let hopFreq: CGFloat = rushingToGift ? 16.5 : 10.5
                b.body.position.y = abs(sin(t * hopFreq + phaseShift)) * 3.0 * danceMul
                b.body.zRotation = sin(t * hopFreq + phaseShift) * 0.05 * danceMul

                if let p = surf.pile, let c = p.col(at: b.x), p.h[c] > 4, Int(t * 60).isMultiple(of: 16) {
                    spawnClump(at: CGPoint(x: b.x - b.dir * 6, y: b.y + 3),
                               vel: CGVector(dx: -b.dir * rnd(20, 45), dy: rnd(30, 65)),
                               sourceID: SnowScene.dockID, discardOnLanding: true)
                }

                if b.timer <= 0 && b.crossingOut == 0 {
                    let roll = Double.random(in: 0...1)
                    if roll < 0.30 && Cfg.snowballsEnabled {
                        b.action = .throwBall
                        b.timer = 0.8
                    } else if roll < 0.44 && Cfg.snowballsEnabled && b.snowmanCooldown <= 0 {
                        b.action = .buildSnowman
                        b.timer = 1.0
                        b.snowmanCooldown = 34.0
                    } else {
                        b.action = .idle
                        b.timer = rnd(1.0, 2.2)
                    }
                }
            case .idle:
                b.body.position.y = abs(sin(t * 3.2 + CGFloat(b.kind.rawValue))) * 1.0
                b.body.zRotation = 0
                if b.timer <= 0 {
                    if Bool.random() { b.dir = -b.dir }
                    b.action = .stroll
                    b.speed = rnd(36, 58)
                    b.timer = rnd(2.5, 5.5)
                }
            case .throwBall:
                b.body.position.y = 0
                b.body.zRotation = 0
                if b.timer > 0.45 && b.timer - dt <= 0.45 {
                    buddyTossSnowball(b, towardX: b.x + b.dir * rnd(100, 210))
                }
                if b.timer <= 0 {
                    b.action = .stroll
                    b.timer = rnd(2.5, 4.5)
                }
            case .buildSnowman:
                b.body.position.y = abs(sin(t * 12)) * 2.5
                if b.timer > 0.4 && b.timer - dt <= 0.4 {
                    if let p = surf.pile, let bt = ballTex, let st = speckTex {
                        let bx = max(surf.minX + 20, min(surf.maxX - 20, b.x + b.dir * 24))
                        let radii: [CGFloat] = p === dockPile ? [15, 11, 8] : [19, 14, 10]
                        var stackBalls: [Snowball] = []
                        for (idx, r) in radii.enumerated() {
                            let sb = Snowball(body: bt, specks: st)
                            sb.r = r
                            sb.x = bx
                            if idx == 0 {
                                sb.pile = p
                                sb.y = p.topY + r - 1.5
                            } else {
                                let under = stackBalls[idx - 1]
                                sb.below = under
                                sb.y = under.y + under.r + r * 0.82
                            }
                            sb.node.zPosition = 6.5 + CGFloat(idx) * 0.3
                            sb.layout()
                            sb.node.setScale(0.2)
                            sb.node.run(.sequence([.wait(forDuration: Double(idx) * 0.08), .scale(to: 1.0, duration: 0.14)]))
                            world.addChild(sb.node)
                            balls.append(sb)
                            stackBalls.append(sb)
                        }
                        makeSnowman(stackBalls)
                        trimBalls()
                        spawnBurstParticles(at: CGPoint(x: bx, y: p.topY + 34), hearts: true)
                    }
                }
                if b.timer <= 0 {
                    b.action = .stroll
                    b.timer = rnd(3.0, 5.5)
                }
            }

            b.root.xScale = b.dir
            b.root.position = CGPoint(x: b.x, y: b.y)
        }

        for (b, d) in crossOut { handOffBuddy(b, exitingRight: d > 0) }
    }

    /// 把一位走出本屏边缘的伙伴交接给隔壁屏，让它从对面屏幕边缘接着走
    func handOffBuddy(_ b: SnowBuddy, exitingRight: Bool) {
        guard let target = exitingRight ? neighborRight : neighborLeft else { return }
        guard target.buddies.count < 9 else { return }   // 对面太挤就不放行
        b.crossingOut = 0
        b.ladderNode?.removeFromParent()
        b.parachuteNode?.removeFromParent()
        b.root.removeAllActions()
        b.root.removeFromParent()
        buddies.removeAll { $0 === b }
        if draggedBuddy === b { draggedBuddy = nil }
        lastBuddyCrossT = t
        // 从本屏右缘走出去 = 进入右邻屏的「左缘」；从本屏左缘走出去 = 进入左邻屏的「右缘」。
        // 之前这里取反了，导致主屏（最左屏）的伙伴会凭空从自己左边缘长出来。
        target.receiveBuddy(kind: b.kind, enteringFromLeft: exitingRight)
        print("BUDDY_CROSS \(b.kind) exitingRight=\(exitingRight) -> display \(target.display?.id ?? 0)")
    }

    /// 接收隔壁屏走过来的伙伴：在本屏对应边缘出现，继续沿原来的方向走
    func receiveBuddy(kind: BuddyKind, enteringFromLeft: Bool) {
        guard Cfg.dockBuddyEnabled else { return }
        let b = spawnSingleBuddy(kind: kind, nth: 0, animatePop: false)
        b.isVisitor = true
        b.crossingOut = 0
        b.prefersDock = false
        b.windowPile = nil
        b.falling = false
        b.wallSide = 0
        b.groundSide = enteringFromLeft ? -1 : 1
        b.y = ground?.topY ?? 0
        b.enteringSide = enteringFromLeft ? -1 : 1
        b.x = enteringFromLeft ? -30 : size.width + 30
        b.dir = enteringFromLeft ? 1 : -1
        b.action = .stroll
        b.timer = rnd(2.5, 5.0)
        b.root.xScale = b.dir
        b.root.position = CGPoint(x: b.x, y: b.y)
        lastBuddyCrossT = t
        if CommandLine.arguments.contains("--diagnostics") {
            print("BUDDY_ENTER \(kind.rawValue) display=\(display?.id ?? 0) enteringFromLeft=\(enteringFromLeft) x=\(Int(b.x)) dir=\(b.dir > 0 ? ">" : "<")")
        }
        spawnBurstParticles(at: CGPoint(x: enteringFromLeft ? 12 : size.width - 12, y: b.y + 18), hearts: false)
    }
}
