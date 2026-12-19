import SwiftUI
import Testing
@testable import patina

@Suite("Upcoming Layout Tests")
struct UpcomingLayoutTests {
    @Test("Column count for regular width")
    func columnCountRegular() {
        #expect(UpcomingLayout.columnCount(isRegular: true, dynamicTypeSize: .large) == 4)
        #expect(UpcomingLayout.columnCount(isRegular: true, dynamicTypeSize: .xLarge) == 2)
        #expect(UpcomingLayout.columnCount(isRegular: true, dynamicTypeSize: .xxxLarge) == 2)
        #expect(UpcomingLayout.columnCount(isRegular: true, dynamicTypeSize: .accessibility1) == 1)
        #expect(UpcomingLayout.columnCount(isRegular: true, dynamicTypeSize: .accessibility5) == 1)
    }

    @Test("Column count for compact width")
    func columnCountCompact() {
        #expect(UpcomingLayout.columnCount(isRegular: false, dynamicTypeSize: .large) == 2)
        #expect(UpcomingLayout.columnCount(isRegular: false, dynamicTypeSize: .xLarge) == 1)
        #expect(UpcomingLayout.columnCount(isRegular: false, dynamicTypeSize: .xxxLarge) == 1)
        #expect(UpcomingLayout.columnCount(isRegular: false, dynamicTypeSize: .accessibility1) == 1)
        #expect(UpcomingLayout.columnCount(isRegular: false, dynamicTypeSize: .accessibility5) == 1)
    }
}
