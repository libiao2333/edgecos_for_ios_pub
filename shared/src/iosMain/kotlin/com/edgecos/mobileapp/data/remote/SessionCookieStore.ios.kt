package com.edgecos.mobileapp.data.remote

import platform.Foundation.NSUserDefaults

private const val KEY = "edgecos.session.cookie"

internal actual object SessionCookieStore {

    actual fun save(raw: String) {
        NSUserDefaults.standardUserDefaults.setObject(raw, forKey = KEY)
    }

    actual fun load(): String? = NSUserDefaults.standardUserDefaults.stringForKey(KEY)

    actual fun clear() {
        NSUserDefaults.standardUserDefaults.removeObjectForKey(KEY)
    }
}
