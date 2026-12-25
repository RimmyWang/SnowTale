import Cocoa

// MARK: - 参数设置（随便改）

enum Cfg {
    static var targetFlakes = 340            // 同时飘落的雪花数量（40...950）
    static var flakeSizeScale: CGFloat = 1.0 // 雪花大小倍率（0.55...1.65）
    static var windBias: CGFloat = 0         // 风力风向偏移（-1.0 左风 ... +1.0 右风）
    static var driftDepth: CGFloat = 24      // 底部最大积雪厚度（pt，10...48）
    static var windowPileMax: CGFloat { max(8, driftDepth * 0.68) }
    static var dockPileMax: CGFloat { 6 }   // Dock 只留一条贴顶的薄雪（原来 0.85×driftDepth≈20pt 太厚，把动物垫高、显得大一圈）
    static var groundPileMax: CGFloat { driftDepth }

    static let colW: CGFloat = 3             // 积雪高度图每一列的宽度（像素）
    static let gravity: CGFloat = 900        // 雪滑落时的重力
    static var pollInterval: Double { saveBattery ? 1.0 / 15.0 : 1.0 / 30.0 }
    static let maxClumps = 900               // 同时存在的下落雪团上限
    static let dockPad: CGFloat = 10         // 图标区域两侧延伸至 Dock 顶面圆角边缘
    static let dockTopOffset: CGFloat = -1   // 雪浮在程序坞上方就调小，陷进程序坞里就调大
    static var intensityFraction: CGFloat {  // 0.0 (微雪 40) ... 1.0 (暴雪 950)
        max(0, min(1, CGFloat(targetFlakes - 40) / 910.0))
    }
    static var fallSpeed: CGFloat {          // 下落速度随雪势联动（微雪 1.15x ... 暴雪 3.10x）
        1.15 + intensityFraction * 1.95
    }
    static var gustScale: CGFloat {          // 阵风起伏随雪势联动（微雪 0.75x ... 暴雪 1.85x）
        0.75 + intensityFraction * 1.10
    }
    static let flakesInFront = true          // 部分最小的雪花落在窗口前面，这样能落到程序坞上
    static let inFrontFraction: CGFloat = 0.45 // 最小那一层里落在最前面的比例（0...1）
    static let ballStartRadius: CGFloat = 3  // 新雪球的起始半径
    static let ballMaxRadius: CGFloat = 28   // 雪球长到这个尺寸就不再变大
    static let maxBalls = 20                 // 停放着的雪球超过这个数量时，被移除最旧的那些
    static let dockGain: CGFloat = 3.0       // 落到程序坞上的雪按这个倍数计算，好让它堆得起来

    static var snowOnWindows = true          // 窗口顶部积雪
    static var snowOnDock = true             // 程序坞积雪
    static var dockHoverDropSnow = false     // Dock 图标放大时是否震落 Dock 积雪与雪球（默认关闭，平滑跟随）
    static var autoClear = true              // 地面堆满时是否让铲雪车自动出动
    static var snowballsEnabled = true       // 雪球与雪人交互开关
    static var dockBuddyEnabled = true       // 圣诞伙伴团总开关
    static var buddyCounts: [Int] = [1, 1, 1, 1, 1, 1] // 每位伙伴数量：0小狗 / 1企鹅 / 2麋鹿 / 3姜饼人 / 4北极熊 / 5小精灵（各自 0...3）
    static var plowStyle = 0                 // 0 经典黄 / 1 圣诞红 / 2 姜饼糖 / 3 冰晶雪
    static var plowSpeedScale: CGFloat = 1.0 // 铲雪小推车速度倍率（0.5...2.2）
    static var plowLivePreview = true        // 调配模式：点击涂装配色时实时预览推车效果
    static let cleanupThreshold: CGFloat = 0.8  // 触发铲雪车的地面堆积程度（0...1）
    static let sweepDuration: CGFloat = 7.0  // 铲雪车走完整个屏幕需要的基准秒数
    static var sweepInterval: CGFloat = 180  // 距上次清扫这么多秒后铲雪车也会自己出来

