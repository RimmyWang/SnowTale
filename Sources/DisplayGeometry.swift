import Cocoa

/// All scene geometry is in logical points, never backing pixels. Quartz window
/// bounds use the primary display's top-left; AppKit uses its bottom-left.
struct DisplayGeometry: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect
    let primaryTop: CGFloat
    let scale: CGFloat

    var quartzFrame: CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }
    func localPoint(_ global: CGPoint) -> CGPoint {
        CGPoint(x: global.x - frame.minX, y: global.y - frame.minY)
    }
    func localRect(_ quartz: CGRect) -> CGRect {
        CGRect(x: quartz.minX - frame.minX,
               y: primaryTop - quartz.maxY - frame.minY,
               width: quartz.width, height: quartz.height)
    }
    func ownsDock(_ quartz: CGRect) -> Bool {
        let r = localRect(quartz)
        // A bottom Dock must belong to this display, not just cross its edge.
        return quartzFrame.contains(CGPoint(x: quartz.midX, y: quartz.midY))
            && r.width > r.height && r.minY > -40 && r.minY < 40
            && r.maxY > 12 && r.maxY < frame.height * 0.5
    }

    @MainActor static func current() -> [DisplayGeometry] {
        let screens = NSScreen.screens
        let top = screens.first?.frame.maxY ?? 0
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            return DisplayGeometry(id: number.uint32Value, frame: screen.frame,
                                   visibleFrame: screen.visibleFrame, primaryTop: top,
                                   scale: screen.backingScaleFactor)
        }
    }
}

/// 后台异步刷新窗口列表，主线程只读缓存。
/// 之前是在主线程每帧同步调 CGWindowListCopyWindowInfo，一次就要 10ms+，把 60fps 直接拖垮成 30fps。
@MainActor enum DesktopWindows {
    private static var lastRequest = -Double.infinity
    private static var refreshing = false
    private static var cached: [[String: Any]] = []
    private static let queue = DispatchQueue(label: "com.snowtale.window-list", qos: .userInitiated)
    /// 窗口列表刷新间隔：窗口拖动/切换后雪附着最多滞后 0.4 秒，视觉上无感
    private static let refreshInterval: Double = 0.4

    static func snapshot() -> [[String: Any]] {
        let now = CACurrentMediaTime()
        if !refreshing && now - lastRequest >= refreshInterval {
            refreshing = true
            lastRequest = now
            queue.async {
                let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
                Task { @MainActor in
                    cached = info
                    refreshing = false
                }
            }
        }
        return cached
    }
    static func invalidate() {
        lastRequest = -Double.infinity
        cached = []
    }
}
