package com.edgecos.mobileapp.compose

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.toComposeImageBitmap
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.memcpy
import kotlinx.cinterop.usePinned
import kotlinx.coroutines.suspendCancellableCoroutine
import platform.Foundation.NSData
import platform.Foundation.NSURL
import platform.UIKit.UIApplication
import platform.UIKit.UIViewController
import platform.UIKit.UIDocumentPickerDelegateProtocol
import platform.UIKit.UIDocumentPickerViewController
import platform.UIKit.UIWindow
import platform.UIKit.UIWindowScene
import platform.UIKit.UIImage
import platform.UIKit.UIImagePNGRepresentation
import platform.UIKit.UIImageSymbolConfiguration
import platform.UniformTypeIdentifiers.UTTypeData
import platform.darwin.NSObject
import platform.posix.SEEK_END
import platform.posix.SEEK_SET
import platform.posix.fclose
import platform.posix.fopen
import platform.posix.fread
import platform.posix.fseek
import platform.posix.ftell
import kotlin.coroutines.resume

actual fun openExternalUrl(url: String) {
    val nsUrl = NSURL(string = url)
    UIApplication.sharedApplication.openURL(nsUrl)
}

/**
 * 文件选择器的 delegate 必须被强引用，否则会在系统回调前被 ARC 释放。
 * 同时只允许一个选择器处于活动状态。
 */
private var activePickerDelegate: NSObject? = null

/**
 * 找到当前最顶层的呈现控制器。
 *
 * 主路径走 `connectedScenes` → `UIWindowScene` → 取窗口 rootViewController，
 * 再沿 `presentedViewController` 逐层取到最顶层；`keyWindow` 仅作兜底。
 */
private fun topMostPresenter(): UIViewController? {
    var root: UIViewController? = null
    val scenes = UIApplication.sharedApplication.connectedScenes
    if (scenes != null) {
        for (scene in scenes) {
            val windowScene = scene as? UIWindowScene ?: continue
            val window = windowScene.windows?.firstNotNullOfOrNull { it as? UIWindow } ?: continue
            root = window.rootViewController
            if (root != null) break
        }
    }
    if (root == null) {
        root = UIApplication.sharedApplication.keyWindow?.rootViewController
    }
    var top = root
    while (true) {
        val presented = top?.presentedViewController ?: break
        top = presented
    }
    return top
}

actual suspend fun pickFilesForUpload(): List<PickedFile> = suspendCancellableCoroutine { continuation ->
    val presenter = topMostPresenter()
    if (presenter == null) {
        continuation.resume(emptyList())
        return@suspendCancellableCoroutine
    }

    val delegate = object : NSObject(), UIDocumentPickerDelegateProtocol {
        override fun documentPicker(
            controller: UIDocumentPickerViewController,
            didPickDocumentsAtURLs: List<*>,
        ) {
            activePickerDelegate = null
            val urls = didPickDocumentsAtURLs.filterIsInstance<NSURL>()
            val picked = urls.mapNotNull { openPickedFile(it) }
            continuation.resume(picked)
        }

        override fun documentPickerWasCancelled(controller: UIDocumentPickerViewController) {
            activePickerDelegate = null
            continuation.resume(emptyList())
        }
    }
    activePickerDelegate = delegate

    val picker = UIDocumentPickerViewController(
        forOpeningContentTypes = listOf(UTTypeData),
        asCopy = true,
    )
    picker.allowsMultipleSelection = true
    picker.delegate = delegate
    presenter.presentViewController(picker, animated = true, completion = null)
}

/**
 * 以 POSIX 句柄打开选中文件，构造按偏移读取的 [PickedFile]。
 *
 * 不走 `NSData.dataWithContentsOfURL`（整文件进内存）；读 / 关句柄都在
 * [PickedFile.readChunk] 与 [PickedFile.cleanup] 里按需进行。
 */
@OptIn(ExperimentalForeignApi::class)
private fun openPickedFile(url: NSURL): PickedFile? {
    val path = url.path ?: return null
    val handle = fopen(path, "rb") ?: return null

    fseek(handle, 0, SEEK_END)
    val end = ftell(handle)
    fseek(handle, 0, SEEK_SET)
    if (end < 0L) {
        fclose(handle)
        return null
    }
    val size = end

    var closed = false
    val readChunk: (offset: Long, maxLength: Int) -> ByteArray? = { offset, maxLength ->
        if (closed) {
            null
        } else {
            fseek(handle, offset, SEEK_SET)
            val buffer = ByteArray(maxLength)
            val read = buffer.usePinned { pinned ->
                fread(pinned.addressOf(0), 1UL, maxLength.toULong(), handle).toLong()
            }
            if (read <= 0L) null else buffer.copyOf(read.toInt())
        }
    }
    val cleanup: () -> Unit = {
        if (!closed) {
            closed = true
            fclose(handle)
        }
    }
    return PickedFile(url.lastPathComponent ?: "file", size, readChunk, cleanup)
}

@OptIn(ExperimentalForeignApi::class)
private fun NSData.toByteArray(): ByteArray {
    val size = length.toInt()
    if (size == 0) return ByteArray(0)
    val result = ByteArray(size)
    result.usePinned { pinned ->
        memcpy(pinned.addressOf(0), bytes, length)
    }
    return result
}

/**
 * 把 SF Symbols 渲染成位图交给 Compose 绘制。
 *
 * 走 PNG 编码而不是直接取 CGImage：SF Symbols 是矢量字体符号，
 * PNG 方式能稳定拿到按点位缩放后的清晰位图。
 */
actual fun loadSystemSymbol(name: String, pointSize: Double): ImageBitmap? {
    val configuration = UIImageSymbolConfiguration.configurationWithPointSize(pointSize)
    val image = UIImage.systemImageNamed(name, withConfiguration = configuration) ?: return null
    val png = UIImagePNGRepresentation(image) ?: return null
    return org.jetbrains.skia.Image.makeFromEncoded(png.toByteArray()).toComposeImageBitmap()
}
