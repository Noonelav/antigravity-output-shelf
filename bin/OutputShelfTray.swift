import Cocoa
import Foundation

// MARK: - Data Models

struct ShelfItem: Codable, Equatable {
    let id: String
    let filename: String
    let storedPath: String
    let originalPath: String?
    let title: String?
    let summary: String?
    let sizeBytes: Int64
    let mimeType: String?
    let createdAt: String
    var pinned: Bool?
    var conversationId: String?
    var taskTitle: String?

    enum CodingKeys: String, CodingKey {
        case id
        case filename
        case storedPath = "stored_path"
        case originalPath = "original_path"
        case title
        case summary
        case sizeBytes = "size_bytes"
        case mimeType = "mime_type"
        case createdAt = "created_at"
        case pinned
        case conversationId = "conversation_id"
        case taskTitle = "task_title"
    }
}

struct ShelfSettings: Codable {
    var autoTray: Bool?
    var autoMirrorDownloads: Bool?

    enum CodingKeys: String, CodingKey {
        case autoTray = "auto_tray"
        case autoMirrorDownloads = "auto_mirror_downloads"
    }
}

struct ShelfManifest: Codable {
    var items: [ShelfItem]
    var settings: ShelfSettings?
    var activeConversationId: String?

    enum CodingKeys: String, CodingKey {
        case items
        case settings
        case activeConversationId = "active_conversation_id"
    }
}

struct TaskGroup {
    let conversationId: String
    let title: String
    let count: Int
    let latestAt: String
}

// MARK: - Antigravity Dark Theme Palette

enum AgyTheme {
    static let surfaceBg = NSColor(calibratedRed: 0.082, green: 0.082, blue: 0.090, alpha: 0.96)      // #151517 (matches Overview card)
    static let pillBg = NSColor(calibratedRed: 0.086, green: 0.086, blue: 0.094, alpha: 0.96)         // #161618
    static let border = NSColor(calibratedWhite: 1.0, alpha: 0.09)
    static let divider = NSColor(calibratedWhite: 1.0, alpha: 0.07)
    static let rowHover = NSColor(calibratedWhite: 1.0, alpha: 0.06)
    static let rowLatest = NSColor(calibratedWhite: 1.0, alpha: 0.035)
    static let textPrimary = NSColor(calibratedRed: 0.910, green: 0.910, blue: 0.925, alpha: 1.0)     // #E8E8EC
    static let textSecondary = NSColor(calibratedRed: 0.545, green: 0.545, blue: 0.580, alpha: 1.0)   // #8B8B94
    static let textTertiary = NSColor(calibratedRed: 0.420, green: 0.420, blue: 0.460, alpha: 1.0)    // #6B6B75
    static let iconNormal = NSColor(calibratedWhite: 1.0, alpha: 0.48)
    static let iconHover = NSColor(calibratedWhite: 1.0, alpha: 0.90)
    static let success = NSColor(calibratedRed: 0.34, green: 0.80, blue: 0.58, alpha: 1.0)
    static let danger = NSColor(calibratedRed: 0.93, green: 0.42, blue: 0.42, alpha: 1.0)
}

// MARK: - Helpers

func formatByteCount(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
}

func formatRelativeTime(_ isoString: String) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var date = formatter.date(from: isoString)
    if date == nil {
        let basic = ISO8601DateFormatter()
        date = basic.date(from: isoString)
    }
    guard let parsed = date else { return "" }
    let diff = Int(Date().timeIntervalSince(parsed))
    if diff < 45 { return "刚刚" }
    if diff < 3600 { return "\(max(1, diff / 60))分钟前" }
    if diff < 86400 { return "\(diff / 3600)小时前" }
    let df = DateFormatter()
    df.dateFormat = "MM-dd HH:mm"
    return df.string(from: parsed)
}

func fileExtensionBadge(_ filename: String) -> String {
    let ext = URL(fileURLWithPath: filename).pathExtension.uppercased()
    return ext.isEmpty ? "FILE" : String(ext.prefix(6))
}

func copyFileToPasteboard(_ url: URL) -> Bool {
    guard FileManager.default.fileExists(atPath: url.path) else { return false }
    let pb = NSPasteboard.general
    pb.clearContents()
    return pb.writeObjects([url as NSURL])
}

