package com.edgecos.mobileapp.compose

import java.util.prefs.Preferences

internal actual fun readAppPreference(key: String): String? =
    Preferences.userRoot().node("edgecos").get(key, null)

internal actual fun writeAppPreference(key: String, value: String) {
    Preferences.userRoot().node("edgecos").put(key, value)
}
