import Foundation
import Combine
#if os(iOS)
import CoreMotion
#endif

/// 偵測到的一拍。
nonisolated struct ConductorBeat: Equatable, Sendable {
    /// 拍點發生的真實時間（和 `AudioManager.now()` 同一個時鐘，單位秒）。
    var time: Double
    /// 這一下有多用力（g），之後可以拿來控制音量。
    var strength: Double
    /// 是不是用點擊 / 鍵盤模擬的。
    var isSimulated: Bool
    /// 這一下往下揮了多遠（公尺，估計值），控制音量用：揮得越大越大聲。模擬的拍沒有。
    var amplitude: Double? = nil
}

/// 揮拍偵測：把手機當指揮棒，找出每一下「打到底」的瞬間。
///
/// 原理：
/// 指揮往下揮時，手先往下加速，到了拍點突然煞住、反彈往上。
/// 這個「煞住」在加速度上是一個很尖的「往上」的峰值。
/// 我們只看垂直方向（沿著地心引力）的加速度，等它往上超過門檻，
/// 找到最高點，那一刻就是拍點。
///
/// 防止重複計算的三道關卡：
/// 1. 手必須「正在往下移動」夠快才算（把加速度累加成速度來判斷）。
///    單純抬手、或打到底後的反彈抖動，手都不是在往下衝，所以不算。
/// 2. 算到一拍之後，速度歸零重新累積，反彈不會被當成下一拍。
/// 3. 兩拍之間至少隔 `minimumInterval` 秒，而且不能短於近期典型拍距的一半。
final class BeatDetector: ObservableObject {
    /// 每偵測到一拍就呼叫。
    var onBeat: ((ConductorBeat) -> Void)?

    @Published private(set) var isRunning = false
    @Published private(set) var lastBeat: ConductorBeat?
    @Published private(set) var beatCount = 0
    /// 這台裝置有沒有動作感測器（模擬器沒有）。
    let isMotionAvailable: Bool

    /// 門檻（g）：往上的加速度超過多少才算一拍。數字越小越敏感。
    /// 調整後會記住，揮拍測試頁調好的數值，指揮台也會用。
    @Published var threshold: Double = UserDefaults.standard.object(forKey: "beatThreshold") as? Double ?? 0.2 {
        didSet { UserDefaults.standard.set(threshold, forKey: "beatThreshold") }
    }
    /// 兩拍最短間隔（秒）。0.25 秒 = 每分鐘最多 240 拍。
    @Published var minimumInterval: Double = UserDefaults.standard.object(forKey: "beatMinimumInterval") as? Double ?? 0.3 {
        didSet { UserDefaults.standard.set(minimumInterval, forKey: "beatMinimumInterval") }
    }

    /// 最近約 2 秒的手機姿態（演出紀錄和光痕動畫用，不影響拍點判斷）。
    private(set) var recentAttitude: [AttitudeSample] = []
    nonisolated struct AttitudeSample: Codable, Equatable, Sendable {
        var time: Double
        /// 四元數（CMQuaternion 的 x, y, z, w）。
        var x: Double, y: Double, z: Double, w: Double
        /// 弧度。
        var pitch: Double, roll: Double, yaw: Double
    }

    /// 最近約 2 秒的垂直加速度（往上為正），畫波形用。
    private(set) var recentSignal: [SignalSample] = []
    nonisolated struct SignalSample: Sendable {
        var time: Double
        var value: Double
    }

    // 峰值追蹤
    private var filtered = 0.0
    private var inPeak = false
    private var peakValue = 0.0
    private var peakTime = 0.0
    private var lastBeatTime = -Double.infinity
    /// 手往下的速度（公尺/秒，估計值），由加速度累加而來。
    private var downVelocity = 0.0
    /// 最近一小段時間內往下速度的最大值（慢慢衰減）。
    private var recentDownSpeed = 0.0
    private var lastSampleTime: Double?
    /// 手往下的速度至少要這麼快，煞住時才算一拍。
    private let minimumDownSpeed = 0.15
    /// 這一趟往下揮了多遠（公尺，估計值）。只用來控制音量，不影響拍點判斷。
    private var strokeLength = 0.0
    private var movingDown = false
    /// 最近幾拍的時間（畫圖、算速度用）。
    private(set) var beatTimes: [Double] = []

    #if os(iOS)
    private let motion = CMMotionManager()
    #endif

    init() {
        #if os(iOS)
        isMotionAvailable = motion.isDeviceMotionAvailable
        #else
        isMotionAvailable = false
        #endif
    }

    // MARK: - 開始 / 停止

