package com.edgecos.mobileapp.compose

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSDocumentDirectory
import platform.Foundation.NSSearchPathForDirectoriesInDomains
import platform.Foundation.NSTemporaryDirectory
import platform.Foundation.NSURL
import platform.Foundation.NSUserDomainMask
import platform.UIKit.UIActivityViewController
import platform.UIKit.UIApplication
import platform.posix.fclose
import platform.posix.fopen
import platform.posix.fwrite
import platform.posix.remove

@OptIn(ExperimentalForeignApi::class)
actual class DownloadSink actual constructor(fileName: String) {
    private val path: String = run {
        val dir = (NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, true)
            .firstOrNull() as? String) ?: NSTemporaryDirectory()
        "$dir/$fileName"
    }

    // 用 POSIX 文件句柄追加写入：不把整个文件读进内存，几百 MB 也不会 OOM。
    // 不依赖 NSFileHandle，避免 Kotlin/Native 侧方法映射不一致。
    private var file = fopen(path, "wb")

    actual fun write(buffer: ByteArray, length: Int) {
        val target = file ?: return
        buffer.usePinned { pinned ->
            fwrite(pinned.addressOf(0), length.toULong(), 1UL, target)
        }
    }

    actual fun finish(): String {
        file?.let { fclose(it) }
        file = null
        return path
    }

    actual fun abort() {
        file?.let { fclose(it) }
        file = null
        remove(path)
    }
}

/** 弹出系统分享面板：用户可存到「文件」、AirDrop 或转发。 */
actual fun shareLocalFile(path: String) {
    val url = NSURL.fileURLWithPath(path)
    val controller = UIActivityViewController(
        activityItems = listOf(url),
        applicationActivities = null,
    )
    val root = UIApplication.sharedApplication.keyWindow?.rootViewController ?: return
    var top = root
    while (true) {
        top = top.presentedViewController ?: break
    }
    top.presentViewController(controller, animated = true, completion = null)
}
