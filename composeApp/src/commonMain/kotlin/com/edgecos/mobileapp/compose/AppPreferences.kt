package com.edgecos.mobileapp.compose

/**
 * 跨平台轻量偏好存取：
 * - iOS：`NSUserDefaults.standardUserDefaults`
 * - 桌面（JVM）：`java.util.prefs.Preferences.userRoot()`
 *
 * 只存字符串；调用方传入的键名统一带 `edgecos.app.` 前缀，避免与其它存储撞键。
 */
internal expect fun readAppPreference(key: String): String?

internal expect fun writeAppPreference(key: String, value: String)
