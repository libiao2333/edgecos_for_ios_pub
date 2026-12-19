package com.edgecos.mobileapp.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import com.edgecos.mobileapp.data.remote.KtorEdgeApi
import com.edgecos.mobileapp.shared.dto.AnnouncementDto
import com.edgecos.mobileapp.shared.dto.CaptchaData
import com.edgecos.mobileapp.shared.dto.CaptchaPrecheckRequest
import com.edgecos.mobileapp.shared.dto.DeleteRequest
import com.edgecos.mobileapp.shared.dto.DirectLinkCreateRequest
import com.edgecos.mobileapp.shared.dto.FileNodeDto
import com.edgecos.mobileapp.shared.dto.FileSummaryDto
import com.edgecos.mobileapp.shared.dto.LoginRequest
import com.edgecos.mobileapp.shared.dto.SendEmailCodeRequest
import com.edgecos.mobileapp.shared.dto.MkdirRequest
import com.edgecos.mobileapp.shared.dto.MultipartAbortRequest
import com.edgecos.mobileapp.shared.dto.MultipartCompleteRequest
import com.edgecos.mobileapp.shared.dto.MultipartInitRequest
import com.edgecos.mobileapp.shared.dto.MultipartPart
import com.edgecos.mobileapp.shared.dto.MultipartUrlsRequest
import com.edgecos.mobileapp.shared.dto.MyPlanResponse
import com.edgecos.mobileapp.shared.dto.OrderDto
import com.edgecos.mobileapp.shared.dto.OrdersResponse
import com.edgecos.mobileapp.shared.dto.PlanDto
import com.edgecos.mobileapp.shared.dto.QuotaResponse
import com.edgecos.mobileapp.shared.dto.RegisterRequest
import com.edgecos.mobileapp.shared.dto.ShareCreateRequest
import com.edgecos.mobileapp.shared.dto.UploadCompleteRequest
import com.edgecos.mobileapp.shared.dto.UploadInstantCompleteRequest
import com.edgecos.mobileapp.shared.dto.UserDto
import com.edgecos.mobileapp.shared.dto.WorkOrderDto
import com.edgecos.mobileapp.shared.dto.WorkOrderReplyRequest
import com.edgecos.mobileapp.shared.dto.WorkOrderSubmitRequest
import com.edgecos.mobileapp.domain.error.EdgeError
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** >100MB 走分片上传；阈值与 API 契约一致。 */
private const val MULTIPART_THRESHOLD = 100L * 1024 * 1024

/** 分片大小：8MB。 */
private const val MULTIPART_PART_SIZE = 8 * 1024 * 1024

/** 单次取分片地址的批次上限。 */
private const val MULTIPART_URL_BATCH = 100

/** 与 Android `RootNav` 的次级路由一一对应。 */
enum class Route {
    Main,
    Login,
    Register,
    Plan,
    Wallet,
    WorkOrder,
    Announcements,
    ShareManagement,
    Orders,
    Settings,
    About,
    Oss,
    LegalAgreement,
    LegalPrivacy,
    Preview,
}

/** 路由在 SwiftUI 导航栈里的标识，两端必须保持一致。 */
internal fun Route.nativeKey(): String = when (this) {
    Route.Main -> "main"
    Route.Login -> "login"
    Route.Register -> "register"
    Route.Plan -> "plan"
    Route.Wallet -> "wallet"
    Route.WorkOrder -> "work-order"
    Route.Announcements -> "announcements"
    Route.ShareManagement -> "share-management"
    Route.Orders -> "orders"
    Route.Settings -> "settings"
    Route.About -> "about"
    Route.Oss -> "oss"
    Route.LegalAgreement -> "legal-agreement"
    Route.LegalPrivacy -> "legal-privacy"
    Route.Preview -> "preview"
}

internal fun routeFromKey(key: String): Route =
    Route.values().firstOrNull { it.nativeKey() == key } ?: Route.Main

/**
 * 全 App 共用一个 [KtorEdgeApi]：Ktor 的 HttpCookies 在内存中维护登录 Cookie，
 * 每次新建实例都会丢失登录态。
 */
internal object ApiHolder {
    val api: KtorEdgeApi by lazy { KtorEdgeApi() }
}

/** 传输方向。 */
enum class TransferDirection { Upload, Download }

/** 传输任务状态。 */
enum class TransferStatus { Running, Success, Failed }

/**
 * 一条传输任务（上传 / 下载）。
 *
 * 字段使用 Compose 的 [mutableStateOf]，上传协程直接更新即可驱动进度条重绘。
 */
class TransferTask(
    val id: String,
    val fileName: String,
    val direction: TransferDirection,
    val size: Long,
) {
    var progress by mutableStateOf(0f)
    var status by mutableStateOf(TransferStatus.Running)
    var message by mutableStateOf<String?>(null)
}

