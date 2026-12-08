import XCTest
@testable import KikimimiCore

/// 会議の録音の、2 つの音を混ぜる係 (RecordingMixer): 少しずつ足した結果とまとめて混ぜた結果が同じ・遅れの決め・切り・
/// 片方だけ・空・長さ・速さ
final class RecordingMixerTests: XCTestCase {
    private typealias Track = RecordingMixer.Track

    /// 届いた 1 つのバッファ
    private struct Buffer {
        let track: Track
        let samples: [Float]
        let seconds: Double
        /// 届いた時刻 (この順に足す)
        let arrival: Double
    }

    /// まとめて混ぜる (試験の物差し): 音ごとに、置き方の決めだけで並べ、足して切る
    private func reference(_ buffers: [Buffer], tracks: Set<Track>) -> [Float] {
        var lanes: [Track: [Float]] = [:]
        for track in tracks { lanes[track] = [] }
        for buffer in buffers where tracks.contains(buffer.track) && !buffer.samples.isEmpty {
            var lane = lanes[buffer.track] ?? []
            let position = Int((buffer.seconds * RecordingMixer.sampleRate).rounded())
            if position - lane.count > RecordingMixer.joinTolerance {
                lane += [Float](repeating: 0, count: position - lane.count)
            }
            lane += buffer.samples
            lanes[buffer.track] = lane
        }
        let length = lanes.values.map(\.count).max() ?? 0
        var out = [Float](repeating: 0, count: length)
        for lane in lanes.values {
            for i in lane.indices { out[i] += lane[i] }
        }
        return out.map { min(1, max(-1, $0)) }
    }

    /// 決まった乱数で、2 つの音のバッファを作る (大きさ・小さなずれ・すき間・届く遅れ。遅れは 2 秒に届かない)
    private func makeBuffers(_ random: inout SeededRandom, seconds: Double) -> [Buffer] {
        var buffers: [Buffer] = []
        for track in Track.allCases {
            var time = Double(random.int(0...300)) / 1000
            while time < seconds {
                let count = random.int(1...4800)
                // 値は、乱数で決めた傾きの、のこぎりの形 (1 つずつ乱数を引くと、試験が遅い)
                let step = random.int(1...97), base = random.int(0...1400)
                let samples = (0..<count).map { Float(($0 * step + base) % 1401 - 700) / 1000 }
                // 小さなずれ (前にも後ろにも)、ときどき すき間
                var jitter = Double(random.int(-40...40)) / 1000
                if random.int(0...9) == 0 { jitter += Double(random.int(60...400)) / 1000 }
                let start = max(0, time + jitter)
                let latency = Double(random.int(0...500)) / 1000
                buffers.append(Buffer(track: track, samples: samples, seconds: start, arrival: start + latency))
                time = start + Double(count) / RecordingMixer.sampleRate
            }
        }
        // 届いた順 (同じ音の中は、作った順のまま)
        var order = Array(buffers.indices)
        order.sort { buffers[$0].arrival == buffers[$1].arrival ? $0 < $1 : buffers[$0].arrival < buffers[$1].arrival }
        var perTrackLast: [Track: Int] = [:]
        var sorted: [Buffer] = []
        // 同じ音の中で順が逆にならないようにする (本物の音も、1 つの音の中は順に届く)
        for index in order {
            let buffer = buffers[index]
            if let last = perTrackLast[buffer.track], last > index { continue }
            perTrackLast[buffer.track] = index
            sorted.append(buffer)
        }
        return sorted
    }

    func testStepByStepEqualsMixingAtOnce() {
        for seed in 0..<300 {
            var random = SeededRandom(seed: UInt64(seed))
            let tracks: Set<Track> = seed % 10 == 0 ? [.system] : (seed % 10 == 1 ? [.microphone] : [.microphone, .system])
            let buffers = makeBuffers(&random, seconds: Double(random.int(5...30)) / 10)
            var mixer = RecordingMixer(tracks: tracks)
            for buffer in buffers {
                mixer.append(buffer.samples, track: buffer.track, at: buffer.seconds)
                XCTAssertGreaterThanOrEqual(mixer.mixed.count, 0)
            }
            let result = mixer.finish()
            let expected = reference(buffers, tracks: tracks)
            XCTAssertEqual(result.count, expected.count, "seed \(seed)")
            XCTAssertEqual(result, expected, "seed \(seed)")
        }
    }