    func start() {
        guard !isRunning else { return }
        resetPeak()
        isRunning = true
        #if os(iOS)
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 100 // 每秒 100 次
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data, let self else { return }
            // userAcceleration：去掉地心引力後，手造成的加速度。
            // gravity：地心引力的方向（指向地面）。
            // 兩者做內積 = 手「往地面方向」的加速度；取負號變成「往上」為正。
            let a = data.userAcceleration
            let g = data.gravity
            let gLength = max((g.x * g.x + g.y * g.y + g.z * g.z).squareRoot(), 0.0001)
            let up = -(a.x * g.x + a.y * g.y + a.z * g.z) / gLength
            let time = data.timestamp
            let q = data.attitude.quaternion
            let attitude = AttitudeSample(time: time, x: q.x, y: q.y, z: q.z, w: q.w,
                                          pitch: data.attitude.pitch, roll: data.attitude.roll,
                                          yaw: data.attitude.yaw)
            // 資料是送到主執行緒（.main）的，所以可以直接交給主執行緒上的偵測邏輯。
            MainActor.assumeIsolated {
                guard self.isRunning else { return }
                self.recordAttitude(attitude)
                self.process(up: up, time: time)
            }
        }
        #endif
    }

    func stop() {
        #if os(iOS)
        motion.stopDeviceMotionUpdates()
        #endif
        isRunning = false
        resetPeak()
    }

    /// 模擬一拍（模擬器、或沒有感測器時用點擊 / 空白鍵）。
    func simulateBeat(at time: Double = AudioManager.now()) {
        guard time - lastBeatTime >= currentRefractory else { return }
        emit(ConductorBeat(time: time, strength: 1, isSimulated: true))
    }

    // MARK: - 拍點判斷

    /// 處理一筆感測資料。time 是感測器量到的時間（開機後秒數，和 AudioManager.now() 同一個時鐘）。
    func process(up raw: Double, time: Double) {
        guard raw.isFinite, time.isFinite else { return }
        var dt = 0.01
        if let lastSampleTime {
            guard time > lastSampleTime else { return }
            let gap = time - lastSampleTime
            if gap > 0.1 {
                // 跨過資料中斷的峰值已經過期，不可用恢復後的第一筆補發。
                resetStroke()
            } else {
                dt = gap
            }
        }
        lastSampleTime = time

        // 100 Hz 時等同原先的 0.5，取樣間距改變時維持相同的濾波時間常數。
        filtered += (1 - exp2(-dt / 0.01)) * (raw - filtered)
        record(filtered, at: time)

        // 加速度累加成速度（往下為正）。加一點「漏水」讓誤差不會越積越大。
        downVelocity += -filtered * 9.81 * dt
        downVelocity *= exp(-dt / 0.6)
        recentDownSpeed = max(downVelocity, recentDownSpeed - 1.5 * dt)
        // 揮拍幅度：手開始往下時歸零，把往下的速度累加成距離。
        if downVelocity > 0 {
            if !movingDown { strokeLength = 0 }
            strokeLength += downVelocity * dt
        }
        movingDown = downVelocity > 0

        if !inPeak {
            if filtered > threshold,
               recentDownSpeed > minimumDownSpeed,
               time - lastBeatTime >= currentRefractory {
                inPeak = true
                peakValue = filtered
                peakTime = time
            }
        } else if filtered > peakValue {
            // 還在往上爬，更新最高點
            peakValue = filtered
            peakTime = time
        } else if filtered < peakValue * 0.6 || time - peakTime > 0.08 {
            // 已經過了最高點：拍點就是最高點那一刻（不是現在），時間才準。
            inPeak = false
            downVelocity = 0
            recentDownSpeed = 0
            movingDown = false
            emit(ConductorBeat(time: peakTime, strength: peakValue, isSimulated: false,
                               amplitude: strokeLength))
        }
    }

    // 單次漏拍會讓拍距加倍。用最近三個拍距的中位數限制延長量，
    // 並允許新的短拍距立即縮短保護期。資料不足時只用使用者設定。
    private var currentRefractory: Double {
        let n = beatTimes.count
        guard n >= 4 else { return minimumInterval }
        let a = beatTimes[n - 1] - beatTimes[n - 2]
        let b = beatTimes[n - 2] - beatTimes[n - 3]
        let c = beatTimes[n - 3] - beatTimes[n - 4]
        guard max(a, b, c) < 2 else { return minimumInterval }
        let pace = min(a, max(b, c))
        // 揮得比 120 BPM 快時縮短保護期，不然超過 200 BPM 的拍子會被擋掉、看起來反而變慢。
        return max(min(minimumInterval, max(0.2, pace * 0.6)), pace * 0.5)
    }

    private func emit(_ beat: ConductorBeat) {
        lastBeatTime = beat.time
        beatTimes.append(beat.time)
        if beatTimes.count > 8 { beatTimes.removeFirst() }
        lastBeat = beat
        beatCount += 1
        onBeat?(beat)
    }

    private func record(_ value: Double, at time: Double) {
        recentSignal.append(SignalSample(time: time, value: value))
        if let first = recentSignal.first, time - first.time > 2.2 {
            recentSignal.removeFirst(min(20, recentSignal.count))
        }
    }

    private func recordAttitude(_ sample: AttitudeSample) {
        recentAttitude.append(sample)
        if let first = recentAttitude.first, sample.time - first.time > 2.2 {
            recentAttitude.removeFirst(min(20, recentAttitude.count))
        }
    }

    private func resetStroke() {
        filtered = 0
        inPeak = false
        peakValue = 0
        downVelocity = 0
        recentDownSpeed = 0
        strokeLength = 0
        movingDown = false
        lastSampleTime = nil
    }

    private func resetPeak() {
        resetStroke()
        lastBeatTime = -Double.infinity
        beatTimes.removeAll()
        recentSignal.removeAll()
        recentAttitude.removeAll()
    }

    // MARK: - 方便的數字

    /// 最近兩拍的間隔換算成每分鐘幾拍；隔太久（超過 2 秒）就不算。第 4 步變速會再做平滑。
    var recentBPM: Double? {
        guard beatTimes.count >= 2 else { return nil }
        let gap = beatTimes[beatTimes.count - 1] - beatTimes[beatTimes.count - 2]
        guard gap > 0, gap < 2 else { return nil }
        return 60 / gap
    }
}
