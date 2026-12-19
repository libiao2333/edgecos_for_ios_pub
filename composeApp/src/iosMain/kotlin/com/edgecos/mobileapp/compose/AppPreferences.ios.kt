package com.edgecos.mobileapp.compose

import platform.Foundation.NSUserDefaults

internal actual fun readAppPreference(key: String): String? =
    NSUserDefaults.standardUserDefaults.stringForKey(key)

internal actual fun writeAppPreference(key: String, value: String) {
    NSUserDefaults.standardUserDefaults.setObject(value, forKey = key)
}
