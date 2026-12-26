import AppWiring
import Foundation
import ImageDecodeXPC
import LoomCore
import LoomUI
import PlatformServices
import Postbox
import StoriesUI
import SwiftSignalKit
import TelegramContext
import TelegramCore
import TelegramMediaImages
import TelegramTheme
import WebAppUI
import XCTest
@testable import InputDataUI

final class StoryUploadWiringTests: WiringTestCase {
    private let bot = TelegramUser(id: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(42)), accessHash: nil, firstName: "Cards", lastName: nil, username: "cards", phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    private var posts: [StoryPostInput] = []

    override func setUp() {
        super.setUp()
        let helpers = HeadlessIsolatedHelpers(), decoder = ImageDecodeClient.shared
        helpers.handle("ImageDecodeService") { request, answer in
            guard let decode = ImageDecodeRequest(request.message) else { return answer(.reply(Data())) }
            var reply = ImageDecodeReply(width: 64, height: 48)
            reply.type = "public.png"
            if decode.options.expectsPixels {
                reply.pixels = Data(repeating: 255, count: 64 * 48 * 4)
                (reply.pixelWidth, reply.pixelHeight, reply.rowBytes) = (64, 48, 64 * 4)
            }
            answer(.message(reply.message))
        }
        let service = IsolatedTransport(helper: .imageDecode(workers: 1), backend: helpers, limits: IsolatedHelper.imageDecodeLimits)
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

    private func file(_ name: String) throws -> URL {
        let file = try folder().appendingPathComponent(name)
        try Data("shared".utf8).write(to: file)
        return file
    }

    private func share(_ file: URL, caption: String? = nil) throws {
        XCTAssertNotNil(AppActions.perform(.browserUploadStory, try account(), (file.path, bot, caption, window)))
    }

    func testThePictureAndTheTextOfAMiniAppOpenTheStoryPage() throws {
        OpenedScreen.answer = .null
        try share(file("image.png"), caption: "Look")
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

    func testAFilmOfAMiniAppOpensTheStoryPage() throws {
        OpenedScreen.answer = .null
        let film = try file("image.mp4")
        PendingVideoRenders.shared.add(path: film.path, info: PendingVideoRenderInfo(duration: 3, dimensions: CGSize(width: 90, height: 160), hasAudio: true, frame: { nil }), rendering: .never())
        addTeardownBlock { PendingVideoRenders.shared.cancel(path: film.path) }
        try share(film)
        waitUntil("The story page opens") { !posts.isEmpty }
        XCTAssertEqual(OpenedScreen.opened.first?.state["caption"], .string(""))
        guard case let .video(dimensions, duration, _, _, _, _)? = posts.first?.repostMedia() else { return XCTFail("The story has no film") }
        XCTAssertEqual(dimensions, PixelDimensions(width: 90, height: 160))
        XCTAssertEqual(duration, 3)
        XCTAssertEqual(toasts, [])
    }

    func testAFileThatIsNoPictureAndNoFilmIsAnsweredWithANotice() throws {
        OpenedScreen.answer = .null
        try share(file("image.mp4"))
        waitUntil("The notice appears") { !toasts.isEmpty }
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(OpenedScreen.opened.count, 0)
    }

    func testAPageThatDoesNotOpenIsAnsweredWithANotice() throws {
        try share(file("image.png"))
        waitUntil("The notice appears") { !toasts.isEmpty }
        XCTAssertEqual(toasts.count, 1)
        XCTAssertEqual(OpenedScreen.opened.count, 1)
    }
}
