import Testing
@testable import patina

/// 協奏曲曲終的「跟獨奏黏得多緊」。
struct EnsembleReportTests {
    private func report(_ leads: [(bar: Int, lead: Double)]) -> EnsembleReport {
        EnsembleReport(samples: leads.map { .init(bar: $0.bar, lead: $0.lead) })
    }

    @Test func alwaysTogetherIsGlued() {
        let r = report((0..<40).map { (bar: $0 / 4 + 1, lead: 0.02) })
        #expect(r.togetherShare == 1)
        #expect(r.longestTogetherStreak == 10)
        #expect(r.tendency == 0)
        #expect(r.grade == "Glued to the Soloist")
    }

    @Test func barsUseTheMedianSoOneGlitchDoesNotCount() {
        let r = report([(1, 0.0), (1, 0.5), (1, 0.01), (2, 0.2), (2, 0.25), (2, 0.3), (3, -0.2), (3, -0.3), (3, 0.0)])
        #expect(r.barResults.map(\.result) == [.together, .ahead, .behind])
    }

    @Test func streakAndBiggestDrift() {
        var leads: [(bar: Int, lead: Double)] = []
        for bar in 1...12 { leads.append((bar, bar == 5 ? 0.3 : 0.01)) }
        leads.append((13, -0.45))
        let r = report(leads)
        #expect(r.longestTogetherStreak == 7)
        #expect(r.biggestDrift?.bar == 13)
        #expect(r.biggestDrift?.lead == -0.45)
    }

    @Test func mostlyAheadIsRushing() {
        let r = report((0..<30).map { (bar: $0 + 1, lead: $0 % 3 == 0 ? 0.0 : 0.2) })
        #expect(r.tendency == 1)
        #expect(r.tendencyName == "Rushing")
        let dragging = report((0..<30).map { (bar: $0 + 1, lead: -0.2) })
        #expect(dragging.tendencyName == "Dragging")
        #expect(dragging.grade == "The Soloist Left Without You")
    }
}
