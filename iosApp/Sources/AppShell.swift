import SwiftUI
import UIKit
import ComposeApp

/// 订阅 [ShellBridge] 的状态，驱动原生外壳重绘。
final class ShellModel: ObservableObject {
    @Published var selectedTab: Int = 0
    @Published var title: String = "首页"
    @Published var isLoggedIn: Bool = false
    @Published var isDark: Bool = false
    @Published var isMainRoute: Bool = true
    @Published var breadcrumb: [String] = ["根目录"]
    @Published var canGoUp: Bool = false
    @Published var hasFinishedTransfers: Bool = false
    @Published var message: String = ""
    @Published var hasFileAction: Bool = false
    @Published var fileActionTitle: String = ""
    @Published var fileActionSubtitle: String = ""
    @Published var fileActionIsDirectory: Bool = false
    @Published var isLoggingIn: Bool = false
    @Published var loginError: String = ""
    @Published var showsWorkOrderForm: Bool = false
    @Published var hasPurchaseTarget: Bool = false
    @Published var purchaseTitle: String = ""
    @Published var purchaseSubtitle: String = ""
    @Published var previewLine: String = "每次询问"
    @Published var downloadLine: String = "每次询问"
    @Published var showsNativeWelcome: Bool = false
    @Published var isRestoringSession: Bool = false
    /// 列表数据版本号：Kotlin 侧任何数据变化都会让它变号，页面据此重新拉 JSON。
    @Published var dataRevision: Int = 0

    /// NavigationStack 的路径：每一项是一个次级页面路由名。
    @Published var path: [String] = []
    /// Kotlin 侧的导航栈深度，用于判断这次 path 变化是不是用户手势触发的。
    @Published var routeDepth: Int = 1

    private var started = false

    func start() {
        guard !started else { return }
        started = true
        ShellBridge.shared.observe { [weak self] state in
            guard let self = self else { return }
            self.apply(state)
        }
    }

    private func apply(_ state: ShellState) {
        selectedTab = Int(state.selectedTab)
        title = state.title
        isLoggedIn = state.isLoggedIn
        isDark = state.isDark
        isMainRoute = state.isMainRoute
        breadcrumb = state.breadcrumb.components(separatedBy: "\u{1}")
        canGoUp = state.canGoUp
        hasFinishedTransfers = state.hasFinishedTransfers
        message = state.message
        hasFileAction = state.hasFileAction
        fileActionTitle = state.fileActionTitle
        fileActionSubtitle = state.fileActionSubtitle
        fileActionIsDirectory = state.fileActionIsDirectory
        isLoggingIn = state.isLoggingIn
        loginError = state.loginError
        showsWorkOrderForm = state.showsWorkOrderForm
        hasPurchaseTarget = state.hasPurchaseTarget
        purchaseTitle = state.purchaseTitle
        purchaseSubtitle = state.purchaseSubtitle
        previewLine = state.previewLine
        downloadLine = state.downloadLine
        showsNativeWelcome = state.showsNativeWelcome
        isRestoringSession = state.isRestoringSession
        dataRevision = Int(state.dataRevision)

        // 导航以 Kotlin 的 routeStack 为准，这里只跟着它的深浅对齐 path。
        // 只比较数量：用户正在侧滑返回时不要打断手势。
        routeDepth = Int(state.routeDepth)
        let target = Array(state.routePath.components(separatedBy: "\u{1}").dropFirst())
        if target.count != path.count {
            path = target
        }
    }
}

/// 路由名 → 原生导航栏标题。
let shellRouteTitles: [String: String] = [
    "login": "登录",
    "register": "注册",
    "plan": "套餐",
    "wallet": "钱包",
    "orders": "订单",
    "work-order": "工单中心",
    "announcements": "公告通知",
    "share-management": "分享管理",
    "settings": "设置",
    "about": "关于",
    "oss": "开源致谢",
    "legal-agreement": "用户协议",
    "legal-privacy": "隐私政策",
    "preview": "预览",
]