    static var garlandsEnabled = true        // 顶部彩灯串开关
    static var garlandPreset = 0             // 0 经典 / 1 暖光 / 2 冰晶 / 3 糖果
    static var garlandTwinkle: CGFloat = 0.45 // 闪烁速度（0 慢呼吸 ... 1 派对快闪）

    static var christmasTreesEnabled = true  // Dock / 屏幕底部圣诞树装饰开关
    static var christmasTreePlacement = 0    // 0 仅 Dock 两侧 / 1 仅屏幕底部 / 2 Dock + 底部

    static var showOverFullscreen = true     // 在全屏应用上方下雪
    static var desktopOnlySnow = true        // 雪花只在桌面显示，不覆盖普通 app 窗口（降窗口层级到桌面图标层）
    static var capturable = false            // 允许雪花出现在系统截屏/录屏里（默认关，会议共享屏幕更干净）
    static var preciseDock = true            // 精确贴合 Dock（CoreDock/AX 实测位置）；关闭后改用按 Dock 配置估算的区域
    /// 仅由 --capturable 启动参数设置，不参与 signature / save，避免命令行开关污染持久化偏好
    static var capturableOverride: Bool? = nil
    static var effectiveCapturable: Bool { capturableOverride ?? capturable }
    static var saveBattery = true            // 省电模式（降帧并减少雪花数）—— 默认开启以降低双屏负载
    static var screensaverIdleSeconds = 0    // 圣诞屏保空闲自动触发秒数（0=仅手动，30/60/180/300/600）
    static var hotCorner = 0                 // 触发角：0=关 / 1=左上 / 2=右上 / 3=左下 / 4=右下（触发圣诞屏保）

    static var reindeerInterval: CGFloat = 600  // 驯鹿多久飞过一次
    static var jingle = false                // 驯鹿飞过时是否响铃儿响叮当
    static var santaWithReindeer = true      // 圣诞老人驾驭驯鹿雪橇开关
    static var musicRepeatOne = false        // 音乐单曲循环（关闭时按列表顺序轮播）
    static let reindeerFlightDuration: CGFloat = 9.0  // 驯鹿一次飞过的秒数

    // MARK: - 设置持久化（重启后保留上次的所有设置）

    /// 所有设置项拼成一个指纹，用于检测"设置被改过"，改过才写盘，避免每次启动都覆盖。
    static var signature: String {
        [
            "\(targetFlakes)", "\(flakeSizeScale)", "\(windBias)", "\(driftDepth)",
            "\(snowOnWindows)", "\(snowOnDock)", "\(dockHoverDropSnow)", "\(autoClear)",
            "\(snowballsEnabled)", "\(dockBuddyEnabled)", buddyCounts.map(String.init).joined(separator: ","),
            "\(plowStyle)", "\(plowSpeedScale)", "\(plowLivePreview)", "\(sweepInterval)",
            "\(garlandsEnabled)", "\(garlandPreset)", "\(garlandTwinkle)",
            "\(christmasTreesEnabled)", "\(christmasTreePlacement)",
            "\(showOverFullscreen)", "\(desktopOnlySnow)", "\(capturable)", "\(preciseDock)", "\(saveBattery)",
            "\(screensaverIdleSeconds)", "\(hotCorner)", "\(reindeerInterval)", "\(jingle)", "\(santaWithReindeer)",
            "\(musicRepeatOne)",
        ].joined(separator: "|")
    }

