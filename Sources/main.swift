import Cocoa
import Darwin

setbuf(stdout, nil)

// Read-only diagnostics never start overlays or contend with the official app.
if CommandLine.arguments.contains("--display-info") {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        for d in DisplayGeometry.current() {
            print("display=\(d.id) appKit=\(d.frame) quartz=\(d.quartzFrame) scale=\(d.scale)")
        }
    }
    exit(0)
}

// Single-instance guard: launching the app again (e.g. double-clicking WinterIsComing.app
// while it already snows) must not spawn a second overlay
let lockPath = "/tmp/winter-is-coming.\(getuid()).lock"
let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o644)
if lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
    // 锁被占用：判断持有者是谁，避免"多屏版自己重复启动"被误报成"原版在运行"
    var holderPID: pid_t = 0
    let rfd = open(lockPath, O_RDONLY)
    if rfd >= 0 {
        var buf = [CChar](repeating: 0, count: 32)
        let n = read(rfd, &buf, 31)
        close(rfd)
        if n > 0 {
            let s = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
            holderPID = pid_t(s) ?? 0
        }
    }
    var holderIsMultiDisplay = false
    if holderPID > 0 {
        var pathBuf = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(holderPID, &pathBuf, UInt32(pathBuf.count)) > 0 {
            let path = String(cString: pathBuf)
            if path.contains("SnowTale Multi Display") || path.contains("SnowTaleMultiDisplay") {
                holderIsMultiDisplay = true
            }
        }
    }
    if holderIsMultiDisplay {
        // 多屏版已经在跑：直接静默退出，不弹窗打扰
        print("❄︎ SnowTale MultiDisplay 已在运行（PID \(holderPID)），本次启动退出。")
        exit(0)
    }
    print("❄︎ 原版 SnowTale 正在运行，请先从菜单栏雪花图标退出，再打开多屏版。")
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let alert = NSAlert()
        alert.messageText = "原版 SnowTale 正在运行"
        alert.informativeText = "请先点击菜单栏雪花图标，选择退出原版，再打开 SnowTale MultiDisplay。这样可避免重复下雪和音频叠加。"
        alert.addButton(withTitle: "好的")
        alert.runModal()
    }
    exit(0)
}
if lockFD >= 0 {
    // 把自己的 PID 写入锁文件，供重复启动时识别持有者
    ftruncate(lockFD, 0)
    let pidStr = "\(getpid())\n"
    _ = pidStr.withCString { pwrite(lockFD, $0, strlen($0), 0) }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // no Dock icon
    app.run()
}