/// 由 [MiscView] 统一承载的次级页面（公告 / 工单 / 分享管理 / 关于 / 致谢 / 协议 / 预览）。
let nativeMiscRoutes: Set<String> = [
    "announcements",
    "work-order",
    "share-management",
    "about",
    "oss",
    "legal-agreement",
    "legal-privacy",
    "preview",
]

/// iOS 原生外壳：TabBar / Large Title / 面包屑 / FAB 与所有次级页面的导航栏
/// 全部交给 SwiftUI 与系统导航栈，Compose 只负责页面内容。
struct AppShell: View {
    @StateObject private var shell = ShellModel()
    @State private var showsFolderAlert = false
    @State private var folderName = ""
    @State private var showsLoginPrompt = false
    private let tabBarHeight: CGFloat = 54
    private let tabBarContentGap: CGFloat = 8

    /// Large Title 52 + 顶部留白 2；文件页再加面包屑 32。
    private var headerHeight: CGFloat {
        shell.selectedTab == 1 ? 86 : 54
    }

    /// 胶囊底边离屏幕底边的距离：比系统安全区再往下压 13pt，视觉上贴底。
    private func barBottomInset(_ insets: EdgeInsets) -> CGFloat {
        max(10, insets.bottom - 13)
    }

    /// 原生页面底部要预留的高度。
    ///
    /// 页面本身已经位于安全区内（ZStack 的下边界就是安全区底），而胶囊是压在安全区里的，
    /// 所以这里要把「胶囊高度 + 贴底距离」减去已经存在的那段安全区，避免底部多出一条空白。
    private func listBottomInset(_ insets: EdgeInsets) -> CGFloat {
        let occupied = barBottomInset(insets) + tabBarHeight + tabBarContentGap
        return max(0, occupied - insets.bottom)
    }

    /// 把外壳占用的高度回传给 Compose，由 Compose 自己在内容区留白。
    ///
    /// Compose 根是全屏铺满的，坐标从屏幕最顶端算起，所以必须把状态栏算进去，
    /// 底部则用「胶囊实际占用的高度」，避免内容被 TabBar 压住。
    private func pushInsets(_ insets: EdgeInsets) {
        let top = shell.isMainRoute ? insets.top + headerHeight : 0
        // 悬浮 TabBar 不占内容空间：内容可以滑到胶囊底下（毛玻璃会透出内容），
        // 只在底部留一点点呼吸位即可，否则文件页会看到一大条空白。
        let bottom = shell.isMainRoute ? tabBarContentGap : 0
        // 滚动内容额外留出胶囊高度，最后一行仍能滑到胶囊上方
        let listBottom = shell.isMainRoute
            ? barBottomInset(insets) + tabBarHeight + tabBarContentGap
            : 0
        ShellBridge.shared.setInsets(
            top: Double(top),
            bottom: Double(bottom),
            listBottom: Double(listBottom)
        )
    }

    private var messagePresented: Binding<Bool> {
        Binding(
            get: { !shell.message.isEmpty },
            set: { shown in if !shown { ShellBridge.shared.dismissMessage() } }
        )
    }

    private var fileActionPresented: Binding<Bool> {
        Binding(
            get: { shell.hasFileAction },
            set: { shown in if !shown { ShellBridge.shared.dismissFileAction() } }
        )
    }

    private var workOrderPresented: Binding<Bool> {
        Binding(
            get: { shell.showsWorkOrderForm },
            set: { shown in if !shown { ShellBridge.shared.dismissWorkOrderForm() } }
        )
    }

    private var purchasePresented: Binding<Bool> {
        Binding(
            get: { shell.hasPurchaseTarget },
            set: { shown in if !shown { ShellBridge.shared.dismissPurchase() } }
        )
    }

