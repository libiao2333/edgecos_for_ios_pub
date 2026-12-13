package com.edgecos.mobileapp.data.remote

/** Android 端登录态由 App 模块自己的 EncryptedCookieJar 管理，共享层只放内存。 */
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
