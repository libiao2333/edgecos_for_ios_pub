import SwiftUI
import UIKit
import UserNotifications
import ComposeApp

/// 订阅 [ShellBridge] 的状态，驱动原生外壳重绘。
final class ShellModel: ObservableObject {
    @Published var selectedTab: Int = 0
    @Published var title: String = "首页"
    @Published var isLoggedIn: Bool = false
    /// 生效的深色（供所有子视图取色）：由外观模式与系统深浅色推算。
    @Published var isDark: Bool = false
    /// 外观模式：light / dark / system。
    @Published var appearance: String = "light"
    /// 系统当前深浅色：由 AppShell 从 `@Environment(\.colorScheme)` 回传。
    @Published var systemDark: Bool = false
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
    @Published var isRegistering: Bool = false
    @Published var registerError: String = ""
    @Published var isSendingEmailCode: Bool = false
    @Published var emailCodeSentCount: Int = 0
    @Published var showsWorkOrderForm: Bool = false
    @Published var hasPurchaseTarget: Bool = false
    @Published var purchaseTitle: String = ""
    @Published var purchaseSubtitle: String = ""
    @Published var uploadConflictName: String = ""
    @Published var previewLine: String = "每次询问"
    @Published var downloadLine: String = "每次询问"
    @Published var showsNativeWelcome: Bool = false
    @Published var isRestoringSession: Bool = false
    /// 冷启动恢复登录态的最近一次结果（设置 → 关于 → 诊断）。
    @Published var restoreStatus: String = ""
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
        appearance = state.appearance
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
        isRegistering = state.isRegistering
        registerError = state.registerError
        isSendingEmailCode = state.isSendingEmailCode
        emailCodeSentCount = Int(state.emailCodeSentCount)
        showsWorkOrderForm = state.showsWorkOrderForm
        hasPurchaseTarget = state.hasPurchaseTarget
        purchaseTitle = state.purchaseTitle
        purchaseSubtitle = state.purchaseSubtitle
        uploadConflictName = state.uploadConflictName
        previewLine = state.previewLine
        downloadLine = state.downloadLine
        showsNativeWelcome = state.showsNativeWelcome
        isRestoringSession = state.isRestoringSession
        restoreStatus = state.restoreStatus
        dataRevision = Int(state.dataRevision)

        // 导航以 Kotlin 的 routeStack 为准，这里只跟着它的深浅对齐 path。
        // 只比较数量：用户正在侧滑返回时不要打断手势。
        routeDepth = Int(state.routeDepth)
        let target = Array(state.routePath.components(separatedBy: "\u{1}").dropFirst())
        if target.count != path.count {
            path = target
        }