    var body: some View {
        GeometryReader { proxy in
            NavigationStack(path: $shell.path) {
                rootScreen(proxy.safeAreaInsets)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: String.self) { route in
                        page(for: route)
                    }
            }
            .tint(ShellColors.accent)
            .preferredColorScheme(shell.isDark ? .dark : .light)
            .onAppear {
                shell.start()
                pushInsets(proxy.safeAreaInsets)
                openDemoRouteIfNeeded()
            }
            .onChange(of: shell.isMainRoute) { _ in pushInsets(proxy.safeAreaInsets) }
            .onChange(of: shell.selectedTab) { _ in pushInsets(proxy.safeAreaInsets) }
            // 只有用户手势 / 系统返回键才会让 path 先于 Kotlin 变化，此时把返回同步回业务层。
            .onChange(of: shell.path) { newPath in
                if newPath.count + 1 != shell.routeDepth {
                    ShellBridge.shared.back()
                }
            }
            .alert("新建文件夹", isPresented: $showsFolderAlert) {
                TextField("文件夹名称", text: $folderName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                Button("创建") {
                    ShellBridge.shared.mkdir(name: folderName)
                    folderName = ""
                }
                Button("取消", role: .cancel) { folderName = "" }
            }
            .alert("提示", isPresented: messagePresented) {
                Button("确定") { ShellBridge.shared.dismissMessage() }
            } message: {
                Text(shell.message)
            }
            // 文件操作：系统 Action Sheet（标题 + 详情 + 操作项），替代原来的自绘弹窗。
            .confirmationDialog(
                shell.fileActionTitle,
                isPresented: fileActionPresented,
                titleVisibility: .visible
            ) {
                Button("打开") { ShellBridge.shared.fileAction(kind: "open") }
                Button("分享") { ShellBridge.shared.fileAction(kind: "share") }
                Button("直链") { ShellBridge.shared.fileAction(kind: "direct") }
                if !shell.fileActionIsDirectory {
                    Button("下载") { ShellBridge.shared.fileAction(kind: "download") }
                }
                Button("删除", role: .destructive) { ShellBridge.shared.fileAction(kind: "delete") }
                Button("取消", role: .cancel) { ShellBridge.shared.dismissFileAction() }
            } message: {
                Text(shell.fileActionSubtitle)
            }
        }
    }

    // MARK: - 主界面

    private func rootScreen(_ insets: EdgeInsets) -> some View {
        ZStack(alignment: .top) {
            ShellColors.background(shell.isDark)
                .ignoresSafeArea()

            // Compose 必须保持全屏铺满：非全屏 frame 下 iOS 渲染层拿不到绘制尺寸，
            // 内容区会整块变成黑色。上下留白改由 setInsets 回传给 Compose 内部处理。
            ComposeHostView(isDark: shell.isDark)
                .ignoresSafeArea()

            // 未登录的首页：欢迎页整体用原生组件绘制（应用图标 + 系统按钮）。
            if shell.showsNativeWelcome {
                NativeWelcomeView(isDark: shell.isDark)
                    .ignoresSafeArea(edges: .bottom)
                    .padding(.bottom, insets.bottom + tabBarHeight + tabBarContentGap)
            }

            // 冷启动用 Cookie 恢复登录态时先转个圈，避免闪一下欢迎页
            if shell.isRestoringSession {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // 原生页面层：首页 / 文件 / 我的 三页由 SwiftUI 绘制，
            // Compose 那一层在这三个 Tab 上只留一个空 Box。
            // 顶部让出大标题（文件页还有面包屑），底部让出悬浮胶囊，物理上不遮挡。
            if shell.isMainRoute && shell.isLoggedIn && !shell.isRestoringSession {
                // 四个 Tab 用分页 TabView 承载：左右滑动切页是系统手势，
                // 自带跟手位移与回弹，比自己在 List 上挂 DragGesture 可靠
                // （List 内部是 UIScrollView，外层手势基本抢不到横向拖动）。
                TabView(selection: tabSelection) {
                    page(HomeView(shell: shell), topExtra: 0, insets: insets).tag(0)
                    // 文件页多一条面包屑，单独让出 32pt；按页固定，滑动过程中不会跟着变高变矮
                    page(FilesView(shell: shell), topExtra: 32, insets: insets).tag(1)
                    page(TransferView(shell: shell), topExtra: 0, insets: insets).tag(2)
                    page(ProfileView(shell: shell), topExtra: 0, insets: insets).tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }

            if shell.isMainRoute {
                header
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    bottomBar(insets)
                }
                // 胶囊压到底部安全区里，视觉贴底
                .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .alert("需要登录", isPresented: $showsLoginPrompt) {
            Button("登录") { ShellBridge.shared.openLogin() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("登录后即可使用该功能")
        }
    }

    /// 给每个 Tab 页补上顶部/底部安全区。
    ///
    /// 关键点：不能用外层 `.padding` 去"让开"导航栏和 TabBar —— 那等于把页面物理裁掉一截，
    /// 内容滚到边界就被切平，导航栏永远浮不起来（这就是之前"层级没生效"的根因）。
    /// 改成页面内部的 safeAreaInset：滚动视图的 frame 仍然铺满全屏，只是内容初始位置往下推，
    /// 于是往下滚时内容会从毛玻璃 header 和胶囊 TabBar 底下穿过去，玻璃才有东西可以透。
    private func page<Content: View>(_ content: Content, topExtra: CGFloat, insets: EdgeInsets) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 54 + topExtra)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: listBottomInset(insets))
            }
    }

