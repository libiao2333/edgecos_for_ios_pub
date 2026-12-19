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
 * 冷启动恢复登录态的入口。
 *
 * 真正的 Cookie 读写由 [PersistentCookieStorage] 作为 Ktor `HttpCookies` 的存储层完成，
 * 这里只保留「存过没有 / 清掉」两个动作。
 */
object SessionCookie {

    /**
     * 本地是否存着一份 Cookie。
     *
     * 返回 true 只代表「值得发一次 `user/profile` 去验证」，是否真的还有效由服务端决定。
     */
    fun restore(): Boolean = PersistentCookieStorage.hasSaved()

    /** 退出登录 / 服务端确认会话失效。 */
    fun clear() {
        PersistentCookieStorage.clear()
    }

    /** 诊断用：最近一次请求实际带出的 Cookie 数量与名字，供「关于 → 诊断」定位登录问题。 */
    fun diagnostic(): String {
        val sent = PersistentCookieStorage.lastSentCount
        val names = PersistentCookieStorage.cookieNames()
        return "带出 $sent 个（${names.ifEmpty { "无" }}）"
    }
}
