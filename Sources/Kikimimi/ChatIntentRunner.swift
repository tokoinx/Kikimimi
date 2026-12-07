// 「頼んでいるか」の確かめを、本物のエンジンで走らせる所 (アプリの答えの道 runTurn と、測りの輪 ChatSelfTest の共通)。
// 答えの前は、小さい別の文脈 (.side) だけで読む (主の文脈の覚えに触らない)。別の文脈が無い Mac では、答えの前は飛ばし、
// 答えの後 (印が在る時だけ) に、呼ぶ側が .none を選んで読む (主の覚えは消える。次の回が遅くなるのは、分かっている制限)

import Foundation
import KikimimiCore
import KikimimiLLM

enum ChatIntentRunner {
    /// 確かめを、どう走らせたか (知らせ・確認用)
    enum Run: String, Sendable {
        /// 答えの前に、発言のまま
        case before
        /// 答えの前に、長い発言を切って
        case beforeClipped
        /// 答えの後に (.none で)
        case after
        /// 走らせなかった・答えが無かった (入らない・失敗した・止めた)
        case notChecked
    }

    struct Result: Sendable {
        /// 頼んでいる = true。確かめていない時は nil
        var requested: Bool?
        var run: Run
        /// LLM に依頼を出したか (確かめを数える)
        var attempted: Bool
    }

    /// 答えの前の確かめ。別の文脈が使える時だけ呼ぶ。入らなければ、発言を切って試し、それでも入らなければ「確かめていない」
    static func before(engine: LlamaEngine, userText: String, shouldCancel: () -> Bool) -> Result {
        guard let fitted = ChatIntentCheck.fittedPrompt(userText: userText, fits: { engine.fitsSideContext($0) }) else {
            return Result(requested: nil, run: .notChecked, attempted: false)
        }
        // 別の文脈で読めない時は、誤り (sideContextUnavailable) が返り、主の文脈には触っていない
        guard let said = try? engine.generate(fitted.prompt, shouldCancel: shouldCancel) else {
            return Result(requested: nil, run: .notChecked, attempted: true)
        }
        return Result(requested: ChatIntentCheck.isRequested(said), run: fitted.clipped ? .beforeClipped : .before, attempted: true)
    }

    /// 答えの後の確かめ (別の文脈が無い時に、答えに設定の印か「安全」の段の動作が在る時だけ)。主の文脈で、.none で読む
    static func after(engine: LlamaEngine, userText: String, shouldCancel: () -> Bool) -> Result {
        guard let said = try? engine.generate(ChatIntentCheck.prompt(userText: userText, cache: .none), shouldCancel: shouldCancel) else {
            return Result(requested: nil, run: .notChecked, attempted: true)
        }
        return Result(requested: ChatIntentCheck.isRequested(said), run: .after, attempted: true)
    }
}