    /// 分页 TabView 的选择绑定：滑动与点 TabBar 都走这里，登录校验也在这里拦。
    private var tabSelection: Binding<Int> {
        Binding(
            get: { shell.selectedTab },
            set: { newValue in
                guard newValue != shell.selectedTab else { return }
                if newValue != 0 && !shell.isLoggedIn {
                    showsLoginPrompt = true
                    return
                }
                ShellBridge.shared.selectTab(index: Int32(newValue))
            }
        )
    }

    private var header: some View {
        NativeHeader(
            title: shell.title,
            isDark: shell.isDark,
            showsBreadcrumb: shell.selectedTab == 1,
            breadcrumb: shell.breadcrumb,
            canGoUp: shell.canGoUp,
            trailingTitle: shell.selectedTab == 2 && shell.hasFinishedTransfers ? "清除已完成" : nil,
            onBack: { ShellBridge.shared.goUp() },
            onTrailing: { ShellBridge.shared.clearFinished() }
        )
    }

    private func bottomBar(_ insets: EdgeInsets) -> some View {
        HStack(spacing: 8) {
            NativeTabBar(
                selectedIndex: shell.selectedTab,
                isDark: shell.isDark,
                onSelect: { index in
                    if index != 0 && !shell.isLoggedIn {
                        showsLoginPrompt = true
                    } else {
                        ShellBridge.shared.selectTab(index: Int32(index))
                    }
                }
            )

            if shell.selectedTab == 1 && shell.isLoggedIn {
                NativeFilesFab(
                    onUpload: { ShellBridge.shared.pickAndUpload() },
                    onCreateFolder: { showsFolderAlert = true }
                )
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, barBottomInset(insets))
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: shell.selectedTab)
    }

    // MARK: - 次级页面

