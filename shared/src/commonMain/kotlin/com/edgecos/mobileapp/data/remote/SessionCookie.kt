package com.edgecos.mobileapp.data.remote

/**
 * 登录 Cookie 的持久化存储。
 *
 * iOS 落到 NSUserDefaults，其余平台暂时只放内存里（不落盘）。
 */
internal expect object SessionCookieStore {
    fun save(raw: String)
    fun load(): String?
    fun clear()
}

/**
 * 跨进程恢复登录态。
 *
 * 后端用 httpOnly JWT Cookie 维持会话，Cookie 过期时间由服务端决定；
 * 这里只负责「把上次进程结束时那份 Cookie 重新塞回请求头」，
 * 真正是否还有效由第一次 `user/profile` 请求的返回结果决定。
 */
object SessionCookie {

    private var cached: String? = null

    /**
     * 读取本地保存的 Cookie；返回 true 表示已经挂到后续请求上。
     *
     * 注意：同一进程内再登录时会把这份缓存清掉，改用 Ktor 内存里的 Cookie，
     * 避免请求里出现两份 Cookie 头。
     */
    fun restore(): Boolean {
        val saved = SessionCookieStore.load()
        if (saved.isNullOrBlank()) return false
        cached = saved
        return true
    }

    /** 当前应该附加到请求上的 Cookie，登录成功后会变成 null。 */
    internal fun header(): String? = cached

    /** 登录成功后调用：本进程改由 Ktor 的 HttpCookies 管理。 */
    internal fun dropInProcess() {
        cached = null
    }

    /** 把服务端下发的 Set-Cookie 存起来，供下次启动恢复。 */
    internal fun remember(raw: String) {
        SessionCookieStore.save(raw)
    }

    /** 退出登录 / 会话失效。 */
    fun clear() {
        cached = null
        SessionCookieStore.clear()
    }
}
