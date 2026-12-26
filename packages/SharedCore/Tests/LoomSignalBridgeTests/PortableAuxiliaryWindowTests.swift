#if !os(macOS)
import Foundation
import LoomNavigation
import LoomUI
import PlatformServices
@testable import LoomSignalBridge
import XCTest

final class PortableAuxiliaryWindowTests: XCTestCase {
    private final class Presenter: LoomWindowPresenter {
        var shown: [ObjectIdentifier: CGRect] = [:]
        func present(_ window: LoomPresentedWindow) { shown[ObjectIdentifier(window)] = window.frame }
        func withdraw(_ window: LoomPresentedWindow) { shown[ObjectIdentifier(window)] = nil }
        func place(_ window: LoomPresentedWindow, _ frame: CGRect) { if shown[ObjectIdentifier(window)] != nil { shown[ObjectIdentifier(window)] = frame } }
        func setFullScreen(_ window: LoomPresentedWindow, _ full: Bool) {}
        func setTitle(_ window: LoomPresentedWindow, _ title: String) {}
    }

    private let presenter = Presenter()
    private let frame = CGRect(x: 40, y: 60, width: 250, height: 140)

    override func setUp() {
        PortableHosts.installBridge()
        LoomPresentedWindow.presenter = presenter
    }

    override func tearDown() { LoomPresentedWindow.presenter = nil }

    private func make(_ kind: PlatformAuxiliaryWindowKind) throws -> PlatformAuxiliaryWindow {
        try XCTUnwrap(Platform.current.application.makeAuxiliaryWindow(kind, contentRect: frame, title: "Film"))
    }

    func testTheSmallWindowOfAFilmFloatsWithItsContentAndMoves() throws {
        let window = try make(.media), film = LoomHostView(frame: .zero)
        XCTAssertFalse(window.isVisible || window.canBecomeKey)
        window.content = film
        XCTAssertEqual(film.frame, CGRect(origin: .zero, size: frame.size))
        XCTAssertTrue(film.window === window)
        window.show(makingKey: true)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        XCTAssertEqual(presenter.shown.values.map { $0 }, [frame])
        var changes = 0
        window.onFrameChange = { changes += 1 }
        let wider = CGRect(x: 10, y: 20, width: 300, height: 168)
        window.setFrame(wider)
        window.setFrame(wider)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(film.frame.size, wider.size)
        (window as? LoomViewWindow)?.setFrameOrigin(CGPoint(x: 90, y: 80))
        XCTAssertEqual(presenter.shown.values.map { $0 }, [CGRect(x: 90, y: 80, width: 300, height: 168)])
        XCTAssertEqual(changes, 2)
        window.content = nil
        XCTAssertNil(film.superview)
    }

    func testTheSmallWindowOfAFilmSaysOnceThatItIsGone() throws {
        for leave in [{ $0.hide() }, { $0.close() }] as [(PlatformAuxiliaryWindow) -> Void] {
            let window = try make(.media)
            var closed = 0
            window.onClose = { [weak window] in
                window?.onClose = nil
                closed += 1
            }
            window.show(makingKey: false)
            XCTAssertEqual(closed, 0)
            leave(window)
            leave(window)
            XCTAssertEqual(closed, 1)
            XCTAssertFalse(window.isVisible)
            XCTAssertTrue(presenter.shown.isEmpty)
        }
    }

    func testADialogTakesTheKeysAndItsOwnerDecidesHowItCloses() throws {
        let window = try make(.dialog)
        var asked = 0
        window.onClose = { asked += 1 }
        window.show(makingKey: true)
        XCTAssertTrue(window.isKeyWindow)
        window.close()
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(asked, 1)
        window.onClose = nil
        window.close()
        XCTAssertFalse(window.isVisible)
    }

    func testAnEffectLetsThePointerThrough() throws {
        let window = try make(.effect) as? LoomPresentedWindow
        XCTAssertEqual(window?.ignoresMouseEvents, true)
        XCTAssertEqual(window?.canBecomeKey, false)
    }
}
#endif