    /// 次级页面：标题、返回按钮、侧滑返回全部由系统导航栏提供。
    private func page(for route: String) -> some View {
        Group {
            if route == "login" {
                NativeLoginView(shell: shell)
            } else if route == "settings" {
                NativeSettingsView(shell: shell)
            } else if route == "plan" {
                BillingView(shell: shell, mode: .plans)
            } else if route == "wallet" {
                BillingView(shell: shell, mode: .wallet)
            } else if route == "orders" {
                BillingView(shell: shell, mode: .orders)
            } else if nativeMiscRoutes.contains(route) {
                MiscView(shell: shell, route: route)
            } else {
                ComposePageView(route: route, isDark: shell.isDark)
            }
        }
        .navigationTitle(shellRouteTitles[route] ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .background(ShellColors.background(shell.isDark))
        // 工单表单挂在页面分支上，避免与首页的「新建」sheet 抢同一个呈现通道。
        .sheet(isPresented: workOrderPresented) {
            WorkOrderFormSheet(
                isDark: shell.isDark,
                onSubmit: { title, content, category in
                    ShellBridge.shared.submitWorkOrder(title: title, content: content, category: category)
                }
            )
        }
        // 支付方式：系统 Action Sheet。
        .confirmationDialog(
            shell.purchaseTitle,
            isPresented: purchasePresented,
            titleVisibility: .visible
        ) {
            Button("支付宝支付") { ShellBridge.shared.purchase(kind: "alipay") }
            Button("微信支付") { ShellBridge.shared.purchase(kind: "wxpay") }
            Button("取消", role: .cancel) { ShellBridge.shared.dismissPurchase() }
        } message: {
            Text(shell.purchaseSubtitle)
        }
        .toolbar {
            if route == "work-order" {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("新建") { ShellBridge.shared.openWorkOrderForm() }
                }
            }
        }
    }

    /// CI 截图用：`simctl launch <udid> <bundle> -openRoute settings`
    /// 让模拟器直接落在某个次级页面上，便于确认原生导航栏的渲染结果。
    private func openDemoRouteIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-openRoute"), index + 1 < args.count else { return }
        let key = args[index + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            ShellBridge.shared.openRoute(key: key)
        }
    }
}

/// 未登录首页：应用图标 + 系统按钮，替换 Compose 的云朵欢迎页。
struct NativeWelcomeView: View {
    let isDark: Bool

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            if let icon = UIImage(named: "AppIconBadge") {
                Image(uiImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: 6)
            } else {
                Image(systemName: "cloud.fill")
                    .font(.system(size: 64))
                    .foregroundColor(ShellColors.accent)
            }

            Text("欢迎使用 EdgeCOS")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.top, 12)

            Button {
                ShellBridge.shared.openLogin()
            } label: {
                Text("登录")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.top, 32)

            Button {
                ShellBridge.shared.openRoute(key: "register")
            } label: {
                Text("新用户注册")
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.top, 12)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 设置页：原生 `List` + `.insetGrouped`，行、分段控件、分组间距全部跟随系统。
struct NativeSettingsView: View {
    @ObservedObject var shell: ShellModel

