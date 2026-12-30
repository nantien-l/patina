import Testing
@testable import patina

@Suite("Studio pause and resume")
struct StudioResumeTests {
    private func draft(_ taps: [Double]) -> StudioDraft {
        var draft = StudioDraft()
        draft.taps = taps
        return draft
    }

    @Test("從最後一拍前三秒接回去，預備時不重複記最後一拍")
    func resumesFromLastBeat() throws {
        let resume = StudioResume(draft: draft([8, 9, 10]), pausedAt: 10.6, retake: nil)
        #expect(resume.playbackStart == 7)
        #expect(!resume.accepts(10))
        #expect(!resume.accepts(10.2))
        #expect(resume.accepts(10.9)) // 下一拍在 11 秒，早一點按也收
        #expect(!resume.accepts(.nan))
    }

    @Test("快速拍子的下一拍不會被擋掉")
    func acceptsFastNextBeat() {
        let resume = StudioResume(draft: draft([4, 4.25, 4.5]), pausedAt: 4.6, retake: nil)
        #expect(!resume.accepts(4.55))
        #expect(resume.accepts(4.7))
    }

    @Test("暫停時 Undo，從剩下的最後一拍接")
    func followsUndo() {
        var edited = draft([5, 6, 7, 8])
        edited.undo()
        edited.undo()
        let resume = StudioResume(draft: edited, pausedAt: 8.4, retake: nil)
        #expect(resume.playbackStart == 3)
        #expect(resume.accepts(7))
    }

    @Test("還沒有拍點時，從暫停處往前接，隨時可以記拍")
    func resumesWithoutBeats() {
        let resume = StudioResume(draft: draft([]), pausedAt: 10, retake: nil)
        #expect(resume.playbackStart == 7)
        #expect(resume.acceptFrom == nil)
        #expect(resume.accepts(7.1))
        #expect(StudioResume(draft: draft([]), pausedAt: 1, retake: nil).playbackStart == 0)
    }

    @Test("重錄還沒補到拍時沿用重錄的起點，補了之後從新的最後一拍接")
    func resumesRetake() throws {
        var edited = draft([1, 2, 6, 7])
        let retake = try #require(StudioRetake(draft: edited, index: 2, duration: 20))
        let truncated = edited.truncateForRecording(from: 2)
        #expect(truncated)
        let before = StudioResume(draft: edited, pausedAt: 5, retake: retake)
        #expect(before.playbackStart == 3)
        #expect(before.acceptFrom == 5.85)
        edited.record(6.1, duration: 20)
        let after = StudioResume(draft: edited, pausedAt: 6.5, retake: retake)
        #expect(abs(after.playbackStart - 3.1) < 1e-9)
    }

    @Test("離曲尾還遠才算沒錄完，曲尾的延長音不算")
    func detectsUnfinishedDraft() {
        #expect(!draft([]).isUnfinished(duration: 60))
        #expect(draft([1]).isUnfinished(duration: 60))
        #expect(draft([18, 19, 20]).isUnfinished(duration: 60))
        #expect(!draft([54, 55, 56]).isUnfinished(duration: 60))
        // 一小節打一拍、每拍三秒：剩八秒還在三拍之內。
        #expect(!draft([46, 49, 52]).isUnfinished(duration: 60))
        #expect(draft([43, 46, 49]).isUnfinished(duration: 60))
    }

    @Test("快速拍子重錄時，提前收拍不會越過和前一拍的中點")
    func retakeAllowanceStaysPastPreviousBeat() throws {
        let retake = try #require(StudioRetake(draft: draft([4, 4.2, 4.4]), index: 2, duration: 20))
        #expect(!retake.accepts(4.25))
        #expect(retake.accepts(4.35))
        let first = try #require(StudioRetake(draft: draft([0.05, 1]), index: 0, duration: 20))
        #expect(first.acceptFrom == 0)
    }
}