        recomputeEffectiveDark()
    }

    /// 按外观模式与系统深浅色推算「生效的深色」：
    /// system 跟随系统；light / dark 固定。
    private func recomputeEffectiveDark() {
        isDark = appearance == "system" ? systemDark : (appearance == "dark")
    }

    /// 系统深浅色变化时由 AppShell 回传并重算生效色。
    func updateSystemColorScheme(_ scheme: ColorScheme) {
        systemDark = scheme == .dark
        recomputeEffectiveDark()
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
    @Environment(\.colorScheme) private var colorScheme
    @State private var showsFolderAlert = false
    @State private var folderName = ""
    @State private var showsLoginPrompt = false
    /// Large Title 52 + 顶部留白 2；文件页再加面包屑 32。
    private var headerHeight: CGFloat {
        shell.selectedTab == 1 ? 86 : 54
    }

    /// 把外壳占用的高度回传给 Compose，由 Compose 自己在内容区留白。
    ///
    /// 底部一律交给系统 TabBar：原生 TabView 会把 tab bar 高度算进 safeArea，
    /// 再补 padding 反而会在底部堆出一条空白。
    private func pushInsets(_ insets: EdgeInsets) {
        let top = shell.isMainRoute ? insets.top + headerHeight : 0
        ShellBridge.shared.setInsets(
            top: Double(top),
            bottom: 0,
            listBottom: 0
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

    /// 外观三态对应的系统配色：light/dark 固定，system 传 nil 跟随系统。
    private var preferredScheme: ColorScheme? {
        switch shell.appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    private var uploadConflictPresented: Binding<Bool> {
        Binding(
            get: { !shell.uploadConflictName.isEmpty },
            set: { shown in
                // 系统直接 dismiss（未点按钮）时也要补发取消，避免 Kotlin 协程永久挂起。
                if !shown && !shell.uploadConflictName.isEmpty {
                    ShellBridge.shared.confirmUploadConflict(overwrite: false)
                }
            }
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
            .preferredColorScheme(preferredScheme)
            .onAppear {
                shell.start()
                shell.updateSystemColorScheme(colorScheme)
                pushInsets(proxy.safeAreaInsets)
                openDemoRouteIfNeeded()
            }
            .onChange(of: colorScheme) { scheme in
                shell.updateSystemColorScheme(scheme)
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
            // 覆盖确认：同名文件上传前询问是否覆盖原文件。
            .confirmationDialog(
                shell.uploadConflictName.isEmpty
                    ? "文件已存在"
                    : "已存在同名文件「\(shell.uploadConflictName)」",
                isPresented: uploadConflictPresented,
                titleVisibility: .visible
            ) {
                Button("覆盖上传") {
                    ShellBridge.shared.confirmUploadConflict(overwrite: true)
                }
                Button("取消", role: .cancel) {
                    ShellBridge.shared.confirmUploadConflict(overwrite: false)
                }
            } message: {
                Text("是否覆盖原文件？")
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

            // 原生页面层：首页 / 文件 / 传输 / 我的 四页由 SwiftUI 绘制，
            // Compose 那一层在这四个 Tab 上只留一个空 Box。
            //
            // 底部导航常驻（未登录也画）：条子、毛玻璃、选中态、图标文字排布、点击热区
            // 全部由 UIKit 画（iOS 26 上就是系统自带的液态玻璃浮动条），不用自绘。
            // 代价：系统 TabBar 不支持左右滑动切页（这是原生行为）。
            tabContainer

            if shell.isMainRoute {
                header
            }
        }
        .alert("需要登录", isPresented: $showsLoginPrompt) {
            Button("登录") { ShellBridge.shared.openLogin() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("登录后即可使用该功能")
        }
        // 退出登录后回到首页 Tab（游客态只允许停在欢迎页）
        .onChange(of: shell.isLoggedIn) { loggedIn in
            if !loggedIn && shell.selectedTab != 0 {
                ShellBridge.shared.selectTab(index: 0)
            }
        }
    }

    // MARK: - 底部导航（系统 TabView）

    /// 系统 TabView，永远在：未登录时首页 Tab 里显示欢迎页，底部玻璃条同样存在。
    ///
    /// iOS 26 起底部条自带「配件」（bottom accessory），Apple Music / Podcasts 那种
    /// 浮在 tab bar 上方的控件就是它；文件页的「上传 / 新建」加号挂在这里，
    /// 不再挤在大标题右侧。26.1 起配件可以按 Tab 开关，只在文件页出现。
    @ViewBuilder
    private var tabContainer: some View {
        if #available(iOS 26.1, *) {
            tabView.tabViewBottomAccessory(isEnabled: showsAddAccessory) { addAccessory }
        } else if #available(iOS 26.0, *) {
            tabView.tabViewBottomAccessory { addAccessory }
        } else {
            // iOS 16–25 没有底部配件：加号留在文件页大标题右侧
            tabView
        }
    }

    private var showsAddAccessory: Bool {
        shell.isLoggedIn && shell.selectedTab == 1 && !shell.isRestoringSession
    }

    /// 老系统（无底部配件）时的兜底：标题右侧的加号菜单。
    private var addMenuInHeader: AnyView? {
        guard showsAddAccessory else { return nil }
        if #available(iOS 26.0, *) { return nil }
        return AnyView(
            NativeAddMenu(
                onUpload: { ShellBridge.shared.pickAndUpload() },
                onCreateFolder: { showsFolderAlert = true }
            )
        )
    }

    @ViewBuilder
    private var addAccessory: some View {
        if showsAddAccessory {
            Menu {
                Button {
                    ShellBridge.shared.pickAndUpload()
                } label: {
                    Label("上传文件", systemImage: "arrow.up.doc")
                }
                Button {
                    showsFolderAlert = true
                } label: {
                    Label("新建文件夹", systemImage: "folder.badge.plus")
                }
            } label: {
                Label("上传 / 新建", systemImage: "plus.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var tabView: some View {
        TabView(selection: tabSelection) {
            tabPage(homeTab, topExtra: 0)
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(0)
            // 文件页多一条面包屑，单独让出 32pt
            tabPage(FilesView(shell: shell), topExtra: 32)
                .tabItem { Label("文件", systemImage: "folder.fill") }
                .tag(1)
            tabPage(TransferView(shell: shell), topExtra: 0)
                .tabItem { Label("传输", systemImage: "arrow.up.arrow.down") }
                .tag(2)
            tabPage(ProfileView(shell: shell), topExtra: 0)
                .tabItem { Label("我的", systemImage: "person.crop.circle.fill") }
                .tag(3)
        }
        .tint(ShellColors.accent)
    }

    /// 首页 Tab：恢复会话时转圈，未登录给欢迎页（游客模式），登录后是首页。
    @ViewBuilder
    private var homeTab: some View {
        if shell.isRestoringSession {
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if shell.isLoggedIn {
            HomeView(shell: shell)
        } else {
            NativeWelcomeView(isDark: shell.isDark)
        }
    }

    /// 给每个 Tab 页补上顶部高度，并补回页面底色。
    ///
    /// 用页面内部的 safeAreaInset（不是外层 padding）：滚动视图的 frame 仍然铺满全屏，
    /// 内容会从自定义大标题底下穿过去，玻璃才有东西可以透。
    /// 底部不再做任何预留 —— 系统 TabBar 自己占安全区。
    ///
    /// 底色必须补：TabView 在 iOS 26 会给每一页铺一层不透明底，把最外层的分组灰底盖掉，
    /// 列表卡片就成了「白卡浮在白底上」，看起来像「列表样式全掉了」。
    private func tabPage<Content: View>(_ content: Content, topExtra: CGFloat) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 54 + topExtra)
            }
            .background(ShellColors.background(shell.isDark))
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
            // 加号已挪到系统 TabBar 的底部配件里（iOS 26+）；
            // 只有 iOS 16–25 没有配件 API 时才回退到大标题右侧的 Menu。
            trailingMenu: addMenuInHeader,
            onBack: { ShellBridge.shared.goUp() },
            onTrailing: { ShellBridge.shared.clearFinished() }
        )
    }

    // MARK: - 次级页面

    /// 次级页面：标题、返回按钮、侧滑返回全部由系统导航栏提供。
    private func page(for route: String) -> some View {
        Group {
            if route == "login" {
                NativeLoginView(shell: shell)
            } else if route == "register" {
                NativeRegisterView(shell: shell)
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

    /// 胶囊选项顺序：浅色 / 深色 / 跟随系统，与下标一一对应。
    private let appearanceOrder: [String] = ["light", "dark", "system"]

    var body: some View {
        VStack(spacing: 0) {
            // 外观：浮在页面上的分段胶囊，不套白色行底。
            NativeSegmentedPill(
                options: ["浅色", "深色", "跟随系统"],
                selectedIndex: appearanceOrder.firstIndex(of: shell.appearance) ?? 0,
                isDark: shell.isDark,
                onSelect: { index in
                    ShellBridge.shared.setAppearance(mode: appearanceOrder[index])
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
                    // 走系统权限流程：未决定时弹系统授权框，已决定时跳到系统设置页
                    NotificationPermissionRow(isDark: shell.isDark)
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

                // 只留「关于」：致谢 / 协议 / 隐私政策在「关于」页里已经有了，
                // 两处入口重复，列表也显得啰嗦。
                Section("关于") {
                    row("关于", systemImage: "info.circle.fill") {
                        ShellBridge.shared.openRoute(key: "about")
                    }
                }

                Section {
                    Button("退出登录", role: .destructive) {
                        ShellBridge.shared.logout()
                    }
                }
            }
            .listStyle(.insetGrouped)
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

/// 通知权限行：查询 `UNUserNotificationCenter` 真实状态，点击走系统流程。
///
/// - 未请求过：弹系统授权框（`requestAuthorization`）
/// - 已拒绝 / 已允许：跳 `UIApplication.openSettingsURLString`（系统设置里的本 App 页）
/// 回到前台时重新读一次状态，避免在设置里改完回来还显示旧值。
struct NotificationPermissionRow: View {
    let isDark: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Button(action: handleTap) {
            HStack(spacing: 12) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ShellColors.accent)
                    .frame(width: 26)
                Text("通知")
                    .foregroundColor(ShellColors.label(isDark))
                Spacer()
                Text(statusText)
                    .foregroundColor(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(uiColor: .tertiaryLabel))
            }
        }
        .onAppear(perform: refreshStatus)
        .onChange(of: scenePhase) { phase in
            if phase == .active { refreshStatus() }
        }
    }

    private var statusText: String {
        switch status {
        case .authorized, .provisional, .ephemeral: return "已开启"
        case .denied: return "已关闭"
        case .notDetermined: return "未设置"
        @unknown default: return "未设置"
        }
    }

    private func refreshStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async { status = settings.authorizationStatus }
        }
    }

    private func handleTap() {
        if status == .notDetermined {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in
                refreshStatus()
            }
            return
        }
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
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
        .background(ShellColors.background(shell.isDark))
    }
}