    func testMixesOnlyWhatBothHaveReachedAndKeepsLittle() {
        var mixer = RecordingMixer(tracks: [.microphone, .system])
        mixer.append([Float](repeating: 0.1, count: 16_000), track: .microphone, at: 0)
        XCTAssertEqual(mixer.mixed.count, 0)
        mixer.append([Float](repeating: 0.2, count: 8_000), track: .system, at: 0)
        XCTAssertEqual(mixer.mixed.count, 8_000)
        XCTAssertEqual(mixer.mixed[0], 0.3, accuracy: 1e-6)
        XCTAssertEqual(mixer.end(of: .microphone), 16_000)
        XCTAssertEqual(mixer.end(of: .system), 8_000)
        XCTAssertEqual(mixer.level, 0.3, accuracy: 1e-5)
        XCTAssertEqual(mixer.recent(seconds: 0.25).count, 4_000)
    }

    /// 片方が 2 秒より遅れたら、遅れた方を無音として進め、後で古い時刻のバッファが来たら、進んだ所に続けて置く
    func testLaggingTrackIsTreatedAsSilence() {
        var mixer = RecordingMixer(tracks: [.microphone, .system])
        mixer.append([Float](repeating: 0.5, count: 48_000), track: .microphone, at: 0)
        // マイクは 3 秒、Mac の音は 0 秒: 1 秒 (3 − 2) まで、Mac の音を無音として進める
        XCTAssertEqual(mixer.mixed.count, 16_000)
        XCTAssertEqual(mixer.mixed[100], 0.5)
        XCTAssertEqual(mixer.end(of: .system), 16_000)
        // 古い時刻 (0 秒) の Mac の音は、進んだ所 (1 秒) に続けて置く
        mixer.append([Float](repeating: 0.25, count: 1_600), track: .system, at: 0)
        XCTAssertEqual(mixer.end(of: .system), 17_600)
        let out = mixer.finish()
        XCTAssertEqual(out.count, 48_000)
        XCTAssertEqual(out[16_100], 0.75, accuracy: 1e-6)
        XCTAssertEqual(out[18_000], 0.5, accuracy: 1e-6)
    }

    func testPlacementRules() {
        var mixer = RecordingMixer(tracks: [.system])
        // 初めのバッファが 0.5 秒: 間を 0 で埋める
        mixer.append([1, 1], track: .system, at: 0.5)
        XCTAssertEqual(mixer.end(of: .system), 8_002)
        XCTAssertEqual(mixer.mixed[7_999], 0)
        // 50 ms 以内の後ろのずれ: 続けて置く
        mixer.append([0.5], track: .system, at: 0.5 + 2.0 / 16_000 + 0.049)
        XCTAssertEqual(mixer.end(of: .system), 8_003)
        // 前 (重なる時刻): 捨てずに続けて置く
        mixer.append([0.25], track: .system, at: 0.1)
        XCTAssertEqual(mixer.end(of: .system), 8_004)
        // 50 ms より後ろ: 間を 0 で埋める
        mixer.append([0.75], track: .system, at: 1.0)
        XCTAssertEqual(mixer.end(of: .system), 16_001)
        XCTAssertEqual(mixer.finish().suffix(1), [0.75])
    }

    func testClipsTheSum() {
        var mixer = RecordingMixer(tracks: [.microphone, .system])
        mixer.append([0.8, -0.8, 0.2], track: .microphone, at: 0)
        mixer.append([0.8, -0.8, 0.2], track: .system, at: 0)
        XCTAssertEqual(mixer.finish(), [1, -1, 0.4])
    }

