import Cocoa
import SpriteKit
import Metal
import QuartzCore

/// 诊断用：分阶段耗时累计（进入render→拿到drawable、拿到drawable→commit、commit→GPU完成）
final class PhaseStats: @unchecked Sendable {
    static let shared = PhaseStats()
    private let lock = NSLock()
    private var waitNs: UInt64 = 0
    private var workNs: UInt64 = 0
    private var gpuNs: UInt64 = 0
    private var n: UInt64 = 0
    func add(wait w: UInt64, work k: UInt64) {
        lock.lock(); waitNs &+= w; workNs &+= k; lock.unlock()
    }
    func addGPU(_ g: UInt64) {
        lock.lock(); gpuNs &+= g; n &+= 1; lock.unlock()
    }
    func snapshot() -> (wait: Double, work: Double, gpu: Double, n: UInt64) {
        lock.lock(); defer { lock.unlock() }
        let c = max(n, 1)
        return (Double(waitNs) / Double(c) / 1e6, Double(workNs) / Double(c) / 1e6, Double(gpuNs) / Double(c) / 1e6, n)
    }
}

/// Explicit per-display rendering avoids SKView's cross-display frame scheduler.
@MainActor final class SnowRenderView: NSView {
    private let metalLayer = CAMetalLayer()
    private let renderer: SKRenderer
    private let queue: MTLCommandQueue
    private let inFlight = DispatchSemaphore(value: 3)
    private var lastFrame = -Double.infinity
    private(set) var scene: SnowScene?
    private(set) var presentedFrames: UInt64 = 0
    // 掉帧原因计数（诊断用）
    var skipThrottle: UInt64 = 0
    var skipInFlight: UInt64 = 0
    var skipNoDrawable: UInt64 = 0
    var renderDurationNs: UInt64 = 0
    var updateDurationNs: UInt64 = 0
    var isPaused = false
    var preferredFramesPerSecond = 60
    private var frameLink: AnyObject?
    private var fallbackTimer: Timer?
    var linkTickCount: UInt64 = 0
    var linkTickMod = 0
    var linkDebug = ""

    static let diagnostics = CommandLine.arguments.contains("--diagnostics")
    /// 降倍率出帧（省 drawable 内存与 GPU 合成带宽）。前提：scene.scaleMode 必须是 .aspectFill（见 AppDelegate.makeOverlay），
    /// 这样 SKRenderer 才按 scene.size → viewport 正确缩放 1.5x；用 .resizeFill 时它会把 scene.size 回写成 px/2，
    /// 画面放大 4/3 并裁切（之前踩过的坑）。
    /// 每屏渲染倍率上限（由 AppDelegate 按屏设置：主屏 1.5，副屏 1.25）。原生 2x 降档省 drawable 内存与 GPU 带宽。
    var maxRenderScale: CGFloat = 1.5
    private(set) var activeRenderScale: CGFloat = 0
    private(set) var activePixelSize = CGSize.zero
    /// 用 CADisplayLink（系统 vsync）驱动出帧。纯 Timer 在非活跃/后台 app 上会被系统 timer coalescing 压到 ~30Hz。
    func startDisplayLinkIfNeeded() {
        if frameLink != nil || fallbackTimer != nil { return }
        if #available(macOS 14.0, *) {
            let link = self.displayLink(target: self, selector: #selector(displayLinkFired(_:)))
            link.add(to: .main, forMode: .common)
            frameLink = link
        } else {
            let timer = Timer(timeInterval: 1.0 / Double(max(1, preferredFramesPerSecond)), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.render(at: CACurrentMediaTime()) }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }
    func stopDriver() {
        if #available(macOS 14.0, *) { (frameLink as? CADisplayLink)?.invalidate() }
        frameLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }
    @objc private func displayLinkFired(_ link: Any) {
        linkTickCount += 1
        if #available(macOS 14.0, *), let dl = link as? CADisplayLink, linkTickCount % 60 == 1 {
            let r = dl.preferredFrameRateRange
            linkDebug = "ts=\(String(format: "%.4f", dl.timestamp)) dur=\(String(format: "%.4f", dl.duration)) tgt=\(String(format: "%.4f", dl.targetTimestamp)) range=[\(r.minimum)-\(r.preferred)-\(r.maximum)]"
        }
        // 目标帧率是刷新率的整数分之一（见 AppDelegate.targetFrameRate）：按「每 N 个 vsync 出 1 帧」硬分频。
        // 不能只靠 render() 里的时间阈值：30fps 的阈值(16.7ms)与 60Hz 的 vsync 间隔打平，抖动下会漏放约 4 成 tick，实测跑成 ~38fps。
        let refresh = max(1, window?.screen?.maximumFramesPerSecond ?? 60)
        let divisor = max(1, Int((Double(refresh) / Double(max(1, preferredFramesPerSecond))).rounded()))
        if divisor > 1 {
            linkTickMod += 1
            if linkTickMod % divisor != 0 { return }
        }
        render(at: CACurrentMediaTime())
    }

