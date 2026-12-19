import SwiftUI

@main
struct EdgeCOSApp: App {
    init() {
        // 诊断：累计冷启动次数。设置 → 关于 → 诊断里能看到，
        // 用来判断「重启 App 又要重新登录」是容器被换（计数归零）还是 Cookie 没落盘。
        let defaults = UserDefaults.standard
        let key = "edgecos.diagnostic.launchCount"
        defaults.set(defaults.integer(forKey: key) + 1, forKey: key)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
