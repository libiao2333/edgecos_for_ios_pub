import SwiftUI
import UIKit
import ComposeApp

/// 界面外壳由 [AppShell] 负责；Compose 只提供页面内容。
struct ContentView: View {
    var body: some View {
        AppShell()
    }
}

/// 承载 Compose Multiplatform 的 UIViewController。
///
/// 这里把 Compose 根视图的背景色刷成主题色：状态栏 / 安全区露出来时
/// 不会再是系统白色，从而消除顶部与页面背景的色带。
struct ComposeHostView: UIViewControllerRepresentable {
    let isDark: Bool

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = MainViewControllerKt.MainViewController()
        controller.view.backgroundColor = UIColor(ShellColors.background(isDark))
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        uiViewController.view.backgroundColor = UIColor(ShellColors.background(isDark))
    }
}

/// 次级页面宿主：SwiftUI 导航栈每 push 一个路由就新建一个 Compose 场景，
/// 页面标题、返回按钮与侧滑返回全部由系统导航栏提供。
struct ComposePageView: UIViewControllerRepresentable {
    let route: String
    let isDark: Bool

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = MainViewControllerKt.PageViewController(routeKey: route)
        controller.view.backgroundColor = UIColor(ShellColors.background(isDark))
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        uiViewController.view.backgroundColor = UIColor(ShellColors.background(isDark))
    }
}