    override init(frame: NSRect) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Metal device unavailable")
        }
        self.queue = queue
        renderer = SKRenderer(device: device)
        super.init(frame: frame)
        renderer.ignoresSiblingOrder = true
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.backgroundColor = NSColor.clear.cgColor
        metalLayer.framebufferOnly = true
        // 3 个 drawable：vsync 时上一帧的 drawable 还压在 WindowServer 手里（要 vsync 后几 ms 才释放），
        // 只有 2 个的话每个 tick 都抢不到空闲 → 隔一次 vsync 才出一帧 → 被锁在 30fps。
        metalLayer.maximumDrawableCount = 3
        metalLayer.allowsNextDrawableTimeout = true
        wantsLayer = true
        layer = metalLayer
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func presentScene(_ next: SnowScene?) {
        scene?.overlayView = nil
        renderer.scene = nil
        scene = next
        if let next = next {
            next.overlayView = self
            next.prepareScene()
            renderer.scene = next
        }
        lastFrame = -Double.infinity
    }
    func render(at now: TimeInterval) {
        guard !isPaused, let scene = scene, window?.isVisible == true,
              bounds.width > 0, bounds.height > 0 else { return }
        guard now - lastFrame >= 0.5 / Double(preferredFramesPerSecond) else { skipThrottle += 1; return }
        let diag = Self.diagnostics
        let tEnter = diag ? DispatchTime.now().uptimeNanoseconds : 0
        guard inFlight.wait(timeout: .now()) == .success else { skipInFlight += 1; return }
        // 降倍率省 GPU 带宽与 IOSurface 内存；contentsScale 与 viewport 用同一倍率。
        let scale = min(window?.backingScaleFactor ?? 1, maxRenderScale)
        if metalLayer.contentsScale != scale { metalLayer.contentsScale = scale }
        let pixels = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if metalLayer.drawableSize != pixels { metalLayer.drawableSize = pixels }
        activeRenderScale = scale
        activePixelSize = pixels
        if scene.size != bounds.size { scene.size = bounds.size }
        guard let drawable = metalLayer.nextDrawable(), let command = queue.makeCommandBuffer() else {
            skipNoDrawable += 1
            inFlight.signal(); return
        }
        let tGot = diag ? DispatchTime.now().uptimeNanoseconds : 0
        lastFrame = now
        let t0 = DispatchTime.now().uptimeNanoseconds
        // 保险：万一有路径回写 scene.size，渲染期间屏蔽 didChangeSize，避免每帧重建场景。
        scene.suppressSizeChange = true
        renderer.update(atTime: now)
        let t1 = DispatchTime.now().uptimeNanoseconds
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderer.render(withViewport: CGRect(origin: .zero, size: pixels), commandBuffer: command, renderPassDescriptor: pass)
        if scene.size != bounds.size { scene.size = bounds.size }
        scene.suppressSizeChange = false
        command.present(drawable)
        let semaphore = inFlight
        if diag {
            let tCommit = DispatchTime.now().uptimeNanoseconds
            command.addCompletedHandler { _ in
                PhaseStats.shared.addGPU(DispatchTime.now().uptimeNanoseconds - tCommit)
                semaphore.signal()
            }
        } else {
            command.addCompletedHandler { _ in semaphore.signal() }
        }
        command.commit()
        let t2 = DispatchTime.now().uptimeNanoseconds
        if diag { PhaseStats.shared.add(wait: tGot - tEnter, work: t2 - tGot) }
        updateDurationNs += t1 - t0
        renderDurationNs += t2 - t0
        presentedFrames += 1
    }
    override func mouseDown(with event: NSEvent) { scene?.mouseDown(with: event) }
    override func mouseDragged(with event: NSEvent) { scene?.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { scene?.mouseUp(with: event) }
}
