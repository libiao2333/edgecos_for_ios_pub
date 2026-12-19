package com.edgecos.mobileapp.compose

import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.snapshots.Snapshot
import com.edgecos.mobileapp.shared.dto.FileNodeDto
import com.edgecos.mobileapp.shared.snapshot.SnapshotCodec
import com.edgecos.mobileapp.shared.snapshot.TransferItemSnapshot
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.isActive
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
    /** 外观模式：light / dark / system。 */
    val appearance: String,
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
    /** 注册提交中（原生注册页据此显示菊花并禁用按钮）。 */
    val isRegistering: Boolean,
    /** 注册错误文案，空串表示没有错误。 */
    val registerError: String,
    /** 是否正在发送邮箱验证码。 */
    val isSendingEmailCode: Boolean,
    /** 邮箱验证码成功发送次数（原生注册页据此重置倒计时）。 */
    val emailCodeSentCount: Int,
    /** 是否展示工单提交表单。 */
    val showsWorkOrderForm: Boolean,
    /** 是否正在选择支付方式。 */
    val hasPurchaseTarget: Boolean,
    /** 支付面板标题。 */
    val purchaseTitle: String,
    /** 支付面板副标题。 */
    val purchaseSubtitle: String,
    /** 覆盖确认弹窗的文件名（空串表示无弹窗）。 */
    val uploadConflictName: String,
    /** 预览线路偏好文案（设置页展示与切换）。 */
    val previewLine: String,
    /** 下载线路偏好文案（与预览线路是两个独立设置）。 */
    val downloadLine: String,
    /** 未登录且停在首页：由 SwiftUI 画原生欢迎页。 */
    val showsNativeWelcome: Boolean,
    /** 冷启动正在恢复登录态，此刻不要显示欢迎页。 */
    val isRestoringSession: Boolean,
    /** 冷启动恢复登录态的最近一次结果（诊断用）。 */
    val restoreStatus: String,
    /**
     * 列表数据的版本号。
     *
     * 原生页面是「拉取式」的：只在 onAppear 拉一次 JSON，换目录 / 上传 / 删除后就过期了。
     * 这里把业务数据揉成一个滚动哈希，任何字段变化都会让它变号，Swift 侧
     * `onChange(of: dataRevision)` 重新拉一次 JSON 即可。
     */
    val dataRevision: Int,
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
            // 移除常驻 Compose 宿主后，没有 Recomposer 驱动全局快照帧，mutableState 的写入
            // 不会自动派发 apply 通知，snapshotFlow 将永远收不到后续状态。这里定时泵一次
            // sendApplyNotifications()（约 30fps），保证 Kotlin 侧任何状态变更都能推给 Swift。
            val ticker = launch {
                while (isActive) {
                    Snapshot.sendApplyNotifications()
                    delay(32)
                }
            }
            try {
                snapshotFlow { current() }.collect { listener(it) }
            } finally {
                ticker.cancel()
            }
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

    /** 原生注册页：发送邮箱验证码。 */
    fun sendEmailCode(email: String) {
        store.sendEmailCodeAsync(email)
    }

    /** 原生注册页：提交注册。 */
    fun register(username: String, email: String, code: String, password: String) {
        store.registerAsync(username, email, code, password)
    }

    /** 清空注册错误文案。 */
    fun clearRegisterError() {
        store.clearRegisterError()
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

    /**
     * 原生工单详情页回复。
     *
     * 注意方法名不要以 `new` 开头：Kotlin/Native 会把它当 ObjC 的 init 家族，Swift 侧不可见。
     */
    fun replyWorkOrder(id: Long, content: String) {
        store.replyWorkOrder(id, content)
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

    /** 覆盖确认弹窗回调：确认是否覆盖原文件。 */
    fun confirmUploadConflict(overwrite: Boolean) {
        store.confirmUploadConflict(overwrite)
    }

    /** 设置页：切换外观模式（light / dark / system）。 */
    fun setAppearance(mode: String) {
        store.setAppearance(mode)
    }

    /** 设置页：切换深浅色（兼容旧调用；true=深色，false=浅色）。 */
    fun setDark(enabled: Boolean) {
        store.setAppearance(if (enabled) "dark" else "light")
    }

    /** 设置页：循环切换预览线路偏好。 */
    fun cyclePreviewLine() {
        val options = AppStore.LINE_OPTIONS
        val next = (options.indexOf(store.previewLinePreference) + 1) % options.size
        store.setPreviewLine(options[next])
    }

    /** 设置页：循环切换下载线路偏好。 */
    fun cycleDownloadLine() {
        val options = AppStore.LINE_OPTIONS
        val next = (options.indexOf(store.downloadLinePreference) + 1) % options.size
        store.setDownloadLine(options[next])
    }

    /** 设置页 / 通用提示。 */
    fun message(text: String) {
        store.actionMessage = text
    }

    /** 退出登录。 */
    fun logout() {
        store.logout()
    }

    // ---------- 原生页面的动作通道 ----------
    //
    // 原生模式下的文件列表是 SwiftUI 画的，Compose 的点击回调不会触发，
    // 所以「进目录 / 打开文件 / 长按操作」必须由 Swift 主动调用。
    // 参数用 id（FileNodeDto.id 是字符串），避免路径拼接歧义。

    /** 进入文件夹（只对 directory 生效）。 */
    fun openDirectory(id: String) {
        val file = store.files.firstOrNull { it.id == id } ?: return
        if (file.type != "directory") return
        store.enterDirectory(file)
    }

    /** 打开文件预览页（首页「最近文件」与分享管理里的条目也能用）。 */
    fun openFile(id: String) {
        val file = findFile(id) ?: return
        store.previewFile = file
        store.open(Route.Preview)
    }

    /**
     * 直接对某个文件执行操作，不经过系统 Action Sheet。
     *
     * 给 SwiftUI 的 `contextMenu` 用：contextMenu 本身就是一层系统菜单，
     * 再弹一层 Action Sheet 会双菜单。kind 取值与 [fileAction] 一致。
     */
    fun fileActionOn(id: String, kind: String) {
        val file = findFile(id) ?: return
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

    /** 分享管理页：取消某条分享。 */
    fun closeShareOn(id: String) {
        val file = store.sharedFiles.firstOrNull { it.id == id } ?: return
        store.closeShare(file)
    }

    /** 套餐页：选中套餐后由 SwiftUI 弹系统支付方式选择。 */
    fun choosePlan(id: Long) {
        store.purchaseTarget = store.plans.firstOrNull { it.id == id }
    }

    /** 订单页：取消待支付订单。 */
    fun cancelOrderOn(tradeNo: String) {
        val order = store.orders?.list?.firstOrNull { it.tradeNo == tradeNo } ?: return
        store.cancelOrder(order)
    }

    /** 公告页：把一条公告标记为已读。 */
    fun readAnnouncement(id: Long) = store.markAnnouncementRead(id)

    /** 预览页：用直链打开当前文件。 */
    fun previewDirectLink() {
        store.previewFile?.let { store.directLink(it) }
    }

    /** 预览页：为当前文件创建分享。 */
    fun previewShare() {
        store.previewFile?.let { store.shareFile(it) }
    }

    // 原生页面的下拉刷新 / 首次进入触发；名字不能以 new 开头。
    fun refreshHome() = store.refreshHome()

    fun refreshPlans() = store.refreshPlans()

    fun refreshOrders() = store.refreshOrders()

    fun refreshAnnouncements() = store.refreshAnnouncements()

    fun refreshWorkOrders() = store.refreshWorkOrders()

    fun refreshShares() = store.refreshSharedFiles()

    fun refreshFileList() = store.refreshFiles()

    // ---------- JSON 快照（Swift 侧拉取列表数据） ----------

    fun homeJson(): String = SnapshotCodec.home(
        summary = store.summary,
        quota = store.quota,
        recent = store.recentFiles,
        loading = store.isLoadingHome,
        error = store.homeError,
    )

    fun filesJson(): String = SnapshotCodec.files(
        items = store.files,
        loading = store.isLoadingFiles,
        error = store.filesError,
    )

    fun planJson(): String = SnapshotCodec.plan(
        me = store.myPlan,
        plans = store.plans,
        loading = store.isLoadingBilling,
        error = store.billingError,
    )

    fun ordersJson(): String = SnapshotCodec.orders(
        items = store.orders?.list ?: emptyList(),
        summary = store.orders?.summary,
        loading = store.isLoadingBilling,
        error = store.billingError,
    )

    fun announcementsJson(): String = SnapshotCodec.announcements(
        items = store.announcements,
        loading = store.isLoadingAnnouncements,
        error = store.announcementsError,
    )

    fun workOrdersJson(): String = SnapshotCodec.workOrders(
        items = store.workOrders,
        loading = store.isLoadingWorkOrders,
        error = store.workOrdersError,
    )

    fun sharesJson(): String = SnapshotCodec.shares(
        items = store.sharedFiles,
        loading = store.isLoadingShared,
        error = store.sharedError,
    )

    fun profileJson(): String = SnapshotCodec.profile(
        user = store.user,
        me = store.myPlan,
        loading = store.isLoadingBilling,
        error = store.billingError,
    )

    fun transferJson(): String = SnapshotCodec.transfers(
        items = store.transferTasks.map { task ->
            TransferItemSnapshot(
                id = task.id,
                fileName = task.fileName,
                direction = if (task.direction == TransferDirection.Upload) "upload" else "download",
                status = when (task.status) {
                    TransferStatus.Running -> "running"
                    TransferStatus.Success -> "success"
                    TransferStatus.Failed -> "failed"
                },
                progress = task.progress.toDouble(),
                message = task.message,
                size = task.size,
            )
        },
        loading = false,
        error = null,
    )

    /** 传输队列在本地维护，下拉刷新只需要把最新的进度推一次即可。 */
    fun refreshTransfers() {
        // 进度由 Kotlin 侧的协程实时写入 mutableState，自然会触发 dataRevision；
        // 这里保留一个入口给下拉刷新，避免 Swift 侧分支判断。
    }

    fun previewJson(): String = SnapshotCodec.preview(store.previewFile)

    /** 三个列表里的同一条文件都算（首页最近文件、文件页、分享管理各自持有副本）。 */
    private fun findFile(id: String): FileNodeDto? =
        store.files.firstOrNull { it.id == id }
            ?: store.recentFiles.firstOrNull { it.id == id }
            ?: store.sharedFiles.firstOrNull { it.id == id }
            ?: store.previewFile?.takeIf { it.id == id }

    // ---------- 快照 ----------

    /**
     * 列表数据的版本号。
     *
     * 用滚动哈希而不是「改动点 +1」：AppStore 里的数据被十几个方法改（上传、删除、
     * 分享、下单…），逐个补计数一定会漏；直接对数据本身取哈希则天然覆盖所有路径。
     * 只参与哈希、不参与渲染，代价是每次快照多一次 O(n) 遍历（列表都很小）。
     */
    private fun revisionOf(): Int {
        var hash = 17

        fun mixInt(value: Int) {
            hash = hash * 31 + value
        }

        fun mixText(value: String?) {
            hash = hash * 31 + (value?.hashCode() ?: 0)
        }

        fun mixBool(value: Boolean) {
            mixInt(if (value) 1 else 0)
        }

        fun mixFiles(items: List<FileNodeDto>) {
            mixInt(items.size)
            items.forEach { file ->
                mixText(file.id)
                mixText(file.basename)
                mixText(file.lastmod)
                mixText(file.activeShare?.shareId)
            }
        }

        mixText(store.currentPath)
        mixInt(store.pathHistory.size)
        mixFiles(store.files)
        mixFiles(store.recentFiles)
        mixFiles(store.sharedFiles)
        mixText(store.previewFile?.id)
        mixText(store.quota?.used)
        mixText(store.summary?.fileCount?.toString())
        mixText(store.myPlan?.plan?.name)
        mixText(store.myPlan?.used)
        mixInt(store.plans.size)
        mixInt(store.orders?.list?.size ?: -1)
        store.orders?.list?.forEach {
            mixText(it.tradeNo)
            mixText(it.status)
        }
        mixInt(store.announcements.size)
        store.announcements.forEach {
            mixText(it.createdAt)
            mixBool(it.isRead)
        }
        mixInt(store.workOrders.size)
        store.workOrders.forEach {
            mixText(it.status)
            mixInt(it.WorkOrderReplies?.size ?: -1)
        }
        mixInt(store.transferTasks.size)
        store.transferTasks.forEach { task ->
            mixText(task.id)
            mixInt((task.progress * 1000).toInt())
            mixText(task.status.name)
            mixText(task.message)
        }
        mixBool(store.isLoadingHome)
        mixBool(store.isLoadingFiles)
        mixBool(store.isLoadingBilling)
        mixBool(store.isLoadingAnnouncements)
        mixBool(store.isLoadingWorkOrders)
        mixBool(store.isLoadingShared)
        mixText(store.homeError)
        mixText(store.filesError)
        mixText(store.billingError)
        mixText(store.announcementsError)
        mixText(store.workOrdersError)
        mixText(store.sharedError)
        mixText(store.currentPath)
        return hash
    }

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
            appearance = store.appearance,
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
            isRegistering = store.isLoadingRegister,
            registerError = store.registerError.orEmpty(),
            isSendingEmailCode = store.isSendingEmailCode,
            emailCodeSentCount = store.emailCodeSentCount,
            showsWorkOrderForm = store.workOrderSubmitShown,
            hasPurchaseTarget = plan != null,
            purchaseTitle = plan?.let { "购买 ${it.name}" }.orEmpty(),
            purchaseSubtitle = purchaseSubtitle,
            uploadConflictName = store.uploadConflictName.orEmpty(),
            previewLine = store.previewLinePreference,
            downloadLine = store.downloadLinePreference,
            showsNativeWelcome = store.user == null && tab == 0 && store.route == Route.Main &&
                !store.isRestoringSession,
            isRestoringSession = store.isRestoringSession,
            restoreStatus = store.restoreStatus,
            dataRevision = revisionOf(),
        )
    }
}
