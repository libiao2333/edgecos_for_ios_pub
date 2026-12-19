import SwiftUI

/// 界面外壳由 [AppShell] 负责，iOS 端全部页面均为原生 SwiftUI 绘制。
struct ContentView: View {
    var body: some View {
        AppShell()
    }
}