func saveCopyToDownloads(_ sourceURL: URL) -> URL? {
    guard FileManager.default.fileExists(atPath: sourceURL.path) else { return nil }
    guard let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
        return nil
    }
    let ext = sourceURL.pathExtension
    let base = sourceURL.deletingPathExtension().lastPathComponent
    var target = downloadsDir.appendingPathComponent(sourceURL.lastPathComponent)
    var index = 1
    while FileManager.default.fileExists(atPath: target.path) {
        let candidate = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
        target = downloadsDir.appendingPathComponent(candidate)
        index += 1
    }
    do {
        try FileManager.default.copyItem(at: sourceURL, to: target)
        return target
    } catch {
        return nil
    }
}

func makeSymbolImage(_ symbolName: String, pointSize: CGFloat = 11.5, weight: NSFont.Weight = .regular) -> NSImage? {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
    img?.isTemplate = true
    return img
}

func renderMinimalDragPreview(filename: String) -> NSImage {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
        .foregroundColor: AgyTheme.textPrimary
    ]
    let measured = (filename as NSString).size(withAttributes: attrs).width
    let width = min(230, max(110, measured + 28))
    let height: CGFloat = 30
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()

    let rect = NSRect(x: 0.5, y: 0.5, width: width - 1, height: height - 1)
    let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
    AgyTheme.surfaceBg.setFill()
    path.fill()
    NSColor(calibratedWhite: 1.0, alpha: 0.18).setStroke()
    path.lineWidth = 1
    path.stroke()

    let pStyle = NSMutableParagraphStyle()
    pStyle.lineBreakMode = .byTruncatingMiddle
    var drawAttrs = attrs
    drawAttrs[.paragraphStyle] = pStyle
    (filename as NSString).draw(in: NSRect(x: 12, y: 7, width: width - 24, height: 16), withAttributes: drawAttrs)

    image.unlockFocus()
    return image
}

// MARK: - Minimal Monochrome Hover Icon Button

final class SubtleIconButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    init(symbolName: String, pointSize: CGFloat = 11.0, tooltip: String, target: AnyObject?, action: Selector?) {
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        isBordered = false
        bezelStyle = .regularSquare
        image = makeSymbolImage(symbolName, pointSize: pointSize, weight: .medium)
        imagePosition = .imageOnly
        contentTintColor = AgyTheme.iconNormal
        toolTip = tooltip
        self.target = target
        self.action = action
        wantsLayer = true
        layer?.cornerRadius = 5
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        contentTintColor = AgyTheme.iconHover
        layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.08).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        contentTintColor = AgyTheme.iconNormal
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

// MARK: - Non-Activating Floating Panel

final class FloatingShelfPanel: NSPanel {
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

// MARK: - Window Drag Handle View

final class WindowDragHeaderView: NSView {
    private var initialMouseScreenPoint: NSPoint = .zero
    private var initialWindowOrigin: NSPoint = .zero
    var onSingleClick: (() -> Void)?
    private var didMove = false