    static func load() {
        let ud = UserDefaults.standard
        guard ud.bool(forKey: "wic_cfg_saved") else { return }   // 首次运行用默认值
        func dbl(_ k: String, _ fallback: Double) -> Double {
            (ud.object(forKey: k) as? NSNumber)?.doubleValue ?? fallback
        }
        targetFlakes = Int(dbl("wic_cfg_flakes", Double(targetFlakes)))
        flakeSizeScale = CGFloat(dbl("wic_cfg_sizeScale", Double(flakeSizeScale)))
        windBias = CGFloat(dbl("wic_cfg_windBias", Double(windBias)))
        driftDepth = CGFloat(dbl("wic_cfg_driftDepth", Double(driftDepth)))
        snowOnWindows = ud.bool(forKey: "wic_cfg_snowOnWindows")
        snowOnDock = ud.bool(forKey: "wic_cfg_snowOnDock")
        dockHoverDropSnow = ud.bool(forKey: "wic_cfg_hoverDrop")
        autoClear = ud.bool(forKey: "wic_cfg_autoClear")
        snowballsEnabled = ud.bool(forKey: "wic_cfg_snowballs")
        dockBuddyEnabled = ud.bool(forKey: "wic_cfg_buddies")
        if let arr = ud.array(forKey: "wic_cfg_buddyCounts") as? [NSNumber], arr.count == 6 {
            buddyCounts = arr.map { max(0, min(3, $0.intValue)) }
        }
        plowStyle = max(0, min(3, ud.integer(forKey: "wic_cfg_plowStyle")))
        plowSpeedScale = CGFloat(dbl("wic_cfg_plowSpeed", Double(plowSpeedScale)))
        plowLivePreview = ud.bool(forKey: "wic_cfg_plowPreview")
        sweepInterval = CGFloat(dbl("wic_cfg_sweepInterval", Double(sweepInterval)))
        garlandsEnabled = ud.bool(forKey: "wic_cfg_garlands")
        garlandPreset = max(0, min(3, ud.integer(forKey: "wic_cfg_garlandPreset")))
        garlandTwinkle = CGFloat(dbl("wic_cfg_garlandTwinkle", Double(garlandTwinkle)))
        christmasTreesEnabled = ud.bool(forKey: "wic_cfg_trees")
        christmasTreePlacement = max(0, min(2, ud.integer(forKey: "wic_cfg_treePlacement")))
        showOverFullscreen = ud.bool(forKey: "wic_cfg_overFullscreen")
        desktopOnlySnow = ud.bool(forKey: "wic_cfg_desktopOnly")
        capturable = ud.bool(forKey: "wic_cfg_capturable")
        preciseDock = (ud.object(forKey: "wic_cfg_preciseDock") as? NSNumber)?.boolValue ?? true
        saveBattery = ud.bool(forKey: "wic_cfg_saveBattery")
        screensaverIdleSeconds = ud.integer(forKey: "wic_cfg_saverIdle")
        hotCorner = max(0, min(4, ud.integer(forKey: "wic_cfg_hotCorner")))
        reindeerInterval = CGFloat(dbl("wic_cfg_reindeerInterval", Double(reindeerInterval)))
        jingle = ud.bool(forKey: "wic_cfg_jingle")
        santaWithReindeer = ud.bool(forKey: "wic_cfg_santa")
        musicRepeatOne = ud.bool(forKey: "wic_cfg_musicRepeatOne")
    }

    static func save() {
        let ud = UserDefaults.standard
        ud.set(Int(targetFlakes), forKey: "wic_cfg_flakes")
        ud.set(Double(flakeSizeScale), forKey: "wic_cfg_sizeScale")
        ud.set(Double(windBias), forKey: "wic_cfg_windBias")
        ud.set(Double(driftDepth), forKey: "wic_cfg_driftDepth")
        ud.set(snowOnWindows, forKey: "wic_cfg_snowOnWindows")
        ud.set(snowOnDock, forKey: "wic_cfg_snowOnDock")
        ud.set(dockHoverDropSnow, forKey: "wic_cfg_hoverDrop")
        ud.set(autoClear, forKey: "wic_cfg_autoClear")
        ud.set(snowballsEnabled, forKey: "wic_cfg_snowballs")
        ud.set(dockBuddyEnabled, forKey: "wic_cfg_buddies")
        ud.set(buddyCounts, forKey: "wic_cfg_buddyCounts")
        ud.set(plowStyle, forKey: "wic_cfg_plowStyle")
        ud.set(Double(plowSpeedScale), forKey: "wic_cfg_plowSpeed")
        ud.set(plowLivePreview, forKey: "wic_cfg_plowPreview")
        ud.set(Double(sweepInterval), forKey: "wic_cfg_sweepInterval")
        ud.set(garlandsEnabled, forKey: "wic_cfg_garlands")
        ud.set(garlandPreset, forKey: "wic_cfg_garlandPreset")
        ud.set(Double(garlandTwinkle), forKey: "wic_cfg_garlandTwinkle")
        ud.set(christmasTreesEnabled, forKey: "wic_cfg_trees")
        ud.set(christmasTreePlacement, forKey: "wic_cfg_treePlacement")
        ud.set(showOverFullscreen, forKey: "wic_cfg_overFullscreen")
        ud.set(desktopOnlySnow, forKey: "wic_cfg_desktopOnly")
        ud.set(capturable, forKey: "wic_cfg_capturable")
        ud.set(preciseDock, forKey: "wic_cfg_preciseDock")
        ud.set(saveBattery, forKey: "wic_cfg_saveBattery")
        ud.set(screensaverIdleSeconds, forKey: "wic_cfg_saverIdle")
        ud.set(hotCorner, forKey: "wic_cfg_hotCorner")
        ud.set(Double(reindeerInterval), forKey: "wic_cfg_reindeerInterval")
        ud.set(jingle, forKey: "wic_cfg_jingle")
        ud.set(santaWithReindeer, forKey: "wic_cfg_santa")
        ud.set(musicRepeatOne, forKey: "wic_cfg_musicRepeatOne")
        ud.set(true, forKey: "wic_cfg_saved")
    }