    func testOneTrackComesOutAsIsAndEmptyIsEmpty() {
        var system = RecordingMixer(tracks: [.system])
        let samples: [Float] = (0..<5_000).map { Float($0 % 7) / 10 }
        system.append(Array(samples[..<1_000]), track: .system, at: 0)
        // 片方だけの時は、届いたらすぐに混ざる
        XCTAssertEqual(system.mixed.count, 1_000)
        system.append(Array(samples[1_000...]), track: .system, at: 1_000.0 / 16_000)
        // 使わない音は、足しても入らない
        system.append([1, 1, 1], track: .microphone, at: 0)
        XCTAssertEqual(system.finish(), samples)

        var empty = RecordingMixer(tracks: [.microphone, .system])
        empty.append([], track: .microphone, at: 0)
        XCTAssertEqual(empty.finish(), [])
        XCTAssertEqual(empty.recent(seconds: 12), [])
        XCTAssertEqual(empty.level, 0)
    }

    /// 止まった音は待たない (Mac の音が途中で止まっても、マイクの音は混ぜ進める)
    func testClosedTrackIsNotWaitedFor() {
        var mixer = RecordingMixer(tracks: [.microphone, .system])
        mixer.append([Float](repeating: 0.1, count: 1_000), track: .system, at: 0)
        mixer.append([Float](repeating: 0.1, count: 4_000), track: .microphone, at: 0)
        XCTAssertEqual(mixer.mixed.count, 1_000)
        mixer.close(.system)
        XCTAssertEqual(mixer.mixed.count, 4_000)
        mixer.append([Float](repeating: 0.1, count: 4_000), track: .microphone, at: 0.25)
        XCTAssertEqual(mixer.mixed.count, 8_000)
        XCTAssertEqual(mixer.finish().count, 8_000)
    }

    func testRecordingKinds() {
        XCTAssertEqual(RecordingKind.microphone.tracks, [.microphone])
        XCTAssertEqual(RecordingKind.meeting.tracks, [.microphone, .system])
        XCTAssertEqual(RecordingKind.systemOnly.tracks, [.system])
        XCTAssertFalse(RecordingKind.microphone.usesSystemAudio)
        XCTAssertTrue(RecordingKind.meeting.usesSystemAudio)
        XCTAssertTrue(RecordingKind.systemOnly.usesSystemAudio)
    }

    /// 5 時間ぶん (10 ms ずつ、2 つの音) を足しても速く、長さが合う
    func testFiveHoursIsFast() {
        var mixer = RecordingMixer(tracks: [.microphone, .system])
        let chunk = [Float](repeating: 0.01, count: 160)
        let chunks = 5 * 3_600 * 100
        let started = Date()
        for i in 0..<chunks {
            let seconds = Double(i) / 100
            mixer.append(chunk, track: .microphone, at: seconds)
            mixer.append(chunk, track: .system, at: seconds + 0.003)
        }
        let out = mixer.finish()
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertEqual(out.count, chunks * 160)
        XCTAssertEqual(out[out.count / 2], 0.02, accuracy: 1e-6)
        XCTAssertLessThan(elapsed, 60, "5 時間ぶんに \(elapsed) 秒")
    }

    /// 覚えの無い RecordingStamp を作って 1 回だけ読む (= 前の決まり: バッファごとに届いた時から決める)
    private func resolveOnce(stamp: Double, now: Double, duration: Double) -> Double {
        var reader = RecordingStamp()
        return reader.resolve(stamp: stamp, now: now, duration: duration)
    }

    /// 初めのバッファの決まり: 届いた時 (now - duration) から trust 秒以内なら、そのまま。離れていたら届いた時
    func testStampResolveRules() {
        let now = 1_000.0
        let duration = 0.1
        let arrival = now - duration
        // 近い時刻は、そのまま
        XCTAssertEqual(resolveOnce(stamp: arrival - 0.02, now: now, duration: duration), arrival - 0.02)
        XCTAssertEqual(resolveOnce(stamp: arrival + 0.3, now: now, duration: duration), arrival + 0.3)
        // ちょうど境は、信じる
        XCTAssertEqual(resolveOnce(stamp: arrival + RecordingStamp.trust, now: now, duration: duration),
                       arrival + RecordingStamp.trust)
        XCTAssertEqual(resolveOnce(stamp: arrival - RecordingStamp.trust, now: now, duration: duration),
                       arrival - RecordingStamp.trust)
        // 境を超えた先と前は、届いた時
        XCTAssertEqual(resolveOnce(stamp: arrival + RecordingStamp.trust + 0.5, now: now, duration: duration), arrival)
        XCTAssertEqual(resolveOnce(stamp: arrival + 1_000_000, now: now, duration: duration), arrival)
        XCTAssertEqual(resolveOnce(stamp: arrival - RecordingStamp.trust - 0.5, now: now, duration: duration), arrival)
        XCTAssertEqual(resolveOnce(stamp: 0, now: now, duration: duration), arrival)
        // 数でない時刻・無限大は、届いた時
        XCTAssertEqual(resolveOnce(stamp: .nan, now: now, duration: duration), arrival)
        XCTAssertEqual(resolveOnce(stamp: .infinity, now: now, duration: duration), arrival)
        XCTAssertEqual(resolveOnce(stamp: -.infinity, now: now, duration: duration), arrival)
    }

