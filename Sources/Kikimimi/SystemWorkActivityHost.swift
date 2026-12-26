import Foundation
import KikimimiCore

/// 本物の口。`.userInitiated` = Mac 本体の自動の眠りを止める (画面は眠る)・App Nap に入らない。
final class SystemWorkActivityHost: WorkActivityHost {
    func beginWorkActivity(reason: String) -> AnyObject {
        ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: reason)
    }

    func endWorkActivity(_ token: AnyObject) {
        guard let token = token as? NSObjectProtocol else { return }
        ProcessInfo.processInfo.endActivity(token)
    }
}
