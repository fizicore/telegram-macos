import LoomCore
import Postbox
import TelegramCore
import XCTest
@testable import TelegramEngineBackend

final class MonetizationRowsTests: XCTestCase {
    private let ann = EnginePeer(TelegramUser(id: PeerId(namespace: Namespaces.Peer.CloudUser, id: ._internalFromInt64Value(7)), accessHash: nil, firstName: "Ann", lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil,
                                              restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil,
                                              profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil))

    private func payment(_ id: String, media: [Media] = [], message: MessageId? = nil) -> StarsContext.State.Transaction {
        StarsContext.State.Transaction(flags: [], id: id, count: .init(amount: .init(value: 5, nanos: 0), currency: .stars), date: 9, peer: .peer(ann), title: nil, description: nil, photo: nil, transactionDate: nil,
                                       transactionUrl: nil, paidMessageId: message, giveawayMessageId: nil, media: media, subscriptionPeriod: nil, starGift: nil, floodskipNumber: nil, starrefCommissionPermille: nil,
                                       starrefPeerId: nil, starrefAmount: nil, paidMessageCount: nil, premiumGiftMonths: nil, adsProceedsFromDate: 3, adsProceedsToDate: nil)
    }

    private func rows(_ media: inout MonetizationMedia, _ store: LoomMonetizationStore, isDetailed: Bool) throws -> [LoomRecord] {
        let picture = TelegramMediaImage(imageId: MediaId(namespace: 0, id: 1), representations: [], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
        let list = [payment("a"), payment("b", media: [picture], message: MessageId(peerId: ann.id, namespace: Namespaces.Message.Cloud, id: 4))]
        let value = media.rows(list, store, owner: isDetailed ? ann : nil, isDetailed: isDetailed) { "\($1).\($0.id)" }
        return try XCTUnwrap(value.asList).map { if case let .record(fields) = $0 { fields } else { [:] } }
    }

    func testBothPagesGetTheSameRowsAndOnlyRevenueShowsPaidMedia() throws {
        for isDetailed in [false, true] {
            var media = MonetizationMedia()
            let store = LoomMonetizationStore(), found = try rows(&media, store, isDetailed: isDetailed)
            XCTAssertEqual(found.map { $0["id"] }, ["peer.a", "peer.b"])
            XCTAssertEqual(found.map { $0["title"] }, ["Ann", "Ann"])
            XCTAssertEqual(found.map { $0["image"] }, ["peer:7", isDetailed ? "media:peer.b" : "peer:7"])
            XCTAssertEqual(found.map { $0["paidMedia"] }, [false, .bool(isDetailed)])
            XCTAssertEqual(found[0]["adsProceedsFromDate"], isDetailed ? 3 : nil)
            XCTAssertEqual(Set(media.images.keys), isDetailed ? ["peer.b"] : [])
            XCTAssertEqual(media.peers.map(\.id), [ann.id, ann.id])
            XCTAssertEqual(store.entries["peer.a"]?.peer, ann)
            XCTAssertEqual(store.entries["peer.a"]?.tonPeer, isDetailed ? ann : nil)
        }
    }
}