    /// 先の時刻 (別の時計) をそのまま渡すと、間を 0 で埋めるが、RecordingStamp を通すと埋まらない
    func testFarStampFillsWithSilenceUnlessResolved() {
        let origin = 500.0
        let chunk = [Float](repeating: 0.5, count: 1_600)
        let duration = Double(chunk.count) / RecordingMixer.sampleRate
        // 録音の始めに録り終えたバッファが、すぐ届いた (届いた時から出した頭の時刻 = 録音の始め)
        let now = origin + duration
        // 別の時計で 100 秒先 (1_000_000 秒先では、そのまま渡すと 16 G 個の 0 を作るので、試しでは小さくする)
        let farStamp = origin + 100

        var raw = RecordingMixer(tracks: [.system])
        raw.append(chunk, track: .system, at: farStamp - origin)
        XCTAssertGreaterThan(raw.end(of: .system), 100 * 16_000)

        var resolved = RecordingMixer(tracks: [.system])
        var reader = RecordingStamp()
        let stamp = reader.resolve(stamp: farStamp, now: now, duration: duration)
        resolved.append(chunk, track: .system, at: stamp - origin)
        XCTAssertEqual(stamp, now - duration, accuracy: 1e-9)
        XCTAssertEqual(resolved.end(of: .system), 1_600)
    }

    /// 揺れの試しの入力: 別の時計 (+1,000,000 秒) の、0.1 秒おきの規則正しい時刻と、届く遅れ (秒)
    private let jitterDelays = [0, 0.08, 0, 0.12, 0.03, 0.2]
    private let jitterStart = 1_000.0
    private let jitterSkew = 1_000_000.0

    /// k 番めのバッファの (時刻, 届いた時)。届いた時 = 録り終えた時 + 遅れ
    private func jitterBuffer(_ k: Int) -> (stamp: Double, now: Double) {
        let head = jitterStart + Double(k) * 0.1
        return (head + jitterSkew, head + 0.1 + jitterDelays[k])
    }

    /// 別の時計の時刻に、届く遅れが付いても、1 つの RecordingStamp を通せば、ちょうど 0.1 秒おきで、無音が挟まらない
    func testOtherClockKeepsSpacingWhenArrivalsJitter() {
        let chunk = [Float](repeating: 0.5, count: 1_600)
        let duration = Double(chunk.count) / RecordingMixer.sampleRate
        var reader = RecordingStamp()
        var mixer = RecordingMixer(tracks: [.system])
        var first: Double?
        for k in jitterDelays.indices {
            let buffer = jitterBuffer(k)
            let start = reader.resolve(stamp: buffer.stamp, now: buffer.now, duration: duration)
            let head = first ?? start
            first = head
            XCTAssertEqual(start, head + Double(k) * 0.1, accuracy: 1e-6, "バッファ \(k)")
            mixer.append(chunk, track: .system, at: start - jitterStart)
        }
        XCTAssertNotNil(reader.offset)
        // 初めのバッファは遅れ 0 なので、録音の始めの位置 0 から、全部のサンプルが続けて並ぶ
        XCTAssertEqual(mixer.end(of: .system), jitterDelays.count * chunk.count, accuracy: 2)
        let out = mixer.finish()
        XCTAssertFalse(out.contains(0), "音の中に 0 が挟まった")
    }

