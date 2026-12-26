import Foundation
import LoomCore
import LoomNavigation
import LoomUI
import PlatformServices

final class PortableAuxiliaryWindow: PortableWindow, PlatformAuxiliaryWindow {
    private let kind: PlatformAuxiliaryWindowKind
    private var dragging: LoomEventMonitor?
    var maximumContentSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    var isFloating = false
    weak var owner: PlatformWindow?
    var onClose: (() -> Void)?
    var onEscape: (() -> Void)?
    var onFrameChange: (() -> Void)?
    var onResizeEnd: (() -> Void)?

    init(_ kind: PlatformAuxiliaryWindowKind, contentRect: CGRect, title: String) {
        self.kind = kind
        super.init(size: contentRect.size)
        origin = contentRect.origin
        self.title = title
        _canBecomeKey = kind != .media && kind != .effect
        ignoresMouseEvents = kind == .effect
        (isVisible, isKeyWindow) = (false, false)
        closeInterceptor = { [weak self] in
            guard let self, kind != .media, let onClose else { return false }
            onClose()
            return true
        }
        set(.Escape, nil, with: self) { [weak self] _ in
            guard let onEscape = self?.onEscape else { return .rejected }
            onEscape()
            return .invoked
        }
    }

    var content: PlatformHost? {
        get { contentHost }
        set {
            root.subviews.forEach { $0.removeFromSuperview() }
            (newValue as? LoomHostView).map(fill)
        }
    }

    var minimumContentSize: CGSize {
        get { minSize }
        set { minSize = newValue }
    }

    func frameRect(forContentRect rect: CGRect) -> CGRect { rect }
    func contentRect(forFrameRect rect: CGRect) -> CGRect { rect }

    func setFrame(_ frame: CGRect) {
        guard frame != self.frame else { return }
        setFrame(frame, display: true)
        onFrameChange?()
    }

    override func setFrameOrigin(_ origin: CGPoint) { setFrame(CGRect(origin: origin, size: frame.size)) }
    func show(makingKey: Bool) { makingKey && canBecomeKey ? makeKeyAndOrderFront(nil) : orderFront(nil) }
    func hide() { orderOut(nil) }

    override func shownChanged(_ isShown: Bool) {
        super.shownChanged(isShown)
        if !isShown, kind == .media { onClose?() }
    }

    func drag(with event: PlatformInputEvent) {
        let start = LoomView.input.pointer, corner = frame.origin
        dragging = LoomView.input.monitor([.primaryDragged, .primaryUp]) { [weak self] event in
            guard let self else { return false }
            let pointer = LoomView.input.pointer
            setFrameOrigin(CGPoint(x: corner.x + pointer.x - start.x, y: corner.y + pointer.y - start.y))
            if event.eventKind == .primaryUp { dragging = nil }
            return event.eventKind == .primaryDragged
        }
    }
}