    override func mouseDown(with event: NSEvent) {
        didMove = false
        initialMouseScreenPoint = NSEvent.mouseLocation
        initialWindowOrigin = window?.frame.origin ?? .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let win = window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - initialMouseScreenPoint.x
        let dy = current.y - initialMouseScreenPoint.y
        if hypot(dx, dy) > 2.5 {
            didMove = true
        }
        win.setFrameOrigin(NSPoint(x: initialWindowOrigin.x + dx, y: initialWindowOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if !didMove {
            onSingleClick?()
        }
    }
}

// MARK: - Flipped Clip Container

final class FlippedView: NSView {
    override var isFlipped: Bool { return true }
}

// MARK: - Native Draggable File Row (Pure Minimalist Typography)

protocol FileRowActionDelegate: AnyObject {
    func rowDidRequestPinToggle(_ item: ShelfItem)
    func rowDidRequestRemove(_ item: ShelfItem)
}

final class DraggableFileRowView: NSView, NSDraggingSource {
    let item: ShelfItem
    weak var actionDelegate: FileRowActionDelegate?

    private var trackingArea: NSTrackingArea?
    private var isHovered = false
    private var isHighlightedNew = false
    private var mouseDownPoint: NSPoint?
    private var mouseDownEvent: NSEvent?
    private var didStartDrag = false

    private let nameLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private var copyBtn: SubtleIconButton!
    private var finderBtn: SubtleIconButton!
    private var defaultMetaText = ""
    private var feedbackTimer: Timer?
    private let fileExists: Bool

    init(item: ShelfItem, highlightNew: Bool, width: CGFloat) {
        self.item = item
        self.isHighlightedNew = highlightNew
        self.fileExists = FileManager.default.fileExists(atPath: item.storedPath)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 42))
        wantsLayer = true
        layer?.cornerRadius = 7
        setupUI()
        updateVisualState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func setupUI() {
        let pinPrefix = (item.pinned == true) ? "• " : ""
        nameLabel.stringValue = pinPrefix + item.filename
        nameLabel.font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        nameLabel.textColor = fileExists ? AgyTheme.textPrimary : AgyTheme.textTertiary
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.frame = NSRect(x: 10, y: 21, width: bounds.width - 20, height: 16)
        nameLabel.toolTip = item.filename
        addSubview(nameLabel)

        let ext = fileExtensionBadge(item.filename)
        let sizeStr = formatByteCount(item.sizeBytes)
        let timeStr = formatRelativeTime(item.createdAt)
        defaultMetaText = fileExists
            ? ([ext, sizeStr, timeStr].filter { !$0.isEmpty }.joined(separator: " · "))
            : "文件已移动或缺失"
        metaLabel.stringValue = defaultMetaText
        metaLabel.font = NSFont.systemFont(ofSize: 10.2, weight: .regular)
        metaLabel.textColor = fileExists ? AgyTheme.textSecondary : AgyTheme.danger
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.frame = NSRect(x: 10, y: 6, width: bounds.width - 20, height: 14)
        addSubview(metaLabel)

        // Hover-only subtle SF Symbol buttons
        copyBtn = SubtleIconButton(
            symbolName: "doc.on.doc",
            pointSize: 10.5,
            tooltip: "复制文件（⌘V 粘贴到微信/飞书/访达）",
            target: self,
            action: #selector(handleCopyClicked)
        )
        copyBtn.frame = NSRect(x: bounds.width - 52, y: 10, width: 22, height: 22)
        copyBtn.isHidden = true
        copyBtn.isEnabled = fileExists
        addSubview(copyBtn)

        finderBtn = SubtleIconButton(
            symbolName: "folder",
            pointSize: 10.5,
            tooltip: "在访达中显示",
            target: self,
            action: #selector(handleFinderClicked)
        )
        finderBtn.frame = NSRect(x: bounds.width - 27, y: 10, width: 22, height: 22)
        finderBtn.isHidden = true
        finderBtn.isEnabled = fileExists
        addSubview(finderBtn)

        // Right-click menu
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开", action: #selector(handleOpenFile), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let copyItem = NSMenuItem(title: "复制文件", action: #selector(handleCopyClicked), keyEquivalent: "")
        copyItem.target = self
        menu.addItem(copyItem)

        let finderItem = NSMenuItem(title: "在访达中显示", action: #selector(handleFinderClicked), keyEquivalent: "")
        finderItem.target = self
        menu.addItem(finderItem)

        let dlItem = NSMenuItem(title: "另存到“下载”", action: #selector(handleSaveDownloads), keyEquivalent: "")
        dlItem.target = self
        menu.addItem(dlItem)

        menu.addItem(NSMenuItem.separator())

        let pinTitle = (item.pinned == true) ? "取消置顶" : "置顶"
        let pinItem = NSMenuItem(title: pinTitle, action: #selector(handleTogglePin), keyEquivalent: "")
        pinItem.target = self
        menu.addItem(pinItem)

        let removeItem = NSMenuItem(title: "移除", action: #selector(handleRemove), keyEquivalent: "")
        removeItem.target = self
        menu.addItem(removeItem)

        self.menu = menu
    }

    private func updateVisualState() {
        if isHovered {
            layer?.backgroundColor = AgyTheme.rowHover.cgColor
            copyBtn.isHidden = !fileExists
            finderBtn.isHidden = !fileExists
            let textW = bounds.width - (fileExists ? 66 : 20)
            nameLabel.frame.size.width = textW
            metaLabel.frame.size.width = textW
        } else {
            layer?.backgroundColor = isHighlightedNew ? AgyTheme.rowLatest.cgColor : NSColor.clear.cgColor
            copyBtn.isHidden = true
            finderBtn.isHidden = true
            let textW = bounds.width - 20
            nameLabel.frame.size.width = textW
            metaLabel.frame.size.width = textW
        }
    }

    func flashFeedback(_ message: String, color: NSColor = AgyTheme.success) {
        feedbackTimer?.invalidate()
        metaLabel.stringValue = message
        metaLabel.textColor = color
        feedbackTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.metaLabel.stringValue = self.defaultMetaText
            self.metaLabel.textColor = self.fileExists ? AgyTheme.textSecondary : AgyTheme.danger
        }
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateVisualState()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateVisualState()
    }

    override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        if (!copyBtn.isHidden && copyBtn.frame.contains(localPoint))
            || (!finderBtn.isHidden && finderBtn.frame.contains(localPoint)) {
            super.mouseDown(with: event)
            return
        }
        mouseDownPoint = localPoint
        mouseDownEvent = event
        didStartDrag = false

        if event.clickCount == 2 {
            handleOpenFile()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let startPt = mouseDownPoint else { return }
        let currentPt = convert(event.locationInWindow, from: nil)
        guard hypot(currentPt.x - startPt.x, currentPt.y - startPt.y) >= 3.0 else { return }

        let fileURL = URL(fileURLWithPath: item.storedPath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            flashFeedback("文件不存在", color: AgyTheme.danger)
            return
        }

        didStartDrag = true
        let draggingItem = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let preview = renderMinimalDragPreview(filename: item.filename)
        let dragRect = NSRect(
            x: currentPt.x - preview.size.width * 0.25,
            y: currentPt.y - preview.size.height * 0.5,
            width: preview.size.width,
            height: preview.size.height
        )
        draggingItem.setDraggingFrame(dragRect, contents: preview)
        beginDraggingSession(with: [draggingItem], event: mouseDownEvent ?? event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        mouseDownEvent = nil
        didStartDrag = false
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return [.copy, .generic]
    }

    @objc private func handleOpenFile() {
        let url = URL(fileURLWithPath: item.storedPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            flashFeedback("文件不存在", color: AgyTheme.danger)
        }
    }

    @objc private func handleCopyClicked() {
        let url = URL(fileURLWithPath: item.storedPath)
        if copyFileToPasteboard(url) {
            flashFeedback("已复制 · ⌘V 粘贴")
        } else {
            flashFeedback("复制失败", color: AgyTheme.danger)
        }
    }

    @objc private func handleFinderClicked() {
        let url = URL(fileURLWithPath: item.storedPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            flashFeedback("文件不存在", color: AgyTheme.danger)
        }
    }

    @objc private func handleSaveDownloads() {
        let url = URL(fileURLWithPath: item.storedPath)
        if saveCopyToDownloads(url) != nil {
            flashFeedback("已存至下载")
        } else {
            flashFeedback("保存失败", color: AgyTheme.danger)
        }
    }

    @objc private func handleTogglePin() {
        actionDelegate?.rowDidRequestPinToggle(item)
    }

    @objc private func handleRemove() {
        actionDelegate?.rowDidRequestRemove(item)
    }
}

// MARK: - App Delegate

final class OutputShelfAppDelegate: NSObject, NSApplicationDelegate, FileRowActionDelegate {
    let dataDir: URL
    var startCollapsed: Bool

    private var panel: FloatingShelfPanel!
    private var containerView: NSVisualEffectView!
    private var tintOverlay: NSView!
    private var manifest: ShelfManifest = ShelfManifest(items: [], settings: nil, activeConversationId: nil)
    private var lastManifestMTime: Date?
    private var lastItemIds: Set<String> = []
    private var newestHighlightId: String?
    private var isCollapsed: Bool = false

    private var signalSource: DispatchSourceSignal?
    private var pollTimer: Timer?

    private let expandedWidth: CGFloat = 266
    private let collapsedWidth: CGFloat = 104
    private let collapsedHeight: CGFloat = 30

    init(dataDir: URL, startCollapsed: Bool) {
        self.dataDir = dataDir
        self.startCollapsed = startCollapsed
        self.isCollapsed = startCollapsed
    }

    private var manifestURL: URL {
        dataDir.appendingPathComponent("manifest.json")
    }

    private var pidURL: URL {
        dataDir.appendingPathComponent("tray.pid")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        writePidFile()
        setupSignalHandler()
        setupPanel()
        reloadManifest(autoExpandOnNew: false)
        startPolling()
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: pidURL)
    }

    private func writePidFile() {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try? "\(getpid())".write(to: pidURL, atomically: true, encoding: .utf8)
    }

    private func setupSignalHandler() {
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { [weak self] in
            self?.handleExternalWake()
        }
        source.resume()
        signalSource = source
    }

    private func handleExternalWake() {
        isCollapsed = false
        reloadManifest(autoExpandOnNew: true, forceReload: true)
        panel.orderFrontRegardless()
    }

    private func startPolling() {
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            self?.reloadManifest(autoExpandOnNew: true)
        }
    }

    private func setupPanel() {
        let initialSize = isCollapsed
            ? NSSize(width: collapsedWidth, height: collapsedHeight)
            : NSSize(width: expandedWidth, height: 160)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screenFrame.maxX - initialSize.width - 16,
            y: screenFrame.maxY - initialSize.height - 46
        )

        panel = FloatingShelfPanel(
            contentRect: NSRect(origin: origin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false

        containerView = NSVisualEffectView(frame: NSRect(origin: .zero, size: initialSize))
        containerView.appearance = NSAppearance(named: .darkAqua)
        containerView.material = .hudWindow
        containerView.blendingMode = .behindWindow
        containerView.state = .active
        containerView.wantsLayer = true
        containerView.layer?.cornerRadius = 11
        containerView.layer?.masksToBounds = true
        containerView.layer?.borderWidth = 1.0
        containerView.layer?.borderColor = AgyTheme.border.cgColor
        containerView.autoresizingMask = [.width, .height]

        tintOverlay = NSView(frame: NSRect(origin: .zero, size: initialSize))
        tintOverlay.wantsLayer = true
        tintOverlay.layer?.backgroundColor = AgyTheme.surfaceBg.cgColor
        tintOverlay.autoresizingMask = [.width, .height]
        containerView.addSubview(tintOverlay)

        panel.contentView = containerView
        panel.orderFrontRegardless()
    }

    private func reloadManifest(autoExpandOnNew: Bool, forceReload: Bool = false) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: manifestURL.path)
        let mtime = attrs?[.modificationDate] as? Date
        if !forceReload, let mtime = mtime, mtime == lastManifestMTime {
            return
        }
        lastManifestMTime = mtime

        if let data = try? Data(contentsOf: manifestURL),
           let decoded = try? JSONDecoder().decode(ShelfManifest.self, from: data) {
            let newIds = Set(decoded.items.map { $0.id })
            let added = newIds.subtracting(lastItemIds)
            if !lastItemIds.isEmpty, !added.isEmpty {
                newestHighlightId = decoded.items.first(where: { added.contains($0.id) })?.id
                if autoExpandOnNew {
                    isCollapsed = false
                    panel.orderFrontRegardless()
                }
            }
            lastItemIds = newIds
            manifest = decoded
        } else {
            manifest = ShelfManifest(items: [], settings: nil, activeConversationId: nil)
        }
        rebuildUI()
    }

    private func saveManifestToDisk() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(manifest) else { return }
        let tmp = dataDir.appendingPathComponent("manifest.json.tmp")
        do {
            try data.write(to: tmp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(manifestURL, withItemAt: tmp)
            let attrs = try? FileManager.default.attributesOfItem(atPath: manifestURL.path)
            lastManifestMTime = attrs?[.modificationDate] as? Date
        } catch {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private func taskGroups() -> [TaskGroup] {
        var map: [String: (title: String, count: Int, latest: String)] = [:]
        for item in manifest.items {
            let cid = (item.conversationId?.isEmpty == false) ? item.conversationId! : "_default"
            let title = (item.taskTitle?.isEmpty == false)
                ? item.taskTitle!
                : (cid == "_default" ? "默认交付物" : String(cid.prefix(8)))
            if let existing = map[cid] {
                let latest = max(existing.latest, item.createdAt)
                let chosenTitle = (item.createdAt >= existing.latest && !(item.taskTitle ?? "").isEmpty) ? title : existing.title
                map[cid] = (chosenTitle, existing.count + 1, latest)
            } else {
                map[cid] = (title, 1, item.createdAt)
            }
        }
        return map.map { TaskGroup(conversationId: $0.key, title: $0.value.title, count: $0.value.count, latestAt: $0.value.latest) }
            .sorted { $0.latestAt > $1.latestAt }
    }

    private func activeFilteredItems() -> [ShelfItem] {
        let activeId = manifest.activeConversationId
        let filtered: [ShelfItem]
        if let activeId = activeId, !activeId.isEmpty, activeId != "all" {
            let scoped = manifest.items.filter {
                let itemCid = ($0.conversationId?.isEmpty == false) ? $0.conversationId! : "_default"
                return itemCid == activeId
            }
            filtered = scoped
        } else {
            filtered = manifest.items
        }
        return filtered.sorted { a, b in
            let pa = a.pinned ?? false
            let pb = b.pinned ?? false
            if pa != pb { return pa && !pb }
            return a.createdAt > b.createdAt
        }
    }

    private func currentHeaderTitle(groups: [TaskGroup]) -> String {
        let activeId = manifest.activeConversationId
        if activeId == "all" {
            return "全部交付物"
        }
        if let activeId = activeId, !activeId.isEmpty {
            if let matched = groups.first(where: { $0.conversationId == activeId }) {
                return matched.title
            }
        }
        if let first = groups.first, groups.count == 1 {
            return first.title
        }
        return "交付物"
    }

    private func resizePanelKeepingTopRight(width: CGFloat, height: CGFloat) {
        let oldFrame = panel.frame
        let topRightX = oldFrame.maxX
        let topRightY = oldFrame.maxY
        var newX = topRightX - width
        var newY = topRightY - height

        if let screenFrame = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            newX = max(screenFrame.minX + 8, min(newX, screenFrame.maxX - width - 8))
            newY = max(screenFrame.minY + 8, min(newY, screenFrame.maxY - height - 8))
        }
        panel.setFrame(NSRect(x: newX, y: newY, width: width, height: height), display: true, animate: false)
    }

    private func rebuildUI() {
        tintOverlay.subviews.forEach { $0.removeFromSuperview() }
        let groups = taskGroups()
        let items = activeFilteredItems()

        if isCollapsed {
            containerView.layer?.cornerRadius = collapsedHeight / 2
            tintOverlay.layer?.backgroundColor = AgyTheme.pillBg.cgColor
            resizePanelKeepingTopRight(width: collapsedWidth, height: collapsedHeight)

            let pill = WindowDragHeaderView(frame: NSRect(x: 0, y: 0, width: collapsedWidth, height: collapsedHeight))
            pill.onSingleClick = { [weak self] in
                self?.isCollapsed = false
                self?.rebuildUI()
            }

            let label = NSTextField(labelWithString: "交付物  \(items.count)")
            label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
            label.textColor = AgyTheme.textPrimary
            label.alignment = .center
            label.frame = NSRect(x: 8, y: 7, width: collapsedWidth - 16, height: 16)
            pill.addSubview(label)

            tintOverlay.addSubview(pill)
            return
        }

        containerView.layer?.cornerRadius = 11
        tintOverlay.layer?.backgroundColor = AgyTheme.surfaceBg.cgColor

        let headerH: CGFloat = 34
        let rowH: CGFloat = 42
        let rowGap: CGFloat = 3
        let padV: CGFloat = 6

        let visibleRows = max(1, min(items.count, 5))
        let listAreaH: CGFloat = items.isEmpty
            ? 56
            : CGFloat(visibleRows) * rowH + CGFloat(max(0, visibleRows - 1)) * rowGap + padV * 2
        let totalH = headerH + listAreaH

        resizePanelKeepingTopRight(width: expandedWidth, height: totalH)

        // Header Bar (drag empty space to move window)
        let header = WindowDragHeaderView(frame: NSRect(x: 0, y: totalH - headerH, width: expandedWidth, height: headerH))

        // Task Switcher Button on Left
        let titleText = currentHeaderTitle(groups: groups)
        let taskBtn = NSButton(frame: NSRect(x: 10, y: 6, width: expandedWidth - 68, height: 22))
        taskBtn.isBordered = false
        taskBtn.alignment = .left
        taskBtn.target = self
        taskBtn.action = #selector(handleTaskMenuClicked(_:))
        taskBtn.toolTip = "切换对话 / 任务交付物"

        let attrTitle = NSMutableAttributedString(
            string: titleText,
            attributes: [
                .font: NSFont.systemFont(ofSize: 12.0, weight: .semibold),
                .foregroundColor: AgyTheme.textPrimary
            ]
        )
        attrTitle.append(NSAttributedString(
            string: "  \(items.count)",
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular),
                .foregroundColor: AgyTheme.textSecondary
            ]
        ))
        if groups.count > 1 || manifest.activeConversationId != nil {
            attrTitle.append(NSAttributedString(
                string: " ▾",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.0, weight: .regular),
                    .foregroundColor: AgyTheme.textTertiary
                ]
            ))
        }
        taskBtn.attributedTitle = attrTitle
        header.addSubview(taskBtn)

