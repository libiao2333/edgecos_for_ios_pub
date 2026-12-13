package com.edgecos.mobileapp.compose

import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch

/**
 * 原生外壳（SwiftUI）读取的状态快照。
 *
 * 字段刻意只用基础类型：Kotlin 集合/自定义类型在 Swift 侧的映射容易踩坑，
 * 面包屑用 [SEGMENT_SEPARATOR] 拼成一个字符串，由 Swift 侧拆分。
 */
data class ShellState(
    val selectedTab: Int,
    val title: String,
    val isLoggedIn: Boolean,
    val isDark: Boolean,
    val isMainRoute: Boolean,
    val breadcrumb: String,
    val canGoUp: Boolean,
    val hasFinishedTransfers: Boolean,
    /** 当前路由名，与 Swift 侧 `nativeKey()` 约定一致。 */
    val route: String,
    /** 导航栈深度，1 表示停留在主界面。 */
    val routeDepth: Int,
    /** 整个导航栈的路由名，用 [SEGMENT_SEPARATOR] 拼接，Swift 侧据此还原 NavigationStack 的 path。 */
    val routePath: String,
    /** 一次性提示文案，空串表示没有弹窗。 */
    val message: String,
    /** 是否正在展示文件操作面板。 */
    val hasFileAction: Boolean,
    /** 文件操作面板标题（文件名）。 */
    val fileActionTitle: String,
    /** 文件操作面板副标题（大小 · 时间 · 路径）。 */
    val fileActionSubtitle: String,
    /** 目标是否为文件夹（决定是否出现「下载」）。 */
    val fileActionIsDirectory: Boolean,
    /** 登录中（原生登录页据此显示菊花并禁用按钮）。 */
    val isLoggingIn: Boolean,
    /** 登录错误文案，空串表示没有错误。 */
    val loginError: String,
    /** 是否展示工单提交表单。 */
    val showsWorkOrderForm: Boolean,
    /** 是否正在选择支付方式。 */
    val hasPurchaseTarget: Boolean,
    /** 支付面板标题。 */
    val purchaseTitle: String,
    /** 支付面板副标题。 */
    val purchaseSubtitle: String,
    /** 线路偏好文案（设置页展示与切换）。 */
    val linePreference: String,
    /** 未登录且停在首页：由 SwiftUI 画原生欢迎页。 */
    val showsNativeWelcome: Boolean,
    /** 冷启动正在恢复登录态，此刻不要显示欢迎页。 */
    val isRestoringSession: Boolean,
)

private const val SEGMENT_SEPARATOR = "\u0001"
private val TAB_TITLES = listOf("首页", "文件", "传输", "我的")

/**
 * Compose 与 SwiftUI 外壳之间的唯一通道。
 *
 * `AppStore` 只能有一份（登录态、上传队列都在里面），
 * 所以这里持有它，Compose 根与 SwiftUI 外壳共用同一个实例。
 */
object ShellBridge {

    private val scope = MainScope()

    /** 全局唯一的业务状态，Compose 根由 Swift 侧传入。 */
    val store: AppStore = AppStore(scope).also { it.restoreSession() }

    private var job: Job? = null