/**
 * Compose 版的「ServiceLocator + ViewModel」：集中持有登录态、导航栈与所有页面数据。
 *
 * 所有页面共用同一份状态，切 Tab / 进出次级页面都不需要重新登录。
 */
class AppStore(private val scope: CoroutineScope) {

    val api: KtorEdgeApi get() = ApiHolder.api

    // ---------- 登录态 ----------
    var user by mutableStateOf<UserDto?>(null)
        private set
    var isLoadingLogin by mutableStateOf(false)
        private set
    var loginError by mutableStateOf<String?>(null)
        private set

    // ---------- 注册 ----------
    var isLoadingRegister by mutableStateOf(false)
        private set
    var registerError by mutableStateOf<String?>(null)
        private set
    var isSendingEmailCode by mutableStateOf(false)
        private set
    var emailCodeSentCount by mutableStateOf(0)
        private set

    /** 冷启动正在用保存的 Cookie 恢复登录态（此时先别显示欢迎页）。 */
    var isRestoringSession by mutableStateOf(false)
    /** 冷启动恢复登录态的最近一次结果，仅用于「设置 → 关于 → 诊断」定位登录问题。 */
    var restoreStatus by mutableStateOf("尚未触发恢复")
        private set

    // ---------- 导航 ----------
    var routeStack by mutableStateOf<List<Route>>(listOf(Route.Main))
        private set
    val route: Route get() = routeStack.last()

    /** 0=首页 1=文件 2=传输 3=我的（与 Android 四个 Tab 顺序一致）。 */
    var selectedTab by mutableStateOf(0)

    /** 文件预览页当前文件。 */
    var previewFile by mutableStateOf<FileNodeDto?>(null)

    /**
     * 文件操作的目标文件。
     *
     * Compose 模式下由自绘弹窗消费；原生模式下由 SwiftUI 的
     * `confirmationDialog`（系统 Action Sheet）消费。
     */
    var fileActionTarget by mutableStateOf<FileNodeDto?>(null)

    fun open(route: Route) {
        if (routeStack.last() != route) routeStack = routeStack + route
        if (route == Route.Register) registerError = null
    }

    fun back() {
        if (routeStack.size > 1) routeStack = routeStack.dropLast(1)
    }

    fun goMain(tab: Int = selectedTab) {
        routeStack = listOf(Route.Main)
        selectedTab = tab
    }

    // ---------- 首页 ----------
    var summary by mutableStateOf<FileSummaryDto?>(null)
        private set
    var quota by mutableStateOf<QuotaResponse?>(null)
        private set
    var recentFiles by mutableStateOf<List<FileNodeDto>>(emptyList())
        private set
    var isLoadingHome by mutableStateOf(false)
        private set
    var homeError by mutableStateOf<String?>(null)
        private set

    // ---------- 文件 ----------
    var files by mutableStateOf<List<FileNodeDto>>(emptyList())
        private set
    var currentPath by mutableStateOf("/")
        private set
    var pathHistory by mutableStateOf<List<String>>(emptyList())
        private set
    var isLoadingFiles by mutableStateOf(false)
        private set
    var filesError by mutableStateOf<String?>(null)
        private set

    // ---------- 套餐 / 订单 ----------
    var myPlan by mutableStateOf<MyPlanResponse?>(null)
        private set
    var plans by mutableStateOf<List<PlanDto>>(emptyList())
        private set
    var orders by mutableStateOf<OrdersResponse?>(null)
        private set
    var isLoadingBilling by mutableStateOf(false)
        private set
    var billingError by mutableStateOf<String?>(null)
        private set

    // ---------- 公告 / 工单 / 分享 ----------
    var announcements by mutableStateOf<List<AnnouncementDto>>(emptyList())
        private set
    var isLoadingAnnouncements by mutableStateOf(false)
        private set
    var announcementsError by mutableStateOf<String?>(null)
        private set

    var workOrders by mutableStateOf<List<WorkOrderDto>>(emptyList())
        private set
    var isLoadingWorkOrders by mutableStateOf(false)
        private set
    var workOrdersError by mutableStateOf<String?>(null)
        private set

    var sharedFiles by mutableStateOf<List<FileNodeDto>>(emptyList())
        private set
    var isLoadingShared by mutableStateOf(false)
        private set
    var sharedError by mutableStateOf<String?>(null)
        private set

    // ---------- 设置 ----------

    /**
     * 外观模式：`"light"` / `"dark"` / `"system"`（跟随系统）。
     *
     * 持久化在 [AppPreferences]，冷启动读回；旧版本没有外观字段，默认 `"light"`，
     * 与旧默认 `darkTheme = false` 的浅色观感保持一致。
     */
    var appearance by mutableStateOf(loadAppearancePreference())

    /** 预览（播放）线路偏好，与下载线路是两件事，不能共用一个字段。 */
    var previewLinePreference by mutableStateOf(loadLinePreference(KEY_PREVIEW_LINE))

    /** 下载线路偏好。 */
    var downloadLinePreference by mutableStateOf(loadLinePreference(KEY_DOWNLOAD_LINE))

