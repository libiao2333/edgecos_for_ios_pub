package com.edgecos.mobileapp.data.remote

import io.ktor.client.plugins.cookies.CookiesStorage
import io.ktor.http.Cookie
import io.ktor.http.CookieEncoding
import io.ktor.http.Url
import io.ktor.util.date.GMTDate
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * 把 httpOnly JWT Cookie 落盘的 [CookiesStorage]。
 *
 * 为什么必须做成「Cookie 存储」而不是「请求头」：
 * Ktor 的 [io.ktor.client.plugins.cookies.HttpCookies] 在 `HttpSendPipeline.State` 阶段会用
 * `storage.get(url)` 的结果**整体覆盖**请求上的 `Cookie` 头，存储为空时还会把它删掉。
 * 所以手动往请求头里塞 Cookie（`defaultRequest { header(HttpHeaders.Cookie, ...) }`）在冷启动时
 * 会被 HttpCookies 直接抹平，导致恢复登录态的请求实际是匿名的 —— 必须把 Cookie 提前放进存储里。
 *
 * 行为：
 * - 第一次用到时从 [SessionCookieStore] 读回上次保存的 Cookie；
 * - 服务端每一次 `Set-Cookie`（登录 / 续期 / 轮换 / 登出清零）都会由 HttpCookies 交到
 *   [addCookie]，这里立刻写回磁盘，避免「只存登录那一刻的值」、几天后拿过期 Cookie 冷启动；
 * - [get] 只在目标 host 与后端 host 一致时返回，避免把登录 Cookie 带到对象存储等第三方域名。
 */
internal object PersistentCookieStorage : CookiesStorage {

    /** 后端 API 域名兜底值，与 [KtorEdgeApi] 默认 baseUrl 一致。 */
    private const val DEFAULT_HOST = "user.edgecos.com"

    /** 磁盘格式版本，用于兼容旧版的纯 `a=b; c=d` 串。 */
    private const val FORMAT_V2 = "v2"

    private val mutex = Mutex()

    /** 保持插入顺序的 name -> value。 */
    private val pairs = LinkedHashMap<String, String>()

    private var host: String = DEFAULT_HOST
    private var loaded = false

    /** 诊断用：最近一次 [get] 实际交出去的 Cookie 数量（0 = 请求没带上会话）。 */
    var lastSentCount: Int = 0
        private set

    /** 诊断用：当前内存里的 Cookie 名字，逗号拼接。 */
    fun cookieNames(): String {
        ensureLoaded()
        return pairs.keys.joinToString(",")
    }

    override suspend fun get(requestUrl: Url): List<Cookie> = mutex.withLock {
        ensureLoaded()
        if (!requestUrl.host.equals(host, ignoreCase = true)) {
            lastSentCount = 0
            return@withLock emptyList()
        }
        lastSentCount = pairs.size
        pairs.map { (name, value) ->
            Cookie(
                name = name,
                value = value,
                // JWT 是 base64url + '.'，URI_ENCODING 会把 '=' 等字符转义，服务端会认不出来
                encoding = CookieEncoding.RAW,
                domain = host,
                path = "/",
                httpOnly = true,
            )
        }
    }

    override suspend fun addCookie(requestUrl: Url, cookie: Cookie) {
        mutex.withLock {
            ensureLoaded()
            host = requestUrl.host
            val now = GMTDate()
            val expired = cookie.expires?.let { it.timestamp <= now.timestamp } ?: false
            if (cookie.value.isEmpty() || expired) {
                pairs.remove(cookie.name)
            } else {
                pairs[cookie.name] = cookie.value
            }
            persist()
        }
    }

    /** 退出登录 / 服务端确认会话失效：内存与磁盘一起清，且不再从磁盘读回。 */
    fun clear() {
        pairs.clear()
        loaded = true
        host = DEFAULT_HOST
        SessionCookieStore.clear()
    }

    /** 磁盘上是否还留着一份可以拿去验证的 Cookie。 */
    fun hasSaved(): Boolean = !SessionCookieStore.load().isNullOrBlank()

    override fun close() {
        // 客户端关闭不代表退出登录，这里什么都不做
    }

    private fun ensureLoaded() {
        if (loaded) return
        loaded = true
        val saved = SessionCookieStore.load() ?: return
        val parts = saved.split('\n')
        val raw = if (parts.size >= 3 && parts[0] == FORMAT_V2) {
            host = parts[1].trim().ifEmpty { DEFAULT_HOST }
            parts[2]
        } else {
            // 旧格式：只有 Cookie 串，host 用默认值
            saved
        }
        raw.split(';').forEach { segment ->
            val item = segment.trim()
            val index = item.indexOf('=')
            if (index <= 0) return@forEach
            pairs[item.substring(0, index).trim()] = item.substring(index + 1).trim()
        }
    }

    private fun persist() {
        val raw = pairs.entries.joinToString("; ") { "${it.key}=${it.value}" }
        SessionCookieStore.save("$FORMAT_V2\n$host\n$raw")
    }
}
