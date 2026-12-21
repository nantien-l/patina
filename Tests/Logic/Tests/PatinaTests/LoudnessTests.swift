import Testing
@testable import patina

/// 響度正規化：每段音檔推大或壓小到差不多大聲。
struct LoudnessTests {
    @Test func quietClipsAreBoostedButCapped() {
        // 新世界第二樂章原本 -32.7 LUFS：推到上限 16 dB。
        #expect(Loudness.gain(forFile: "D9-2-theme.m4a") == Loudness.maxBoost)
        // 原本 -17.9 LUFS：推大 3.9 dB 到 -14。
        #expect(abs(Loudness.gain(forFile: "D9-1-intro.m4a") - 3.9) < 0.01)
    }

    @Test func loudClipsAreTurnedDownAndUnknownFilesUntouched() {
        #expect(Loudness.gain(forFile: "W-ending.m4a") < 0)
        #expect(Loudness.gain(forFile: "click.wav") == 0)
    }

    @Test func everyClipIsMeasured() {
        for name in Loudness.measured.keys { #expect(name.hasSuffix(".m4a")) }
        #expect(Loudness.measured.count >= 40)
    }
}
