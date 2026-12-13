package com.edgecos.mobileapp.shared.snapshot

import com.edgecos.mobileapp.shared.dto.AnnouncementDto
import com.edgecos.mobileapp.shared.dto.FileNodeDto
import com.edgecos.mobileapp.shared.dto.FileSummaryDto
import com.edgecos.mobileapp.shared.dto.MyPlanResponse
import com.edgecos.mobileapp.shared.dto.OrderDto
import com.edgecos.mobileapp.shared.dto.OrdersSummaryDto
import com.edgecos.mobileapp.shared.dto.PlanDto
import com.edgecos.mobileapp.shared.dto.QuotaResponse
import com.edgecos.mobileapp.shared.dto.UserDto
import com.edgecos.mobileapp.shared.dto.WorkOrderDto
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/**
 * 原生 SwiftUI 页面与 Kotlin 业务层之间的数据信封。
 *
 * 为什么要 JSON：`ShellState` 只允许基础类型（Kotlin 集合传到 Swift 侧映射容易踩坑），
 * 但原生页面需要列表数据（文件、套餐、订单…），所以列表类数据统一走
 * 「String 形式的 JSON 快照」，Swift 侧用 `Codable` 解码。
 *
 * 每个信封都带 `loading` / `error`，原生页面据此做菊花与错误提示，
 * 不会出现「转圈转不出来」或「静默空白」。
 */
@Serializable
data class HomeSnapshot(
    val summary: FileSummaryDto? = null,
    val quota: QuotaResponse? = null,
    val recent: List<FileNodeDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class FilesSnapshot(
    val items: List<FileNodeDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class PlanSnapshot(
    val me: MyPlanResponse? = null,
    val plans: List<PlanDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class OrdersSnapshot(
    val items: List<OrderDto> = emptyList(),
    val summary: OrdersSummaryDto? = null,
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class AnnouncementsSnapshot(
    val items: List<AnnouncementDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class WorkOrdersSnapshot(
    val items: List<WorkOrderDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class SharesSnapshot(
    val items: List<FileNodeDto> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class ProfileSnapshot(
    val user: UserDto? = null,
    val me: MyPlanResponse? = null,
    val loading: Boolean = false,
    val error: String? = null,
)

/** 一条传输任务。传输队列完全在 Kotlin 侧（协程跑进度），Swift 只做展示。 */
@Serializable
data class TransferItemSnapshot(
    val id: String,
    val fileName: String,
    /** upload / download */
    val direction: String,
    /** running / success / failed */
    val status: String,
    val progress: Double = 0.0,
    val message: String? = null,
    val size: Long = 0L,
)

@Serializable
data class TransfersSnapshot(
    val items: List<TransferItemSnapshot> = emptyList(),
    val loading: Boolean = false,
    val error: String? = null,
)

@Serializable
data class PreviewSnapshot(
    val file: FileNodeDto? = null,
)

/**
 * 把业务状态编码成 JSON 字符串。
 *
 * 只用 [Json] 的默认配置 + `encodeDefaults`，不引入任何 Gradle 改动：
 * DTO 本身已经是 `@Serializable`，`shared` 早已依赖 kotlinx-serialization-json。
 */
object SnapshotCodec {

    private val json = Json {
        // 默认值也要输出：Swift 侧的 Codable 结构体可以全部用非可选类型，
        // 少一个键就会整条解码失败，宁可多传几个 false/null。
        encodeDefaults = true
        ignoreUnknownKeys = true
    }

    fun home(
        summary: FileSummaryDto?,
        quota: QuotaResponse?,
        recent: List<FileNodeDto>,
        loading: Boolean,
        error: String?,
    ): String = json.encodeToString(HomeSnapshot(summary, quota, recent, loading, error))

    fun files(items: List<FileNodeDto>, loading: Boolean, error: String?): String =
        json.encodeToString(FilesSnapshot(items, loading, error))

    fun plan(me: MyPlanResponse?, plans: List<PlanDto>, loading: Boolean, error: String?): String =
        json.encodeToString(PlanSnapshot(me, plans, loading, error))

    fun orders(
        items: List<OrderDto>,
        summary: OrdersSummaryDto?,
        loading: Boolean,
        error: String?,
    ): String = json.encodeToString(OrdersSnapshot(items, summary, loading, error))

    fun announcements(items: List<AnnouncementDto>, loading: Boolean, error: String?): String =
        json.encodeToString(AnnouncementsSnapshot(items, loading, error))

    fun workOrders(items: List<WorkOrderDto>, loading: Boolean, error: String?): String =
        json.encodeToString(WorkOrdersSnapshot(items, loading, error))

    fun shares(items: List<FileNodeDto>, loading: Boolean, error: String?): String =
        json.encodeToString(SharesSnapshot(items, loading, error))

    fun profile(user: UserDto?, me: MyPlanResponse?, loading: Boolean, error: String?): String =
        json.encodeToString(ProfileSnapshot(user, me, loading, error))

    fun transfers(items: List<TransferItemSnapshot>, loading: Boolean, error: String?): String =
        json.encodeToString(TransfersSnapshot(items, loading, error))

    fun preview(file: FileNodeDto?): String = json.encodeToString(PreviewSnapshot(file))
}