    var body: some View {
        VStack(spacing: 0) {
            // 外观：浮在页面上的分段胶囊，不套白色行底。
            NativeSegmentedPill(
                options: ["浅色", "深色"],
                selectedIndex: shell.isDark ? 1 : 0,
                isDark: shell.isDark,
                onSelect: { index in
                    ShellBridge.shared.setDark(enabled: index == 1)
                }
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            List {
                Section("文件传输") {
                    row("预览线路偏好", systemImage: "star.fill", value: shell.previewLine) {
                        ShellBridge.shared.cyclePreviewLine()
                    }
                    row("下载线路偏好", systemImage: "arrow.clockwise", value: shell.downloadLine) {
                        ShellBridge.shared.cycleDownloadLine()
                    }
                }

                Section("通知") {
                    row("通知权限", systemImage: "bell.fill", value: "跟随系统") {
                        ShellBridge.shared.message(text: "请在系统设置中管理 EdgeCOS 的通知权限")
                    }
                }

                Section("账号") {
                    row("修改密码", systemImage: "lock.fill") {
                        ShellBridge.shared.message(text: "修改密码请在网页端完成")
                    }
                    row("绑定邮箱", systemImage: "envelope.fill") {
                        ShellBridge.shared.message(text: "绑定邮箱请在网页端完成")
                    }
                    row("实名认证", systemImage: "checkmark.seal.fill") {
                        ShellBridge.shared.message(text: "实名认证请在网页端完成")
                    }
                }

                // 关于 / 开源致谢 / 用户协议 / 隐私政策：从「我的」整组搬过来，
                // 归到设置页的「关于」分组里，文案和图标与「我的」的入口保持同一套。
                Section("关于") {
                    row("关于", systemImage: "info.circle.fill") {
                        ShellBridge.shared.openRoute(key: "about")
                    }
                    row("开源致谢", systemImage: "heart.fill") {
                        ShellBridge.shared.openRoute(key: "oss")
                    }
                    row("用户协议", systemImage: "doc.text.fill") {
                        ShellBridge.shared.openRoute(key: "legal-agreement")
                    }
                    row("隐私政策", systemImage: "hand.raised.fill") {
                        ShellBridge.shared.openRoute(key: "legal-privacy")
                    }
                }

                Section {
                    Button("退出登录", role: .destructive) {
                        ShellBridge.shared.logout()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private func row(
        _ title: String,
        systemImage: String,
        value: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ShellColors.accent)
                    .frame(width: 26)
                Text(title)
                    .foregroundColor(ShellColors.label(shell.isDark))
                Spacer()
                if let value = value {
                    Text(value)
                        .foregroundColor(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(uiColor: .tertiaryLabel))
            }
        }
    }
}

struct WorkOrderFormSheet: View {
    let isDark: Bool
    let onSubmit: (String, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var content: String = ""
    @State private var categoryIndex: Int = 0

    /// 与 Kotlin 的 `workOrderCategories` 保持一致。
    private let categories: [(id: String, label: String)] = [
        ("file_download_cdn", "CDN 下载"),
        ("upload", "上传问题"),
        ("account", "账号问题"),
        ("billing", "计费问题"),
        ("other", "其他"),
    ]

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("标题", text: $title)
                    TextField("问题描述", text: $content, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section {
                    Picker("分类", selection: $categoryIndex) {
                        ForEach(categories.indices, id: \.self) { index in
                            Text(categories[index].label).tag(index)
                        }
                    }
                }
            }
            .navigationTitle("提交工单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        ShellBridge.shared.dismissWorkOrderForm()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("提交") {
                        onSubmit(title, content, categories[categoryIndex].id)
                        dismiss()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
    }
}

/// 登录页：原生 `Form` + `TextField` / `SecureField`，输入框、焦点、键盘与失败提示全部跟随系统。
struct NativeLoginView: View {
    @ObservedObject var shell: ShellModel
    @State private var username: String = ""
    @State private var password: String = ""

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && !shell.isLoggingIn
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    // 用应用自己的图标，而不是 SF Symbol
                    if let icon = UIImage(named: "AppIconBadge") {
                        Image(uiImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 76, height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.black.opacity(0.06), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
                    } else {
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 44))
                            .foregroundColor(ShellColors.accent)
                    }
                    Text("EdgeCOS")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(ShellColors.label(shell.isDark))
                    Text("登录您的 EdgeCOS 账号")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("账号 / 手机号 / 邮箱", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .textContentType(.username)
                SecureField("密码", text: $password)
                    .textContentType(.password)
            }

            if !shell.loginError.isEmpty {
                Section {
                    Text(shell.loginError)
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            }

            Section {
                Button {
                    ShellBridge.shared.login(username: username, password: password)
                } label: {
                    HStack {
                        Spacer()
                        if shell.isLoggingIn {
                            ProgressView()
                        } else {
                            Text("登录").fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(!canSubmit)
            }

            Section {
                Button("还没有账号？新用户注册") {
                    ShellBridge.shared.openRoute(key: "register")
                }
                .font(.footnote)
            }
        }
        .scrollContentBackground(.hidden)
        .background(ShellColors.background(shell.isDark))
    }
}
