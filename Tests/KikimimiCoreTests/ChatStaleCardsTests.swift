import XCTest
@testable import KikimimiCore

/// 次の発言を送った時に閉じる札の決め
final class ChatStaleCardsTests: XCTestCase {
    func testClosesOnlyPendingCardsThatCannotBeChanged() {
        let changeable = ChatStaleCards.Card(id: UUID(), key: "useVAD", isPending: true)
        let unavailable = ChatStaleCards.Card(id: UUID(), key: "autoVADOff", isPending: true)
        let doneUnavailable = ChatStaleCards.Card(id: UUID(), key: "autoVADOff", isPending: false)
        let close = ChatStaleCards.idsToClose([changeable, unavailable, doneUnavailable]) { $0 == "autoVADOff" }
        XCTAssertEqual(close, [unavailable.id])
    }

    func testNothingToCloseWhenEverythingCanBeChanged() {
        let cards = [ChatStaleCards.Card(id: UUID(), key: "useVAD", isPending: true),
                     ChatStaleCards.Card(id: UUID(), key: "useAdapter", isPending: true)]
        XCTAssertTrue(ChatStaleCards.idsToClose(cards) { _ in false }.isEmpty)
        XCTAssertTrue(ChatStaleCards.idsToClose([]) { _ in true }.isEmpty)
    }

    func testClosesEveryUnavailableCard() {
        let cards = [ChatStaleCards.Card(id: UUID(), key: "autoVADOff", isPending: true),
                     ChatStaleCards.Card(id: UUID(), key: "useAdapter", isPending: true)]
        XCTAssertEqual(ChatStaleCards.idsToClose(cards) { _ in true }, Set(cards.map(\.id)))
    }
}