    static var effectiveTargetFlakes: Int {
        saveBattery ? min(targetFlakes, 140) : targetFlakes
    }
}

@MainActor final class Stats {
    static let shared = Stats()
    var flakesToday: Int = 0
    var snowmenBuilt: Int = 0
    var plowTrips: Int = 0
    private var dayKey: String = ""
    private var dirty = false
    private var lastFlush = CACurrentMediaTime()
    private var dayCheckedAt: TimeInterval = 0

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private init() {
        let ud = UserDefaults.standard
        let today = Self.dayFmt.string(from: Date())
        let savedDay = ud.string(forKey: "wic_stats_day") ?? today
        dayKey = today
        flakesToday = (savedDay == today) ? ud.integer(forKey: "wic_flakes_today") : 0
        snowmenBuilt = ud.integer(forKey: "wic_snowmen_built")
        plowTrips = ud.integer(forKey: "wic_plow_trips")
    }

    func rollDayIfNeeded() {
        // 每片雪花落地都会调到这里；日期格式化没必要做几百次/秒，每分钟检查一次跨天即可
        let now = CACurrentMediaTime()
        guard now - dayCheckedAt >= 60 else { return }
        dayCheckedAt = now
        let today = Self.dayFmt.string(from: Date())
        if today != dayKey {
            dayKey = today
            flakesToday = 0
            dirty = true
        }
    }

    func addFlakeLanded() {
        rollDayIfNeeded()
        flakesToday += 1
        dirty = true
        if CACurrentMediaTime() - lastFlush > 2.5 { flush() }
    }

    func addSnowman() {
        snowmenBuilt += 1
        dirty = true
        flush()
    }

    func addPlowTrip() {
        plowTrips += 1
        dirty = true
        flush()
    }

    func flush() {
        guard dirty else { return }
        dirty = false
        lastFlush = CACurrentMediaTime()
        let ud = UserDefaults.standard
        ud.set(dayKey, forKey: "wic_stats_day")
        ud.set(flakesToday, forKey: "wic_flakes_today")
        ud.set(snowmenBuilt, forKey: "wic_snowmen_built")
        ud.set(plowTrips, forKey: "wic_plow_trips")
    }
}

// MARK: - Find the Dock (uses macOS CoreDock live geometry, with Accessibility fallback)

private typealias CoreDockGetRectFn = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
private typealias CoreDockGetOrientationFn = @convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void

private let dynamicCoreDockGetRect: CoreDockGetRectFn? = {
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    guard let sym = dlsym(rtldDefault, "CoreDockGetRect") else { return nil }
    return unsafeBitCast(sym, to: CoreDockGetRectFn.self)
}()

private let dynamicCoreDockGetOrientation: CoreDockGetOrientationFn? = {
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    guard let sym = dlsym(rtldDefault, "CoreDockGetOrientationAndPinning") else { return nil }
    return unsafeBitCast(sym, to: CoreDockGetOrientationFn.self)
}()