    /**
     * Compose 主题用的深浅色开关，由 [appearance] 派生。
     *
     * 保留这个布尔属性是为了兼容现有 Compose 设置页与 `EdgeTheme(dark = ...)` 调用；
     * 直接赋值会落到 light / dark 两种外观并持久化（无法表达「跟随系统」）。
     */
    var darkTheme: Boolean
        get() = appearance == "dark"
        set(value) = setAppearance(if (value) "dark" else "light")

    /** 设置外观模式（light / dark / system），校验通过后持久化并同步深浅色。 */
    fun setAppearance(mode: String) {
        if (mode !in APPEARANCE_OPTIONS) return
        appearance = mode
        writeAppPreference(KEY_APPEARANCE, mode)
    }

    /** 设置预览线路偏好，校验通过后持久化。 */
    fun setPreviewLine(value: String) {
        if (value !in LINE_OPTIONS) return
        previewLinePreference = value
        writeAppPreference(KEY_PREVIEW_LINE, value)
    }

    /** 设置下载线路偏好，校验通过后持久化。 */
    fun setDownloadLine(value: String) {
        if (value !in LINE_OPTIONS) return
        downloadLinePreference = value
        writeAppPreference(KEY_DOWNLOAD_LINE, value)
    }

    /** 工单提交弹窗：SwiftUI 原生导航栏的「新建」按钮也通过这里唤起。 */
    var workOrderSubmitShown by mutableStateOf(false)

    /**
     * 待购买的套餐。
     *
     * Compose 模式下由自绘弹窗消费；原生模式下由 SwiftUI 的
     * `confirmationDialog`（系统支付方式选择）消费。
     */
    var purchaseTarget by mutableStateOf<PlanDto?>(null)

    /** 覆盖确认弹窗：待确认覆盖的文件名；null 表示无弹窗。 */
    var uploadConflictName by mutableStateOf<String?>(null)
        private set

    private var uploadConflictDecision: CompletableDeferred<Boolean>? = null

    // ---------- 传输任务 ----------
    var transferTasks by mutableStateOf<List<TransferTask>>(emptyList())
        private set

    /** 通用一次性提示（弹窗展示）。 */
    var actionMessage by mutableStateOf<String?>(null)

    // ==================== 登录 / 登出 ====================

    suspend fun login(username: String, password: String): Boolean {
        if (username.isBlank() || password.isEmpty()) {
            loginError = "请输入用户名和密码"
            return false
        }
        isLoadingLogin = true
        loginError = null
        return try {
            user = api.login(LoginRequest(username.trim(), password)).user
            goMain(0)
            loadHome()
            loadFiles("/")
            loadMyPlan()
            true
        } catch (e: Throwable) {
            loginError = describeError(e)
            false
        } finally {
            isLoadingLogin = false
        }
    }

    fun loginAsync(username: String, password: String) {
        scope.launch { login(username, password) }
    }

    /**
     * 冷启动恢复登录态。
     *
     * 后端用 httpOnly Cookie 维持会话，Cookie 已由 `PersistentCookieStorage` 从磁盘读回，
     * 这里用 `user/profile` 验证一次：成功就直接进已登录状态。
     *
     * 只有服务端明确判定「会话失效」（[EdgeError.AuthExpired]，401 + AUTH_*）才清掉本地 Cookie；
     * 断网、超时、5xx、解析失败都必须保留，否则一次弱网冷启动就会把登录态永久销毁
     * —— 这正是「用着好好的，某天打开就要求重新登录」的来源。
     */
    fun restoreSession() {
        if (!com.edgecos.mobileapp.data.remote.SessionCookie.restore()) {
            restoreStatus = "无缓存 Cookie，跳过恢复"
            return
        }
        isRestoringSession = true
        restoreStatus = "恢复中…"
        scope.launch {
            try {
                // 弱网冷启动时 user/profile 可能直接超时或 5xx：那不是会话失效，
                // 重试两次再放弃，Cookie 始终留在磁盘上；只有真正 401 才清。
                var attempt = 0
                var lastError: Throwable? = null
                while (user == null) {
                    try {
                        user = api.getUserProfile().user
                        lastError = null
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        lastError = e
                        if (e is EdgeError.AuthExpired) {
                            com.edgecos.mobileapp.data.remote.SessionCookie.clear()
                            restoreStatus = "服务端判定会话失效(401)，已清缓存"
                            break
                        }
                        if (attempt >= 2) break
                        attempt++
                        delay(800L)
                    }
                }
                val cookieInfo = com.edgecos.mobileapp.data.remote.SessionCookie.diagnostic()
                if (user != null) {
                    restoreStatus = "恢复成功（$cookieInfo）"
                } else if (lastError != null) {
                    restoreStatus = "恢复失败（$cookieInfo）: " + describeError(lastError).take(160)
                } else {
                    restoreStatus = "恢复失败（$cookieInfo）：未知原因"
                }
            } finally {
                isRestoringSession = false
            }
            // 首屏数据拉取失败只影响内容，不影响登录态
            if (user != null) {
                loadHome()
                loadFiles("/")
                loadMyPlan()
            }
        }
    }

