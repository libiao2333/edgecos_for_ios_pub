package com.edgecos.mobileapp.shared.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** §4.5 分片上传初始化请求体（文件 >100MB）。 */
@Serializable
data class MultipartInitRequest(
    val filename: String,
    val filesize: Long,
    val path: String,
    val hash: String,
    val overwrite: Boolean = false,
    val skipInstant: Boolean = false,
)

/**
 * §4.5 初始化响应。
 *
 * 秒传命中时返回与 [UploadTokenResponse] 相同的 `instant / method / key / size / hash / url`；
 * 否则返回 `uploadId` 与 `key` 进入分片流程。
 */
@Serializable
data class MultipartInitResponse(
    val method: String? = null,
    val instant: Boolean = false,
    val key: String? = null,
    @Serializable(with = FlexibleNullableLongSerializer::class)
    val size: Long? = null,
    val hash: String? = null,
    val url: String? = null,
    val uploadId: String? = null,
)

/** §4.6 获取分片 PUT 地址请求体。 */
@Serializable
data class MultipartUrlsRequest(
    val uploadId: String,
    val key: String,
    val partNumbers: List<Int>,
)

/** §4.6 分片地址响应：key 为分片编号（字符串形式的数字）。 */
@Serializable
data class MultipartUrlsResponse(
    val urls: Map<String, String>,
)

/** §4.7 已上传分片的 ETag 与编号；字段大小写按 OSS 契约固定。 */
@Serializable
data class MultipartPart(
    @SerialName("ETag")
    val ETag: String,
    @SerialName("PartNumber")
    val PartNumber: Int,
)

/** §4.7 分片合并请求体；`parts` 可选（部分 OSS 兼容实现不需要回传）。 */
@Serializable
data class MultipartCompleteRequest(
    val uploadId: String,
    val key: String,
    val parts: List<MultipartPart>? = null,
)

/** §4.8 取消分片上传请求体。 */
@Serializable
data class MultipartAbortRequest(
    val uploadId: String,
    val key: String,
)
