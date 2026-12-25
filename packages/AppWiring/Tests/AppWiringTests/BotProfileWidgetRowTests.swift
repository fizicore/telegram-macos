import AppWiring
import ChatModeTypes
import Foundation
import HostedRows
import HTMLBubbles
import InputDataUI
import LockdownMode
import LoomCore
import PeerInfoUI
import PlatformServices
import Postbox
import SwiftSignalKit
import TelegramCore
import WidgetSandbox
import XCTest

final class BotProfileWidgetRowTests: WiringTestCase {
    private typealias Answer = Result<WidgetRequestAnswer, WidgetRequestFailure>
    private static let query: UInt32 = 0x85748074
    private let bot = TelegramUser(id: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(777)), accessHash: .personal(7), firstName: "Weather", lastName: nil, username: "weatherbot", phone: nil, photo: [], botInfo: BotUserInfo(flags: [], inlinePlaceholder: nil), restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    private let openWallet = HTMLWidgetWallet.openProfile, lockdown = LockdownMode.isEnabled, rule = LockdownMode.rule(for: .miniApps)
    private var opened: [PeerId] = []

    override func setUp() {
        super.setUp()
        LockdownMode.isEnabled = false
    }

    override func tearDown() {
        OfflineAccount.answers = [:]
        HTMLWidgetWallet.openProfile = openWallet
        LockdownMode.setRule(rule, for: .miniApps)
        LockdownMode.isEnabled = lockdown
        super.tearDown()
    }

    private func row() throws -> HostedRowItem {
        AppHooks.installProfile(WiredAccount.self)
        let payload = try XCTUnwrap(TelegramMediaWidget(html: "<p>Sunny</p>", width: 0, height: 0)).payload
        let widget = BotProfileWidget(canQuery: true, backgroundQuery: false, payload: payload, publicData: nil, publicDataHash: nil, chatData: nil)
        return try XCTUnwrap(PeerInfoUIHooks.shared.makeBotProfileWidgetRow(CGSize(width: 520, height: 640), "widget", account(), bot, widget) { [unowned self] peerId, _, _, _ in opened.append(peerId) })
    }

    private func state(of row: HostedRowItem) throws -> HTMLBubbleState { try XCTUnwrap(row as? any HTMLTwidgetRow).htmlTwidgetState }

    private func answer(to request: WidgetRequest, of row: HostedRowItem) throws -> Answer? {
        var answer: Answer?
        try XCTUnwrap(try state(of: row).widgetRequestHandler)(request) { result in DispatchQueue.main.async { answer = result } }
        waitUntil("The request is answered") { answer != nil }
        return answer
    }

    func testTheWidgetOfABotFillsItsProfileAndFollowsTheViewport() throws {
        let row = try row(), widget = try XCTUnwrap(row as? any PeerInfoBotProfileWidgetRow), owner = RowOwner()
        XCTAssertEqual(row.height, BotProfileWidgetPolicy.viewportHeight(profileHeight: 640))
        XCTAssertEqual(row.accessibilityLabel, "Weather")
        XCTAssertNotNil(widget.mountWidget())
        row._index = 0
        row.owner = owner
        widget.updateViewport(height: 500)
        XCTAssertEqual(row.height, 500)
        XCTAssertEqual(owner.changes, 1)
    }

    func testAQueryOfTheWidgetGetsTheAnswerOfTheBot() throws {
        let row = try row()
        XCTAssertEqual(try answer(to: WidgetRequest(data: "now"), of: row), .failure(.failed))
        var stored = false
        _ = (try account().account.postbox.transaction { [bot] in $0.updatePeersInternal([bot], update: { _, updated in updated }) } |> deliverOnMainQueue).start(completed: { stored = true })
        waitUntil("The bot is stored") { stored }
        OfflineAccount.answers = [Self.query: [0x95b73023, 1, 0x73657903]]
        XCTAssertEqual(try answer(to: WidgetRequest(data: "now"), of: row), .success(WidgetRequestAnswer(result: "yes")))
    }

    func testARequestIsRefusedWhenMiniAppsAreOffOrTheProfileIsGone() throws {
        let handler: ((WidgetRequest, @escaping (Answer) -> Void) -> Void)? = try {
            let row = try row()
            LockdownMode.isEnabled = true
            LockdownMode.setRule(.never, for: .miniApps)
            XCTAssertEqual(try answer(to: WidgetRequest(data: "now"), of: row), .failure(.notAllowed))
            return try state(of: row).widgetRequestHandler
        }()
        var answer: Answer?
        try XCTUnwrap(handler)(WidgetRequest(data: "now")) { answer = $0 }
        XCTAssertEqual(answer, .failure(.failed))
    }

    func testALinkOfTheWidgetAsksBeforeTheBrowserAndAPersonOpensAtOnce() throws {
        let row = try row(), state = try state(of: row), browser = Browser(base: Platform.current.workspace)
        Platform.install(Platform.headless(workspace: browser, pasteboard: pasteboard, filePanels: panels))
        var replies: [(Value) -> Void] = []
        LoomAsk.presentProvider = { _, _, _, _, _, _, _, reply in replies.append(reply) }
        let link = try XCTUnwrap(URL(string: "https://example.com/forecast")), person = try XCTUnwrap(URL(string: "https://t.me/@id42"))
        for (button, expected) in [("cancel", []), ("ok", [link.absoluteString])] {
            state.widgetActionHandler?(state, .openLink(link))
            state.widgetActionHandler?(state, .openLink(link))
            XCTAssertEqual(replies.count, 1)
            replies.popLast()?(.record(["button": .string(button)]))
            XCTAssertEqual(browser.opened, expected)
        }
        state.widgetActionHandler?(state, .openTelegramLink(person))
        XCTAssertEqual(opened, [PeerId(42)])
        state.widgetCopyHandler?("Sunny")
        XCTAssertEqual(pasteboard.string(forType: .string), "Sunny")
        XCTAssertEqual(toasts, ["Sunny"])
    }

    func testAWalletRequestIsAnsweredWithAndWithoutAWalletInTheApp() throws {
        let row = try row(), call = WalletCall.signData(SignDataPayload(type: .text, text: "Hello"), data: "sign")
        XCTAssertEqual(try answer(to: WidgetRequest(data: "pay", wallet: true), of: row), .failure(.notAllowed))
        var answers: [Answer] = [], asked: [WalletCall] = []
        let sign = try XCTUnwrap(try state(of: row).widgetWalletHandler)
        sign(call) { answers.append($0) }
        XCTAssertEqual(answers, [.failure(.notAllowed)])
        HTMLWidgetWallet.openProfile = { [bot] _, asker, call, complete in
            XCTAssertEqual(asker.id, bot.id)
            asked.append(call)
            complete(.success(WidgetRequestAnswer(result: "signed")))
        }
        sign(call) { answers.append($0) }
        XCTAssertEqual(asked, [call])
        XCTAssertEqual(answers.last, .success(WidgetRequestAnswer(result: "signed")))
    }
}

private final class Browser: DesktopWorkspace {
    private(set) var opened: [String] = []
    override func openURI(_ uri: String) -> Bool {
        opened.append(uri)
        return true
    }
}

private final class RowOwner: HostedRowOwner {
    let rowOwnerWidth: CGFloat = 520
    private(set) var changes = 0
    func rowOwnerReload(_ item: HostedRowItem, animated: Bool, presentAsNew: Bool) {}
    func rowOwnerNoteHeight(of item: HostedRowItem, animated: Bool) { changes += 1 }
    func rowOwnerView(for item: HostedRowItem, makeIfNecessary: Bool) -> HostedRowView? { nil }
}
