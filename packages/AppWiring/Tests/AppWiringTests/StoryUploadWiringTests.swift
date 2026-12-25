import AppWiring
import Foundation
import ImageDecodeServer
import ImageDecodeXPC
import LoomCore
import LoomUI
import PlatformServices
import Postbox
import StoriesUI
import TelegramContext
import TelegramCore
import TelegramTheme
import WebAppUI
import XCTest
@testable import InputDataUI

final class StoryUploadWiringTests: WiringTestCase {
    private let bot = TelegramUser(id: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(42)), accessHash: nil, firstName: "Cards", lastName: nil, username: "cards", phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    private var posts: [StoryPostInput] = []

    override func setUp() {
        super.setUp()
        let service = ImageDecodeService.headless(), decoder = ImageDecodeClient.shared
        ImageDecodeClient.install(ImageDecodeClient { service })
        setMimeTypesFileURL(URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../Resources/data/mime-types.txt").standardizedFileURL)
        var hooks = StoriesHooks()
        hooks.storyPost = { [unowned self] _, input in
            posts.append(input)
            return ("story", {})
        }
        StoriesHooks.install(hooks)
        AppHooks.install { nil }
        LoomScreenIndex.added["stories.privacy"] = LoomScreenEntry(source: .source("meta presentation = \"modal\"\nmeta host = \"AppWiringTests.OpenedScreen\"\nRect()"), header: LoomScreenHeader(id: "stories.privacy"))
        addTeardownBlock {
            LoomScreenIndex.added["stories.privacy"] = nil
            StoriesHooks.install(.placeholder)
            setMimeTypesFileURL(nil)
            ImageDecodeClient.install(decoder)
        }
    }

    private func share(_ data: Data, as name: String, caption: String?) throws {
        let file = try folder().appendingPathComponent(name)
        try data.write(to: file)
        XCTAssertNotNil(AppActions.perform(.browserUploadStory, try account(), (file.path, bot, caption, window)))
    }

    private func pictureData() throws -> Data {
        try XCTUnwrap(Platform.current.pngData(picture(width: 64, height: 48)))
    }

    func testThePictureAndTheTextOfAMiniAppOpenTheStoryPage() throws {
        OpenedScreen.answer = .null
        try share(pictureData(), as: "image.png", caption: "Look")
        waitUntil("The story page opens") { !posts.isEmpty }
        XCTAssertEqual(OpenedScreen.opened.map(\.id), ["stories.privacy"])
        XCTAssertEqual(OpenedScreen.opened.first?.state["caption"], .string("Look"))
        XCTAssertEqual(posts.map(\.mode), ["upload"])
        guard case let .image(dimensions, data, _)? = posts.first?.repostMedia() else { return XCTFail("The story has no picture") }
        XCTAssertEqual(dimensions, PixelDimensions(width: 64, height: 48))
        XCTAssertEqual(data.prefix(2), Data([0xFF, 0xD8]))
        settle()
        XCTAssertEqual(toasts, [])
    }

    func testAFileThatIsNoPictureAndNoFilmIsAnsweredWithANotice() throws {
        OpenedScreen.answer = .null
        try share(Data("<html></html>".utf8), as: "image.mp4", caption: nil)
        waitUntil("The notice appears") { !toasts.isEmpty }
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(OpenedScreen.opened.count, 0)
    }

    func testAPageThatDoesNotOpenIsAnsweredWithANotice() throws {
        try share(pictureData(), as: "image.png", caption: nil)
        waitUntil("The notice appears") { !toasts.isEmpty }
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(OpenedScreen.opened.count, 1)
    }
}