    /// 前の決まり (バッファごとに届いた時を使う) だと、同じ入力で、遅れた分の 0 が入って録音が伸びる (前の決まりの弱さ)
    func testPerBufferArrivalTimesStretchTheRecording() {
        let chunk = [Float](repeating: 0.5, count: 1_600)
        let duration = Double(chunk.count) / RecordingMixer.sampleRate
        var mixer = RecordingMixer(tracks: [.system])
        for k in jitterDelays.indices {
            let buffer = jitterBuffer(k)
            let start = resolveOnce(stamp: buffer.stamp, now: buffer.now, duration: duration)
            mixer.append(chunk, track: .system, at: start - jitterStart)
        }
        XCTAssertGreaterThan(mixer.end(of: .system), jitterDelays.count * chunk.count + RecordingMixer.joinTolerance)
    }

    /// 同じ時計 (ずれ 10 秒以内) は、時刻をそのまま返し、差は覚えない
    func testSameClockStampsAreUsedAsTheyAre() {
        var reader = RecordingStamp()
        for k in 0..<5 {
            let stamp = 2_000.0 + Double(k) * 0.1
            let now = stamp + 0.1 + (k % 2 == 0 ? 3 : 0.05)
            XCTAssertEqual(reader.resolve(stamp: stamp, now: now, duration: 0.1), stamp)
            XCTAssertNil(reader.offset)
        }
    }

    /// 壊れた時刻 (nan・inf) は、届いた時を返し、測ってある差を変えない
    func testBrokenStampKeepsTheMeasuredOffset() {
        var reader = RecordingStamp()
        _ = reader.resolve(stamp: 1_000_500.0, now: 500.1, duration: 0.1)
        XCTAssertEqual(reader.offset ?? 0, -1_000_000, accuracy: 1e-9)
        XCTAssertEqual(reader.resolve(stamp: .nan, now: 600.1, duration: 0.1), 600, accuracy: 1e-9)
        XCTAssertEqual(reader.resolve(stamp: .infinity, now: 600.2, duration: 0.1), 600.1, accuracy: 1e-9)
        XCTAssertEqual(reader.resolve(stamp: -.infinity, now: 600.3, duration: 0.1), 600.2, accuracy: 1e-9)
        XCTAssertEqual(reader.offset ?? 0, -1_000_000, accuracy: 1e-9)
        // 次の正しい時刻は、前に測った差で読む
        XCTAssertEqual(reader.resolve(stamp: 1_000_600.4, now: 600.6, duration: 0.1), 600.4, accuracy: 1e-6)
    }

    /// 別の時計の途中で、時刻が 100 秒飛んだら、差を測り直す (その回は届いた時、次からは新しい差)
    func testClockJumpRemeasuresTheOffset() {
        var reader = RecordingStamp()
        XCTAssertEqual(reader.resolve(stamp: 1_000_500.0, now: 500.1, duration: 0.1), 500, accuracy: 1e-9)
        XCTAssertEqual(reader.resolve(stamp: 1_000_500.1, now: 500.25, duration: 0.1), 500.1, accuracy: 1e-6)
        // 時刻が 100 秒飛ぶ
        XCTAssertEqual(reader.resolve(stamp: 1_000_600.2, now: 500.33, duration: 0.1), 500.23, accuracy: 1e-6)
        XCTAssertEqual(reader.offset ?? 0, 500.23 - 1_000_600.2, accuracy: 1e-6)
        // 次からは、新しい差で、時刻の間隔のまま
        XCTAssertEqual(reader.resolve(stamp: 1_000_600.3, now: 500.5, duration: 0.1), 500.33, accuracy: 1e-6)
    }

    /// 差を測った後に、同じ時計の時刻に戻ったら、時刻をそのまま返し、差を忘れる
    func testReturningToTheSameClockForgetsTheOffset() {
        var reader = RecordingStamp()
        _ = reader.resolve(stamp: 1_000_500.0, now: 500.1, duration: 0.1)
        XCTAssertNotNil(reader.offset)
        XCTAssertEqual(reader.resolve(stamp: 500.1, now: 500.25, duration: 0.1), 500.1)
        XCTAssertNil(reader.offset)
        XCTAssertEqual(reader.resolve(stamp: 500.2, now: 500.4, duration: 0.1), 500.2)
        XCTAssertNil(reader.offset)
    }
}
