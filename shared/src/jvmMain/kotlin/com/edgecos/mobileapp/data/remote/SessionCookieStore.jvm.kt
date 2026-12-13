package com.edgecos.mobileapp.data.remote

internal actual object SessionCookieStore {

    private var raw: String? = null

    actual fun save(raw: String) {
        this.raw = raw
    }

    actual fun load(): String? = raw

    actual fun clear() {
        raw = null
    }
}