@MainActor final class DockTracker {
    static let shared = DockTracker()
    private var completions: [@MainActor (CGRect?, String, Bool) -> Void] = []
    private var lastResult: (CGRect?, String, Bool)?
    private var lastFetch = -Double.infinity
    nonisolated static func isAutoHideEnabled() -> Bool {
        UserDefaults(suiteName: "com.apple.dock")?.bool(forKey: "autohide") ?? false
    }
    private(set) var hasGeometry = false
    private(set) var isTrusted = false
    private var warned = false
    private var fetching = false
    private let queue = DispatchQueue(label: "winter.dock-tracker", qos: .utility)

    init() {
        isTrusted = AXIsProcessTrusted()
    }

    @discardableResult
    func refreshTrust() -> Bool {
        isTrusted = AXIsProcessTrusted()
        return isTrusted
    }

    func requestTrustAndOpenSettings() {
        if refreshTrust() { return }
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(opts)
        if isTrusted { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Asynchronously query the Dock icon area frame so Accessibility IPC never blocks the 60fps main loop.
    func fetchFrame(_ completion: @escaping @MainActor (CGRect?, String, Bool) -> Void) {
        // One asynchronous CoreDock/AX query services all display scenes.
        if let result = lastResult, CACurrentMediaTime() - lastFetch < 0.07 {
            completion(result.0, result.1, result.2)
            return
        }
        if completions.count < 16 { completions.append(completion) }
        guard !fetching else { return }
        fetching = true
        let wasWarned = warned
        queue.async { [weak self] in
            let (rect, err, nowTrusted, shouldWarn) = Self.queryFrame(wasWarned: wasWarned)
            Task { @MainActor in
                guard let self = self else { return }
                self.fetching = false
                self.isTrusted = nowTrusted
                self.hasGeometry = rect != nil
                if shouldWarn {
                    self.warned = true
                    print("❄︎ 想精确贴合程序坞：请到「系统设置 → 隐私与安全性 → 辅助功能」勾选本应用（定位失败时暂不显示 Dock 积雪，以免出现在错误屏幕）。")
                }
                self.lastResult = (rect, err, nowTrusted)
                self.lastFetch = CACurrentMediaTime()
                let callbacks = self.completions
                self.completions.removeAll()
                for callback in callbacks { callback(rect, err, nowTrusted) }
            }
        }
    }

    /// Frame of the outer Dock glass pill (global macOS coordinates, origin top-left); nil if unavailable or not bottom Dock
    nonisolated private static func queryFrame(wasWarned: Bool) -> (CGRect?, String, Bool, Bool) {
        if let getRect = dynamicCoreDockGetRect, let getOri = dynamicCoreDockGetOrientation {
            var cdRect = CGRect.zero
            var ori: Int32 = 0
            var pin: Int32 = 0
            getRect(&cdRect)
            getOri(&ori, &pin)
            // ori == 2 means bottom Dock; cdRect is the exact live outer Dock pill frame (no permissions needed)
            if ori == 2, cdRect.width > 60, cdRect.height > 16 {
                return (cdRect, "", true, false)
            }
        }

        let isTrusted = AXIsProcessTrusted()
        if !isTrusted {
            return (nil, "未获得辅助功能权限", false, !wasWarned)
        }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return (nil, "未找到程序坞进程", true, false)
        }
        let axApp = AXUIElementCreateApplication(dock.processIdentifier)
        var childrenRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(axApp, kAXChildrenAttribute as CFString, &childrenRef)
        guard err == .success, let children = childrenRef as? [AXUIElement] else {
            return (nil, "无法读取程序坞子元素（AXError \(err.rawValue)）", true, false)
        }
        var roles: [String] = []
        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            let role = (roleRef as? String) ?? "?"
            roles.append(role)
            guard role == kAXListRole else { continue }
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let pv = posRef, let sv = sizeRef,
                  CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { continue }
            var pos = CGPoint.zero
            var sz = CGSize.zero
            AXValueGetValue(pv as! AXValue, .cgPoint, &pos)
            AXValueGetValue(sv as! AXValue, .cgSize, &sz)
            return (CGRect(x: pos.x - Cfg.dockPad, y: pos.y, width: sz.width + 2 * Cfg.dockPad, height: sz.height), "", true, false)
        }
        return (nil, "程序坞子元素中没有 AXList（角色：\(roles)）", true, false)
    }
}