    fun logout() {
        com.edgecos.mobileapp.data.remote.SessionCookie.clear()
        user = null
        routeStack = listOf(Route.Main)
        selectedTab = 0
        files = emptyList()
        currentPath = "/"
        pathHistory = emptyList()
        summary = null
        quota = null
        recentFiles = emptyList()
        myPlan = null
        plans = emptyList()
        orders = null
        announcements = emptyList()
        workOrders = emptyList()
        sharedFiles = emptyList()
        previewFile = null
        homeError = null
        filesError = null
        loginError = null
    }

    // ==================== 首页 ====================

    suspend fun loadHome() {
        if (user == null) return
        isLoadingHome = true
        homeError = null
        try {
            val rootFiles = api.listFiles("/")
            summary = api.getFilesSummary()
            quota = api.getUserQuota()
            recentFiles = rootFiles
                .filter { it.type == "file" }
                .sortedByDescending { it.lastmod }
                .take(3)
        } catch (e: Throwable) {
            homeError = describeError(e)
        } finally {
            isLoadingHome = false
        }
    }

    fun refreshHome() {
        scope.launch { loadHome() }
    }

    // ==================== 文件 ====================

    suspend fun loadFiles(path: String) {
        if (user == null) return
        isLoadingFiles = true
        filesError = null
        try {
            files = api.listFiles(path)
            currentPath = path
        } catch (e: Throwable) {
            filesError = describeError(e)
        } finally {
            isLoadingFiles = false
        }
    }

    fun refreshFiles() {
        scope.launch { loadFiles(currentPath) }
    }

    fun enterDirectory(item: FileNodeDto) {
        if (item.type != "directory") return
        pathHistory = pathHistory + currentPath
        scope.launch { loadFiles(joinPath(currentPath, item.basename)) }
    }

    fun goUp() {
        val previous = pathHistory.lastOrNull() ?: return
        pathHistory = pathHistory.dropLast(1)
        scope.launch { loadFiles(previous) }
    }