    /** 订阅状态变化；回调在主线程触发，Swift 侧可直接更新 @Published。 */
    fun observe(listener: (ShellState) -> Unit) {
        listener(current())
        job?.cancel()
        job = scope.launch {
            snapshotFlow { current() }.collect { listener(it) }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
    }

    // ---------- Swift 侧可调用的命令 ----------

    fun selectTab(index: Int) {
        if (index == 0 || store.user != null) store.selectedTab = index
    }

    fun goUp() = store.goUp()

    fun refresh() = store.refreshFiles()

    fun pickAndUpload() = store.pickAndUpload()

    fun mkdir(name: String) = store.mkdir(name)

    fun clearFinished() = store.clearFinishedTransfers()

    fun openLogin() = store.open(Route.Login)

    /** 系统导航栏返回按钮 / 侧滑返回。 */
    fun back() = store.back()

    /** 关闭一次性提示弹窗。 */
    fun dismissMessage() {
        store.actionMessage = null
    }

    /**
     * 工单页导航栏右上角的「新建」。
     *
     * 名字不能以 new 开头：Kotlin/Native 导出到 Objective-C 时会把它当成
     * Objective-C 的 new 家族方法，Swift 侧根本看不到这个成员。
     */
    fun openWorkOrderForm() {
        store.workOrderSubmitShown = true
    }

    /** 按路由名打开次级页面（供原生侧菜单与联调使用）。 */
    fun openRoute(key: String) {
        val route = routeFromKey(key)
        if (route != Route.Main) store.open(route)
    }

    /**
     * 系统 Action Sheet 里选中的文件操作。
     *
     * kind 取值：open / share / direct / download / delete。
     */
    fun fileAction(kind: String) {
        val file = store.fileActionTarget ?: return
        store.fileActionTarget = null
        when (kind) {
            "open" -> {
                store.previewFile = file
                store.open(Route.Preview)
            }
            "share" -> store.shareFile(file)
            "direct" -> store.directLink(file)
            "download" -> store.download(file)
            "delete" -> store.deleteFile(file)
        }
    }

    /** 关闭文件操作面板。 */
    fun dismissFileAction() {
        store.fileActionTarget = null
    }

    /** 原生登录页提交。 */
    fun login(username: String, password: String) {
        store.loginAsync(username, password)
    }

    /** 原生工单表单提交。 */
    fun submitWorkOrder(title: String, content: String, category: String) {
        store.submitWorkOrder(title, content, category)
        store.workOrderSubmitShown = false
    }

    /** 关闭工单表单。 */
    fun dismissWorkOrderForm() {
        store.workOrderSubmitShown = false
    }

    /** 原生支付方式选择：alipay / wxpay。 */
    fun purchase(kind: String) {
        val plan = store.purchaseTarget ?: return
        store.purchaseTarget = null
        store.purchase(plan, kind)
    }

    /** 关闭支付方式选择。 */
    fun dismissPurchase() {
        store.purchaseTarget = null
    }

    /** 设置页：切换深浅色。 */
    fun setDark(enabled: Boolean) {
        store.darkTheme = enabled
    }

    /** 设置页：循环切换线路偏好。 */
    fun cycleLinePreference() {
        val options = listOf("每次询问", "默认 CDN 线路", "默认免费线路")
        val next = (options.indexOf(store.linePreference) + 1) % options.size
        store.linePreference = options[next]
    }

    /** 设置页 / 通用提示。 */
    fun message(text: String) {
        store.actionMessage = text
    }

    /** 退出登录。 */
    fun logout() {
        store.logout()
    }

    /** SwiftUI 外壳把导航栏 / TabBar 占用的高度回传，Compose 内容据此留白。 */
    fun setInsets(top: Double, bottom: Double, listBottom: Double) {
        ChromeInsets.top.value = top.dp
        ChromeInsets.bottom.value = bottom.dp
        ChromeInsets.listBottom.value = listBottom.dp
    }

    // ---------- 快照 ----------

    private fun current(): ShellState {
        val tab = store.selectedTab
        val path = store.currentPath
        val breadcrumb = buildString {
            append("根目录")
            path.trim('/').split('/').filter { it.isNotBlank() }.forEach {
                append(SEGMENT_SEPARATOR)
                append(it)
            }
        }
        val target = store.fileActionTarget
        val subtitle = target?.let { file ->
            val size = if (file.type == "directory") "文件夹" else formatBytes(file.size)
            val time = formatApiTime(file.lastmod).ifBlank { "—" }
            "$size · $time · ${file.filename}"
        }.orEmpty()

        val plan = store.purchaseTarget
        val purchaseSubtitle = plan?.let { item ->
            val duration = if (item.duration == 0L) "永久" else "${item.duration} 个月"
            "存储 ${formatBytes(item.quota)} · 流量 ${formatBytes(item.trafficQuota)} · ¥ ${item.price} · $duration"
        }.orEmpty()

        return ShellState(
            selectedTab = tab,
            title = TAB_TITLES.getOrElse(tab) { "" },
            isLoggedIn = store.user != null,
            isDark = store.darkTheme,
            isMainRoute = store.route == Route.Main,
            breadcrumb = breadcrumb,
            canGoUp = store.pathHistory.isNotEmpty(),
            hasFinishedTransfers = store.transferTasks.any { it.status != TransferStatus.Running },
            route = store.route.nativeKey(),
            routeDepth = store.routeStack.size,
            routePath = store.routeStack.joinToString(SEGMENT_SEPARATOR) { it.nativeKey() },
            message = store.actionMessage.orEmpty(),
            hasFileAction = target != null,
            fileActionTitle = target?.basename.orEmpty(),
            fileActionSubtitle = subtitle,
            fileActionIsDirectory = target?.type == "directory",
            isLoggingIn = store.isLoadingLogin,
            loginError = store.loginError.orEmpty(),
            showsWorkOrderForm = store.workOrderSubmitShown,
            hasPurchaseTarget = plan != null,
            purchaseTitle = plan?.let { "购买 ${it.name}" }.orEmpty(),
            purchaseSubtitle = purchaseSubtitle,
            linePreference = store.linePreference,
            showsNativeWelcome = store.user == null && tab == 0 && store.route == Route.Main &&
                !store.isRestoringSession,
            isRestoringSession = store.isRestoringSession,
        )
    }
}