        // Minimal monochrome collapse & close icons
        let minBtn = SubtleIconButton(
            symbolName: "minus",
            pointSize: 10.0,
            tooltip: "收起",
            target: self,
            action: #selector(handleCollapse)
        )
        minBtn.frame = NSRect(x: expandedWidth - 52, y: 6, width: 22, height: 22)
        header.addSubview(minBtn)

        let closeBtn = SubtleIconButton(
            symbolName: "xmark",
            pointSize: 10.0,
            tooltip: "关闭",
            target: self,
            action: #selector(handleClose)
        )
        closeBtn.frame = NSRect(x: expandedWidth - 28, y: 6, width: 22, height: 22)
        header.addSubview(closeBtn)

        // Subtle 1px divider
        let divider = NSView(frame: NSRect(x: 0, y: totalH - headerH, width: expandedWidth, height: 1))
        divider.wantsLayer = true
        divider.layer?.backgroundColor = AgyTheme.divider.cgColor
        tintOverlay.addSubview(divider)
        tintOverlay.addSubview(header)

        // Scrollable File List
        let scrollRect = NSRect(x: 6, y: 0, width: expandedWidth - 12, height: listAreaH)
        let scrollView = NSScrollView(frame: scrollRect)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = items.count > 5
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let contentW = scrollRect.width
        let docH: CGFloat = items.isEmpty
            ? listAreaH
            : CGFloat(items.count) * rowH + CGFloat(max(0, items.count - 1)) * rowGap + padV * 2