    fun mkdir(name: String) {
        if (name.isBlank()) return
        scope.launch {
            try {
                api.mkdir(MkdirRequest(joinPath(currentPath, name.trim())))
                actionMessage = "文件夹已创建"
                loadFiles(currentPath)
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    fun deleteFile(item: FileNodeDto) {
        scope.launch {
            try {
                api.delete(DeleteRequest(path = item.filename, id = item.id))
                actionMessage = "已删除「${item.basename}」"
                loadFiles(currentPath)
                loadHome()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    fun shareFile(item: FileNodeDto) {
        scope.launch {
            try {
                val response = api.createShare(
                    ShareCreateRequest(
                        fileId = item.id,
                        filePath = item.filename,
                        fileName = item.basename,
                        expirationType = "permanent",
                    ),
                )
                val code = response.activeShare?.extractionCode
                actionMessage = buildString {
                    append("分享链接：https://user.edgecos.com/s/")
                    append(response.shareId)
                    if (code != null) append("\n提取码：$code")
                }
                loadFiles(currentPath)
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    fun directLink(item: FileNodeDto) {
        scope.launch {
            try {
                val response = api.generateDirectLink(
                    DirectLinkCreateRequest(fileId = item.id, filePath = item.filename),
                )
                actionMessage = "直链：${response.directUrl}"
                openExternalUrl(response.directUrl)
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    // ==================== 上传 ====================

    /** 打开系统文件选择器（多选）并上传到当前目录，单文件失败不影响后续文件。 */
    fun pickAndUpload() {
        if (user == null) {
            actionMessage = "请先登录"
            return
        }
        scope.launch {
            val files = try {
                pickFilesForUpload()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
                emptyList()
            }
            files.forEach { uploadFile(it) }
        }
    }

    /** 上传流程：冲突检查 → 流式直传（≤100MB）或分片上传（>100MB）→ 完成回调。 */
    private fun uploadFile(picked: PickedFile) {
        val size = picked.size
        if (size <= 0L) {
            actionMessage = "无法读取文件"
            picked.cleanup()
            return
        }
        val targetPath = currentPath
        val task = TransferTask(
            id = randomRequestId(),
            fileName = picked.name,
            direction = TransferDirection.Upload,
            size = size,
        )
        transferTasks = transferTasks + task

        scope.launch {
            try {
                task.status = TransferStatus.Running
                val hash = "sha256:${sha256HexStream(size, picked.readChunk)}:$size"

                // 上传前冲突检查：同名文件夹直接失败；同名文件弹系统确认询问是否覆盖。
                val conflict = api.checkUploadConflict(picked.name, targetPath)
                var overwrite = false
                if (conflict.exists) {
                    if (conflict.isFolder) {
                        task.status = TransferStatus.Failed
                        task.message = "已存在同名文件夹，无法上传"
                        actionMessage = "已存在同名文件夹，无法上传"
                        return@launch
                    }
                    val confirmed = askOverwrite(picked.name)
                    if (!confirmed) {
                        task.status = TransferStatus.Failed
                        task.message = "已取消上传"
                        return@launch
                    }
                    overwrite = true
                }

                if (size > MULTIPART_THRESHOLD) {
                    uploadMultipart(picked, task, targetPath, size, hash, overwrite)
                } else {
                    uploadSingle(picked, task, targetPath, size, hash, overwrite)
                }
                task.progress = 1f
                task.status = TransferStatus.Success
                loadFiles(targetPath)
                loadHome()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                task.status = TransferStatus.Failed
                task.message = describeError(e)
            } finally {
                picked.cleanup()
            }
        }
    }

    /** ≤100MB：拿 Token → 流式 PUT 到 OSS → 完成回调。 */
    private suspend fun uploadSingle(
        picked: PickedFile,
        task: TransferTask,
        targetPath: String,
        size: Long,
        hash: String,
        overwrite: Boolean,
    ) {
        val token = api.getUploadToken(picked.name, size, targetPath, hash, overwrite)
        if (token.instant) {
            api.uploadInstantComplete(
                UploadInstantCompleteRequest(picked.name, targetPath, size, hash, overwrite),
            )
            return
        }
        val putUrl = token.url ?: error("服务端未返回上传地址")
        val key = token.key ?: error("服务端未返回 OSS key")
        api.uploadStream(
            putUrl = putUrl,
            size = size,
            contentType = guessContentType(picked.name),
            onProgress = { sent, total ->
                if (total > 0L) {
                    task.progress = (sent.toFloat() / total.toFloat()).coerceIn(0f, 1f)
                }
            },
            readChunk = picked.readChunk,
        )
        api.uploadComplete(
            UploadCompleteRequest(key, picked.name, targetPath, size, hash, overwrite),
        )
    }

    /** >100MB：初始化分片 → 分批取地址 → 逐片上传 → 合并 → 完成回调。 */
    private suspend fun uploadMultipart(
        picked: PickedFile,
        task: TransferTask,
        targetPath: String,
        size: Long,
        hash: String,
        overwrite: Boolean,
    ) {
        val init = api.multipartInit(
            MultipartInitRequest(picked.name, size, targetPath, hash, overwrite),
        )
        if (init.instant) {
            api.uploadInstantComplete(
                UploadInstantCompleteRequest(picked.name, targetPath, size, hash, overwrite),
            )
            return
        }
        val uploadId = init.uploadId ?: error("服务端未返回分片上传 ID")
        val key = init.key ?: error("服务端未返回 OSS key")

        val partSize = MULTIPART_PART_SIZE
        val partCount = ((size + partSize - 1) / partSize).toInt()
        val parts = mutableListOf<MultipartPart>()
        var completedBytes = 0L

        try {
            var partIndex = 1
            while (partIndex <= partCount) {
                val batchEnd = minOf(partIndex + MULTIPART_URL_BATCH - 1, partCount)
                val batch = (partIndex..batchEnd).toList()
                val urls = api.multipartUrls(MultipartUrlsRequest(uploadId, key, batch))
                for (number in batch) {
                    val url = urls.urls[number.toString()] ?: error("服务端未返回分片 $number 的上传地址")
                    val offset = (number - 1).toLong() * partSize
                    val length = minOf(partSize, size - offset).toInt()
                    val partBytes = readSlice(picked.readChunk, offset, length)
                    val etag = api.uploadRawWithEtag(url, partBytes, onProgress = { sent, total ->
                        val within = if (total > 0L) sent.toFloat() / total.toFloat() else 0f
                        task.progress = ((completedBytes + within * partBytes.size) / size)
                            .toFloat().coerceIn(0f, 1f)
                    })
                    if (!etag.isNullOrEmpty()) {
                        parts.add(MultipartPart(ETag = etag, PartNumber = number))
                    }
                    completedBytes += length
                }
                partIndex = batchEnd + 1
            }
            api.multipartComplete(MultipartCompleteRequest(uploadId, key, parts.ifEmpty { null }))
        } catch (e: Throwable) {
            runCatching { api.multipartAbort(MultipartAbortRequest(uploadId, key)) }
            throw e
        }
        api.uploadComplete(
            UploadCompleteRequest(key, picked.name, targetPath, size, hash, overwrite),
        )
    }

    /** 把一个分片从流式来源读满；读不足时按实际长度返回。 */
    private fun readSlice(
        readChunk: (offset: Long, maxLength: Int) -> ByteArray?,
        offset: Long,
        length: Int,
    ): ByteArray {
        val out = ByteArray(length)
        var filled = 0
        var current = offset
        while (filled < length) {
            val chunk = readChunk(current, length - filled) ?: break
            if (chunk.isEmpty()) break
            val take = minOf(chunk.size, length - filled)
            chunk.copyInto(out, filled, 0, take)
            filled += take
            current += take
        }
        return if (filled == length) out else out.copyOf(filled)
    }

    /** 按扩展名猜 ContentType；不确定时回退二进制流。 */
    private fun guessContentType(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        return when (ext) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "gif" -> "image/gif"
            "webp" -> "image/webp"
            "heic" -> "image/heic"
            "bmp" -> "image/bmp"
            "svg" -> "image/svg+xml"
            "mp4" -> "video/mp4"
            "mov" -> "video/quicktime"
            "webm" -> "video/webm"
            "mp3" -> "audio/mpeg"
            "wav" -> "audio/wav"
            "flac" -> "audio/flac"
            "m4a" -> "audio/mp4"
            "pdf" -> "application/pdf"
            "zip" -> "application/zip"
            "txt", "md" -> "text/plain; charset=utf-8"
            else -> "application/octet-stream"
        }
    }

    /** 向 SwiftUI 询问是否覆盖同名文件；挂起等待用户在系统弹窗里选择。 */
    private suspend fun askOverwrite(name: String): Boolean {
        uploadConflictName = name
        val decision = CompletableDeferred<Boolean>()
        uploadConflictDecision = decision
        val result = decision.await()
        uploadConflictName = null
        uploadConflictDecision = null
        return result
    }

    /** SwiftUI 弹窗回调：确认是否覆盖原文件。 */
    fun confirmUploadConflict(overwrite: Boolean) {
        uploadConflictDecision?.complete(overwrite)
    }

    fun clearFinishedTransfers() {
        transferTasks = transferTasks.filter { it.status == TransferStatus.Running }
    }

    /**
     * 下载文件到本地。
     *
     * Android 侧由 DownloadService 交给系统下载器；iOS 没有等价组件，
     * 这里用 Ktor 按 64KB 分块写入沙盒文件，避免整包读进内存导致 OOM。
     * 完成后调用 [shareLocalFile] 弹系统分享面板（可存到「文件」App）。
     */
    fun download(file: FileNodeDto) {
        if (file.type == "directory") {
            actionMessage = "文件夹暂不支持下载"
            return
        }
        val task = TransferTask(
            id = randomRequestId(),
            fileName = file.basename,
            direction = TransferDirection.Download,
            size = file.size.toLongOrNull() ?: 0L,
        )
        transferTasks = transferTasks + task

        scope.launch {
            var sink: DownloadSink? = null
            try {
                val target = DownloadSink(file.basename)
                sink = target
                api.downloadTo(
                    path = file.filename,
                    id = file.id,
                    onProgress = { received, total ->
                        if (total > 0L) {
                            task.progress = (received.toFloat() / total.toFloat()).coerceIn(0f, 1f)
                        }
                    },
                ) { buffer, length ->
                    target.write(buffer, length)
                }
                val localPath = target.finish()
                task.progress = 1f
                task.status = TransferStatus.Success
                shareLocalFile(localPath)
            } catch (e: Throwable) {
                sink?.abort()
                task.status = TransferStatus.Failed
                task.message = describeError(e)
            }
        }
    }

    // ==================== 套餐 / 订单 ====================

    suspend fun loadMyPlan() {
        if (user == null) return
        try {
            myPlan = api.getMyPlan()
        } catch (e: Throwable) {
            billingError = describeError(e)
        }
    }

    suspend fun loadPlans() {
        if (user == null) return
        isLoadingBilling = true
        billingError = null
        try {
            plans = api.getPlans()
        } catch (e: Throwable) {
            billingError = describeError(e)
        } finally {
            isLoadingBilling = false
        }
    }

    suspend fun loadOrders() {
        if (user == null) return
        isLoadingBilling = true
        billingError = null
        try {
            orders = api.getOrders()
        } catch (e: Throwable) {
            billingError = describeError(e)
        } finally {
            isLoadingBilling = false
        }
    }

    fun refreshOrders() {
        scope.launch { loadOrders() }
    }

    fun refreshPlans() {
        scope.launch {
            loadMyPlan()
            loadPlans()
        }
    }

    fun cancelOrder(order: OrderDto) {
        scope.launch {
            try {
                api.cancelOrder(com.edgecos.mobileapp.shared.dto.PayCancelRequest(order.tradeNo))
                actionMessage = "订单已取消"
                loadOrders()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    fun purchase(plan: PlanDto, method: String) {
        scope.launch {
            try {
                val response = api.createPayment(
                    com.edgecos.mobileapp.shared.dto.PayCreateRequest(
                        planId = plan.id,
                        paymentMethod = method,
                        clientRequestId = randomRequestId(),
                    ),
                )
                actionMessage = when {
                    response.payUrl != null -> "已创建订单，支付链接：${response.payUrl}"
                    response.notice != null -> response.notice
                    else -> "订单已创建"
                }
                response.payUrl?.let { openExternalUrl(it) }
                loadOrders()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    // ==================== 公告 / 工单 / 分享管理 ====================

    suspend fun loadAnnouncements() {
        if (user == null) return
        isLoadingAnnouncements = true
        announcementsError = null
        try {
            announcements = api.getAnnouncements().list
        } catch (e: Throwable) {
            announcementsError = describeError(e)
        } finally {
            isLoadingAnnouncements = false
        }
    }

    fun markAnnouncementRead(id: Long) {
        scope.launch {
            runCatching { api.markAnnouncementRead(id) }
            loadAnnouncements()
        }
    }

    fun refreshAnnouncements() {
        scope.launch { loadAnnouncements() }
    }

    suspend fun loadWorkOrders() {
        if (user == null) return
        isLoadingWorkOrders = true
        workOrdersError = null
        try {
            workOrders = api.listWorkOrders()
        } catch (e: Throwable) {
            workOrdersError = describeError(e)
        } finally {
            isLoadingWorkOrders = false
        }
    }

    fun refreshWorkOrders() {
        scope.launch { loadWorkOrders() }
    }

    fun submitWorkOrder(title: String, content: String, category: String) {
        scope.launch {
            try {
                api.submitWorkOrder(WorkOrderSubmitRequest(title = title, content = content, category = category))
                actionMessage = "工单已提交"
                loadWorkOrders()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    /**
     * 回复工单。
     *
     * 回复成功后重新拉一次列表：详情页与列表里的「N 条回复」都靠 dataRevision 刷新，
     * 不需要单独维护回复缓存。
     */
    fun replyWorkOrder(id: Long, content: String) {
        val text = content.trim()
        if (text.isEmpty()) return
        scope.launch {
            try {
                api.replyWorkOrder(id, WorkOrderReplyRequest(content = text))
                actionMessage = "回复已发送"
                loadWorkOrders()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    suspend fun loadSharedFiles() {
        if (user == null) return
        isLoadingShared = true
        sharedError = null
        try {
            sharedFiles = api.listFiles("/").filter { it.activeShare != null }
        } catch (e: Throwable) {
            sharedError = describeError(e)
        } finally {
            isLoadingShared = false
        }
    }

    fun refreshSharedFiles() {
        scope.launch { loadSharedFiles() }
    }

    fun closeShare(item: FileNodeDto) {
        scope.launch {
            try {
                api.closeShare(item.id)
                actionMessage = "已取消「${item.basename}」的分享"
                loadSharedFiles()
            } catch (e: Throwable) {
                actionMessage = describeError(e)
            }
        }
    }

    // ==================== 注册 ====================

    /** 发送邮箱验证码：先本地校验，再走图形验证码预检 + 发码。 */
    fun sendEmailCodeAsync(email: String) {
        val trimmed = email.trim()
        if (trimmed.isEmpty()) {
            registerError = "请输入邮箱"
            return
        }
        if (!trimmed.contains("@")) {
            registerError = "邮箱格式不正确"
            return
        }
        isSendingEmailCode = true
        registerError = null
        scope.launch {
            try {
                val precheck = api.captchaPrecheck(CaptchaPrecheckRequest(scene = "register-send-code"))
                api.sendEmailCode(
                    SendEmailCodeRequest(
                        email = trimmed.lowercase(),
                        captchaData = CaptchaData(ticket = "", randstr = ""),
                        captchaPrecheckToken = precheck.token,
                    ),
                )
                emailCodeSentCount += 1
                actionMessage = "验证码已发送"
            } catch (e: Throwable) {
                registerError = describeError(e)
            } finally {
                isSendingEmailCode = false
            }
        }
    }

    suspend fun register(username: String, email: String, code: String, password: String): String? {
        if (username.isBlank() || email.isBlank() || code.isBlank() || password.isEmpty()) {
            registerError = "请完整填写用户名、邮箱、验证码和密码"
            return registerError
        }
        isLoadingRegister = true
        registerError = null
        return try {
            val precheck = api.captchaPrecheck(CaptchaPrecheckRequest(scene = "register"))
            api.register(
                RegisterRequest(
                    username = username.trim(),
                    email = email.trim(),
                    verifyCode = code.trim(),
                    password = password,
                    captchaData = CaptchaData(ticket = "", randstr = ""),
                    captchaPrecheckToken = precheck.token,
                ),
            )
            goMain(0)
            loadHome()
            loadFiles("/")
            loadMyPlan()
            null
        } catch (e: Throwable) {
            registerError = describeError(e)
            registerError
        } finally {
            isLoadingRegister = false
        }
    }

    fun registerAsync(username: String, email: String, code: String, password: String) {
        scope.launch { register(username, email, code, password) }
    }

    fun clearRegisterError() {
        registerError = null
    }

    private fun randomRequestId(): String {
        val chars = "0123456789abcdef"
        return buildString {
            repeat(32) { append(chars[kotlin.random.Random.nextInt(chars.length)]) }
        }
    }

    companion object {
        private const val KEY_APPEARANCE = "edgecos.app.appearance"
        private const val KEY_PREVIEW_LINE = "edgecos.app.previewLine"
        private const val KEY_DOWNLOAD_LINE = "edgecos.app.downloadLine"

        /** 外观三态取值。 */
        val APPEARANCE_OPTIONS = listOf("light", "dark", "system")

        /** 线路偏好取值（预览 / 下载共用）。 */
        val LINE_OPTIONS = listOf("每次询问", "默认 CDN 线路", "默认免费线路")

        private fun loadAppearancePreference(): String {
            val saved = readAppPreference(KEY_APPEARANCE)
            return if (saved in APPEARANCE_OPTIONS) saved else "light"
        }

        private fun loadLinePreference(key: String): String {
            val saved = readAppPreference(key)
            return if (saved in LINE_OPTIONS) saved else "每次询问"
        }
    }
}

/**
 * Compose 版根界面：与 Android 一致，启动即进入主界面（首页），
 * 未登录时首页展示空态，文件/传输/我的点击后引导登录；登录是独立页面，可返回。
 */
@Composable
fun App() {
    val scope = rememberCoroutineScope()
    val store = remember { AppStore(scope) }
    AppRoot(store = store, nativeChrome = false)
}

/**
 * iOS 原生外壳模式：TabBar / 导航栏 / 面包屑 / FAB 由 SwiftUI 绘制，
 * Compose 只负责页面内容；[store] 来自 [ShellBridge]，两边共用同一份状态。
 */
@Composable
fun AppWithNativeChrome(store: AppStore) {
    NativeChromeMode.enabled = true
    AppRoot(store = store, nativeChrome = true)
}

/**
 * 单个次级页面的 Compose 根。
 *
 * SwiftUI 的 NavigationStack 每 push 一个路由就新建一个这样的宿主，
 * 标题与返回按钮由系统导航栏负责，所以这里不再绘制 Compose 导航栏。
 */
@Composable
fun AppPage(store: AppStore, routeKey: String) {
    EdgeTheme(dark = store.darkTheme) {
        when (routeFromKey(routeKey)) {
            Route.Main -> Unit
            Route.Login -> LoginScreen(store)
            Route.Register -> RegisterScreen(store)
            Route.Plan -> PlanScreen(store)
            Route.Wallet -> WalletScreen(store)
            Route.WorkOrder -> WorkOrderScreen(store)
            Route.Announcements -> AnnouncementsScreen(store)
            Route.ShareManagement -> ShareManagementScreen(store)
            Route.Orders -> OrdersScreen(store)
            Route.Settings -> SettingsScreen(store)
            Route.About -> AboutScreen(store)
            Route.Oss -> OpenSourceScreen(store)
            Route.LegalAgreement -> LegalScreen(store, privacy = false)
            Route.LegalPrivacy -> LegalScreen(store, privacy = true)
            Route.Preview -> PreviewScreen(store)
        }
    }
}

@Composable
private fun AppRoot(store: AppStore, nativeChrome: Boolean) {
    EdgeTheme(dark = store.darkTheme) {
        if (nativeChrome) {
            // 原生外壳：所有次级路由都由 SwiftUI 的导航栈承载，Compose 根只画当前 Tab 的内容。
            // 否则 push 动画期间根视图会先把同一个页面画一遍，看起来像「卡一下、跳了两次」。
            MainContent(store)
        } else {
            when (store.route) {
                Route.Main -> MainScreen(store)
                Route.Login -> LoginScreen(store)
                Route.Register -> RegisterScreen(store)
                Route.Plan -> PlanScreen(store)
                Route.Wallet -> WalletScreen(store)
                Route.WorkOrder -> WorkOrderScreen(store)
                Route.Announcements -> AnnouncementsScreen(store)
                Route.ShareManagement -> ShareManagementScreen(store)
                Route.Orders -> OrdersScreen(store)
                Route.Settings -> SettingsScreen(store)
                Route.About -> AboutScreen(store)
                Route.Oss -> OpenSourceScreen(store)
                Route.LegalAgreement -> LegalScreen(store, privacy = false)
                Route.LegalPrivacy -> LegalScreen(store, privacy = true)
                Route.Preview -> PreviewScreen(store)
            }
        }

        // 原生外壳下提示弹窗由 SwiftUI 的 Alert 呈现，避免两套弹窗叠加。
        if (!nativeChrome) {
            store.actionMessage?.let { message ->
                androidx.compose.material3.AlertDialog(
                    onDismissRequest = { store.actionMessage = null },
                    title = { androidx.compose.material3.Text("提示") },
                    text = { androidx.compose.material3.Text(message) },
                    confirmButton = {
                        androidx.compose.material3.TextButton(
                            onClick = { store.actionMessage = null },
                        ) { androidx.compose.material3.Text("确定") }
                    },
                )
            }
        }
    }
}
