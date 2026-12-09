// 「話し声が在るのに、文字にならなかった所」の知らせから、その時刻へ跳ぶ所。
// 数えるのは KikimimiCore の UntranscribedSpeech、知らせは Views/UntranscribedSpeechViews.swift。

import Foundation
import KikimimiCore

extension AppModel {
    /// 知らせの「その時刻へ」で所を選んだ: その結果を選び、音声が開けていれば再生位置を所の始まりへ動かし (再生はしない)、
    /// 一覧に、その時刻の行を見せるように頼む。所には行が無いので、新しい ID と時刻を渡す
    /// (一覧は、その時刻かそれより前に始まる、いちばん後ろの行を見せる)。要約の行へ跳ぶのと同じ道を使う
    func jumpToUntranscribed(in job: Job, hole: UntranscribedSpeech.Hole) {
        jumpToOutlineLine(in: job, segmentID: UUID(), time: hole.start)
    }
}