        let docView = FlippedView(frame: NSRect(x: 0, y: 0, width: contentW, height: max(docH, listAreaH)))

        if items.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "当前任务暂无交付物")
            emptyLabel.font = NSFont.systemFont(ofSize: 11.5)
            emptyLabel.textColor = AgyTheme.textTertiary
            emptyLabel.alignment = .center
            emptyLabel.frame = NSRect(x: 10, y: (listAreaH - 16) / 2, width: contentW - 20, height: 16)
            docView.addSubview(emptyLabel)
        } else {
            var y: CGFloat = padV
            for item in items {
                let row = DraggableFileRowView(
                    item: item,
                    highlightNew: item.id == newestHighlightId,
                    width: contentW
                )
                row.frame.origin = NSPoint(x: 0, y: y)
                row.actionDelegate = self
                docView.addSubview(row)
                y += rowH + rowGap
            }
        }

        scrollView.documentView = docView
        tintOverlay.addSubview(scrollView)
    }

    @objc private func handleTaskMenuClicked(_ sender: NSButton) {
        let groups = taskGroups()
        let menu = NSMenu()
        let activeId = manifest.activeConversationId

        for group in groups {
            let mItem = NSMenuItem(
                title: "\(group.title) (\(group.count))",
                action: #selector(handleSelectTask(_:)),
                keyEquivalent: ""
            )
            mItem.target = self
            mItem.representedObject = group.conversationId
            if activeId == group.conversationId || (activeId == nil && groups.count == 1) {
                mItem.state = .on
            }
            menu.addItem(mItem)
        }

        if !groups.isEmpty {
            menu.addItem(NSMenuItem.separator())
        }

        let allItem = NSMenuItem(
            title: "全部交付物 (\(manifest.items.count))",
            action: #selector(handleSelectTask(_:)),
            keyEquivalent: ""
        )
        allItem.target = self
        allItem.representedObject = "all"
        if activeId == "all" || (activeId == nil && groups.count > 1) {
            allItem.state = .on
        }
        menu.addItem(allItem)

        menu.addItem(NSMenuItem.separator())
        let folderItem = NSMenuItem(title: "在访达中打开总目录", action: #selector(handleOpenFolder), keyEquivalent: "")
        folderItem.target = self
        menu.addItem(folderItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func handleSelectTask(_ sender: NSMenuItem) {
        guard let targetId = sender.representedObject as? String else { return }
        manifest.activeConversationId = targetId
        newestHighlightId = nil
        saveManifestToDisk()
        rebuildUI()
    }

    @objc private func handleOpenFolder() {
        let filesDir = dataDir.appendingPathComponent("files")
        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(filesDir)
    }

    @objc private func handleCollapse() {
        isCollapsed = true
        rebuildUI()
    }

    @objc private func handleClose() {
        NSApp.terminate(nil)
    }

    // MARK: - FileRowActionDelegate

    func rowDidRequestPinToggle(_ item: ShelfItem) {
        if let idx = manifest.items.firstIndex(where: { $0.id == item.id }) {
            let current = manifest.items[idx].pinned ?? false
            manifest.items[idx].pinned = !current
            saveManifestToDisk()
            rebuildUI()
        }
    }

    func rowDidRequestRemove(_ item: ShelfItem) {
        manifest.items.removeAll { $0.id == item.id }
        let parentDir = URL(fileURLWithPath: item.storedPath).deletingLastPathComponent()
        let filesRoot = dataDir.appendingPathComponent("files").standardizedFileURL.path
        if parentDir.standardizedFileURL.path.hasPrefix(filesRoot + "/") {
            try? FileManager.default.removeItem(at: parentDir)
        }
        saveManifestToDisk()
        rebuildUI()
    }
}

// MARK: - Entry Point

func parseArguments() -> (dataDir: URL, collapsed: Bool) {
    var dataDirPath = NSHomeDirectory() + "/.gemini/antigravity/plugin_data/output-shelf"
    var collapsed = false
    let args = CommandLine.arguments
    var i = 1
    while i < args.count {
        if args[i] == "--data-dir", i + 1 < args.count {
            dataDirPath = args[i + 1]
            i += 2
        } else if args[i].hasPrefix("--data-dir=") {
            dataDirPath = String(args[i].dropFirst("--data-dir=".count))
            i += 1
        } else if args[i] == "--collapsed" {
            collapsed = true
            i += 1
        } else {
            i += 1
        }
    }
    return (URL(fileURLWithPath: dataDirPath), collapsed)
}

func wakeExistingInstanceIfRunning(dataDir: URL) -> Bool {
    let pidURL = dataDir.appendingPathComponent("tray.pid")
    guard let pidStr = try? String(contentsOf: pidURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
          let pid = Int32(pidStr),
          pid > 1 else {
        return false
    }
    if kill(pid, 0) == 0 {
        kill(pid, SIGUSR1)
        return true
    }
    return false
}

let config = parseArguments()
if wakeExistingInstanceIfRunning(dataDir: config.dataDir) {
    exit(0)
}

let app = NSApplication.shared
let delegate = OutputShelfAppDelegate(dataDir: config.dataDir, startCollapsed: config.collapsed)
app.delegate = delegate
app.run()
