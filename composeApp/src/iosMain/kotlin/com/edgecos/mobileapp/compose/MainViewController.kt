package com.edgecos.mobileapp.compose

import androidx.compose.ui.window.ComposeUIViewController

/**
 * iOS 入口：Swift 侧的 `AppShell` 负责 TabBar / 导航栏 / 面包屑 / FAB，
 * Compose 只渲染页面内容，两者共用 [ShellBridge.store] 这一份业务状态。
 */
fun MainViewController() = ComposeUIViewController { AppWithNativeChrome(ShellBridge.store) }

/** 次级页面宿主：由 SwiftUI 的 NavigationStack 在 push 时创建。 */
fun PageViewController(routeKey: String) = ComposeUIViewController {
    NativeChromeMode.enabled = true
    AppPage(ShellBridge.store, routeKey)
}
