import Foundation

/// 把 `ShellBridge` 返回的 JSON 快照解码成 Swift 结构体。
///
/// 失败时务必把原始 JSON 打到控制台：CI 只有日志和截图两条线索，
/// 解码失败会表现为「页面空白」，不打日志就完全没法查。
func bridgeDecode<T: Decodable>(_ type: T.Type, from json: String, label: String) -> T? {
    let data = Data(json.utf8)
    guard !data.isEmpty else {
        print("[bridge] \(label): JSON 为空")
        return nil
    }
    do {
        return try JSONDecoder().decode(T.self, from: data)
    } catch {
        print("[bridge] \(label) 解码失败: \(error)")
        print("[bridge] \(label) 原始 JSON: \(json.prefix(6000))")
        return nil
    }
}

/// 文件条目：对应 Kotlin 的 `FileNodeDto`，键名逐字对齐。
///
/// 首页「最近文件」、文件页、分享管理三处共用同一份结构，避免各写一份后字段漂移。
struct BridgeFile: Decodable, Identifiable {
    let id: String
    let filename: String
    let basename: String
    let lastmod: String
    let size: String
    let type: String
    let activeShare: ActiveShare?

    var isDirectory: Bool { type == "directory" }
    var isShared: Bool { activeShare != nil }

    struct ActiveShare: Decodable {
        let shareId: String
        let extractionCode: String?
    }
}

/// 与 Compose 侧 `formatBytes` / `formatApiTime` / `symbolForFile` 对齐的展示工具。
///
/// 统一放在这里，五个页面共用，避免各写一份后大小单位、时间格式不一致。
enum NativeFormatter {

    static func bytes(_ raw: String) -> String {
        guard let value = Int64(raw) else { return raw }
        return bytes(value)
    }

    static func bytes(_ byteCount: Int64) -> String {
        if byteCount <= 0 { return "—" }
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = Double(byteCount)
        var index = 0
        while value >= 1024.0 && index < units.count - 1 {
            value /= 1024.0
            index += 1
        }
        if index == 0 { return "\(byteCount) B" }
        let rounded = (value * 10).rounded() / 10
        // Kotlin 的 Double.toString() 在整数时不带小数点，这里保持一致。
        if rounded == rounded.rounded() {
            return "\(Int64(rounded)) \(units[index])"
        }
        return "\(rounded) \(units[index])"
    }

    /// 后端时间形如 `2026-12-13T07:15:12.000Z`，只取到分钟。
    static func time(_ raw: String) -> String {
        if raw.isEmpty { return raw }
        let normalized = raw.replacingOccurrences(of: "T", with: " ")
        if normalized.count >= 16 {
            return String(normalized.prefix(16))
        }
        return raw
    }

    static func symbol(for name: String, isDirectory: Bool) -> String {
        if isDirectory { return "folder.fill" }
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "bmp", "svg":
            return "photo.fill"
        case "mp4", "mov", "mkv", "avi", "webm", "m4v":
            return "video.fill"
        case "mp3", "wav", "flac", "m4a", "aac", "ogg":
            return "music.note"
        case "pdf":
            return "doc.richtext.fill"
        case "doc", "docx", "txt", "md", "rtf":
            return "doc.text.fill"
        case "xls", "xlsx", "csv":
            return "tablecells.fill"
        case "ppt", "pptx", "key":
            return "rectangle.on.rectangle.fill"
        case "zip", "rar", "7z", "tar", "gz":
            return "archivebox.fill"
        case "apk", "ipa", "exe", "dmg", "msi":
            return "shippingbox.fill"
        default:
            return "doc.fill"
        }
    }

    /// 订阅时长：0 表示永久。
    static func duration(_ months: Int64) -> String {
        months == 0 ? "永久" : "\(months) 个月"
    }
}