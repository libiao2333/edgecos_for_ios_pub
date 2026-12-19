import SwiftUI
import UIKit
import ComposeApp

/// 「其余」次级页面：公告、工单中心、分享管理、文件预览、关于、开源致谢、协议。
///
/// 一个视图按 route 分发，避免七个只有几十行的文件各自维护一套导航栏逻辑；
/// 标题与返回按钮仍由系统导航栏（`AppShell.page(for:)`）提供。
struct MiscView: View {
    @ObservedObject var shell: ShellModel
    let route: String

    @State private var announcements: AnnouncementsPayload?
    @State private var workOrders: WorkOrdersPayload?
    @State private var shares: SharesPayload?
    @State private var preview: PreviewPayload?
    /// 正在查看的公告（非空时弹出完整正文）
    @State private var announcementDetail: AnnouncementsPayload.Item?
    /// 正在查看的工单（非空时弹出详情 + 回复）
    @State private var workOrderDetail: WorkOrdersPayload.Item?

    struct AnnouncementsPayload: Decodable {
        let items: [Item]
        let loading: Bool
        let error: String?

        struct Item: Decodable, Identifiable {
            let id: Int64
            let title: String
            let content: String
            let createdAt: String
            let isRead: Bool
        }
    }

    struct WorkOrdersPayload: Decodable {
        let items: [Item]
        let loading: Bool
        let error: String?

        struct Item: Decodable, Identifiable {
            let id: Int64
            let title: String
            let content: String
            let category: String
            let status: String
            let createdAt: String
            let workOrderReplies: [Reply]?

            struct Reply: Decodable, Identifiable {
                let id: Int64
                let content: String
                let isAdminReply: Bool
                let createdAt: String
            }

            enum CodingKeys: String, CodingKey {
                case id, title, content, category, status, createdAt
                case workOrderReplies = "WorkOrderReplies"
            }
        }
    }

    struct SharesPayload: Decodable {
        let items: [BridgeFile]
        let loading: Bool
        let error: String?
    }

    struct PreviewPayload: Decodable {
        let file: BridgeFile?
    }

    var body: some View {
        Group {
            switch route {
            case "announcements":
                announcementList
            case "work-order":
                workOrderList
            case "share-management":
                shareList
            case "preview":
                previewPage
            case "about":
                aboutPage
            case "oss":
                openSourcePage
            case "legal-agreement", "legal-privacy":
                legalPage
            default:
                Text("页面不存在").foregroundColor(.secondary)
            }
        }
        .onAppear {
            pull()
            refresh()
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    // MARK: - 公告

    private var announcementList: some View {
        List {
            if (announcements?.items ?? []).isEmpty {
                Section {
                    if announcements?.loading == true {
                        ProgressView()
                    } else {
                        Text("暂无公告").foregroundColor(.secondary)
                    }
                }
            } else {
                Section {
                    ForEach(announcements?.items ?? []) { item in
                        Button {
                            // 先标记已读，再打开完整正文
                            ShellBridge.shared.readAnnouncement(id: item.id)
                            announcementDetail = item
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    if !item.isRead {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Color(red: 255 / 255, green: 59 / 255, blue: 48 / 255))
                                            .frame(width: 8, height: 8)
                                    }
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.primary)
                                }
                                Text(NativeFormatter.time(item.createdAt))
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                                Text(item.content)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            errorSection(announcements?.error)
        }
        .listStyle(.insetGrouped)
        .refreshable { ShellBridge.shared.refreshAnnouncements() }
        .sheet(item: $announcementDetail) { item in
            AnnouncementDetailSheet(
                title: item.title,
                time: NativeFormatter.time(item.createdAt),
                content: item.content,
                isDark: shell.isDark
            )
        }
    }

    // MARK: - 工单

    private var workOrderList: some View {
        List {
            if (workOrders?.items ?? []).isEmpty {
                Section {
                    if workOrders?.loading == true {
                        ProgressView()
                    } else {
                        Text("暂无工单").foregroundColor(.secondary)
                    }
                }
            } else {
                Section {
                    ForEach(workOrders?.items ?? []) { item in
                        Button {
                            workOrderDetail = item
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text(workOrderStatusLabel(item.status))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(workOrderStatusColor(item.status))
                                }
                                Text(workOrderCategoryLabel(item.category))
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                                Text(item.content)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                                Text(NativeFormatter.time(item.createdAt))
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                                if let replies = item.workOrderReplies, !replies.isEmpty {
                                    Text("共 \(replies.count) 条回复")
                                        .font(.system(size: 12))
                                        .foregroundColor(ShellColors.accent)
                                }
                            }
                            .padding(.vertical, 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .overlay(alignment: .trailing) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            errorSection(workOrders?.error)
        }
        .listStyle(.insetGrouped)
        .refreshable { ShellBridge.shared.refreshWorkOrders() }
        .sheet(item: $workOrderDetail) { item in
            // 每次都从最新的列表里取：回复发出后列表会刷新，sheet 内容跟着更新
            let latest = (workOrders?.items ?? []).first { $0.id == item.id } ?? item
            WorkOrderDetailSheet(
                title: latest.title,
                meta: "\(workOrderCategoryLabel(latest.category)) · \(NativeFormatter.time(latest.createdAt))",
                statusText: workOrderStatusLabel(latest.status),
                content: latest.content,
                replies: latest.workOrderReplies ?? [],
                isDark: shell.isDark,
                onSend: { text in
                    ShellBridge.shared.replyWorkOrder(id: latest.id, content: text)
                }
            )
        }
    }

    // MARK: - 分享管理

    private var shareList: some View {
        List {
            if (shares?.items ?? []).isEmpty {
                Section {
                    if shares?.loading == true {
                        ProgressView()
                    } else {
                        Text("暂无分享").foregroundColor(.secondary)
                    }
                }
            } else {
                Section {
                    ForEach(shares?.items ?? []) { file in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 12) {
                                Image(systemName: NativeFormatter.symbol(for: file.basename, isDirectory: file.isDirectory))
                                    .font(.system(size: 20))
                                    .frame(width: 28)
                                    .foregroundColor(file.isDirectory ? ShellColors.accent : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.basename)
                                        .font(.system(size: 15, weight: .semibold))
                                    Text(shareDetail(file))
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                            }
                            HStack {
                                Spacer()
                                Button("复制链接") {
                                    copyShareLink(file)
                                }
                                Button("取消分享", role: .destructive) {
                                    ShellBridge.shared.closeShareOn(id: file.id)
                                }
                                .font(.system(size: 13))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            errorSection(shares?.error)
        }
        .listStyle(.insetGrouped)
        .refreshable { ShellBridge.shared.refreshShares() }
    }

    // MARK: - 文件预览

    private var previewPage: some View {
        List {
            if let file = preview?.file {
                Section {
                    VStack(alignment: .center, spacing: 12) {
                        Image(systemName: NativeFormatter.symbol(for: file.basename, isDirectory: file.isDirectory))
                            .font(.system(size: 24))
                            .foregroundColor(file.isDirectory ? ShellColors.accent : .secondary)
                        Text(file.basename).font(.system(size: 17, weight: .semibold))
                        Text(file.isDirectory ? "文件夹" : NativeFormatter.bytes(file.size))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }

                Section("文件信息") {
                    infoRow("路径", file.filename)
                    infoRow("修改时间", NativeFormatter.time(file.lastmod))
                    infoRow("类型", file.isDirectory ? "文件夹" : "文件")
                    infoRow("分享状态", file.isShared ? "已分享" : "未分享")
                }

                Section {
                    Button("用直链打开") { ShellBridge.shared.previewDirectLink() }
                    Button("创建分享") { ShellBridge.shared.previewShare() }
                }
            } else {
                Text("未选择文件").foregroundColor(.secondary)
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 关于 / 致谢 / 协议

    private var aboutPage: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    // 用真正的应用图标（欢迎页那张），不要再拿 SF Symbol 的云朵顶上去
                    if let icon = UIImage(named: "AppIconBadge") {
                        Image(uiImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 5)
                    } else {
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 56))
                            .foregroundColor(ShellColors.accent)
                            .frame(width: 88, height: 88)
                    }
                    Text("EdgeCOS").font(.system(size: 20, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }

            Section("更新") {
                Button {
                    ShellBridge.shared.message(text: "当前已是最新版本")
                } label: {
                    navRow("检查更新", systemImage: "arrow.clockwise")
                }
            }

            Section("法律与协议") {
                Button {
                    ShellBridge.shared.openRoute(key: "legal-agreement")
                } label: {
                    navRow("用户服务协议", systemImage: "info.circle")
                }
                Button {
                    ShellBridge.shared.openRoute(key: "legal-privacy")
                } label: {
                    navRow("隐私政策", systemImage: "lock.fill")
                }
            }

            Section("开源") {
                Button {
                    ShellBridge.shared.openRoute(key: "oss")
                } label: {
                    navRow("开源致谢", systemImage: "star.fill")
                }
            }

            Section {
                Button {
                    openWebsite()
                } label: {
                    navRow("访问官网", systemImage: "safari")
                }
            }

            // 诊断：定位「重启后要重新登录」到底是哪一种情况 ——
            // Bundle ID 变了（换签名把包名改成 TEAMID.edgecos，容器跟着换，NSUserDefaults 归零），
            // 还是 Cookie 根本没写进磁盘（会话缓存 = 未保存）。
            Section("诊断") {
                infoRow("版本", appVersion)
                infoRow("构建号", appBuild)
                infoRow("Bundle ID", Bundle.main.bundleIdentifier ?? "-")
                infoRow("冷启动次数", "\(diagnosticLaunchCount)")
                infoRow("会话缓存", sessionCacheState)
                infoRow("上次恢复", shell.restoreStatus.isEmpty ? "-" : shell.restoreStatus)
            }
        }
        .listStyle(.insetGrouped)
    }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "-"
    }

    private var appBuild: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "-"
    }

    private var diagnosticLaunchCount: Int {
        UserDefaults.standard.integer(forKey: "edgecos.diagnostic.launchCount")
    }

    /// Kotlin 侧把 JWT 存在同一个 NSUserDefaults 的 `edgecos.session.cookie` 里。
    private var sessionCacheState: String {
        let raw = UserDefaults.standard.string(forKey: "edgecos.session.cookie") ?? ""
        return raw.isEmpty ? "未保存（重启必掉登录）" : "已保存 \(raw.count) 字节"
    }

    private var openSourcePage: some View {
        List {
            Section("开源项目") {
                ForEach(ossItems) { item in
                    HStack {
                        Text(item.name).font(.system(size: 15))
                        Spacer(minLength: 12)
                        Text(item.license)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var legalPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(legalParagraphs.indices, id: \.self) { index in
                    let pair = legalParagraphs[index]
                    Text(pair.heading)
                        .font(.system(size: 15, weight: .semibold))
                    Text(pair.body)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
            }
            .padding(24)
        }
    }

    private var legalParagraphs: [(heading: String, body: String)] {
        if route == "legal-privacy" {
            return [
                ("一、我们收集的信息", "为提供云存储服务，我们会收集账号信息（用户名、邮箱）、文件元数据（文件名、大小、修改时间）以及必要的设备与日志信息。"),
                ("二、信息的使用", "收集的信息仅用于文件同步、空间统计、故障排查与安全防护，不会用于与服务无关的用途。"),
                ("三、信息的存储与保护", "文件内容存储于 EdgeCOS 云端节点，传输过程使用 HTTPS 加密。我们采取访问控制与审计措施防止未授权访问。"),
                ("四、信息的共享", "除法律法规要求或你主动创建分享链接外，我们不会向第三方提供你的文件内容。"),
                ("五、你的权利", "你可以随时查看、修改、删除自己的文件，也可以注销账号。注销后相关数据将按法规要求处理。"),
            ]
        }
        return [
            ("一、服务内容", "EdgeCOS 提供边缘云存储、文件上传下载、分享与预览等服务。部分功能需登录后使用。"),
            ("二、账号与安全", "你应妥善保管账号密码，不得将账号转借他人。因账号泄露造成的损失由使用者自行承担。"),
            ("三、使用规范", "不得上传违法、侵权或恶意内容。我们有权对违规内容采取限制措施并保留追究责任的权利。"),
            ("四、套餐与计费", "套餐、流量与存储配额以购买页面展示为准。虚拟商品一经使用，除服务故障外不支持退款。"),
            ("五、服务变更与终止", "我们可能因业务调整变更或终止部分服务，重大变更将提前公告。"),
            ("六、免责声明", "因不可抗力、网络故障或第三方原因导致的服务中断，我们将尽力恢复但不承担超出法定范围的赔偿责任。"),
        ]
    }

    // MARK: - 公共

    private func refresh() {
        switch route {
        case "announcements":
            ShellBridge.shared.refreshAnnouncements()
        case "work-order":
            ShellBridge.shared.refreshWorkOrders()
        case "share-management":
            ShellBridge.shared.refreshShares()
        default:
            break
        }
    }

    private func pull() {
        switch route {
        case "announcements":
            announcements = bridgeDecode(
                AnnouncementsPayload.self,
                from: ShellBridge.shared.announcementsJson(),
                label: "announcements"
            )
        case "work-order":
            workOrders = bridgeDecode(
                WorkOrdersPayload.self,
                from: ShellBridge.shared.workOrdersJson(),
                label: "workOrders"
            )
        case "share-management":
            shares = bridgeDecode(SharesPayload.self, from: ShellBridge.shared.sharesJson(), label: "shares")
        case "preview":
            preview = bridgeDecode(PreviewPayload.self, from: ShellBridge.shared.previewJson(), label: "preview")
        default:
            break
        }
    }

    private func workOrderStatusLabel(_ raw: String) -> String {
        switch raw {
        case "replied": return "已回复"
        case "open", "processing": return "处理中"
        case "closed": return "已关闭"
        case "pending": return "待处理"
        default: return raw
        }
    }

    private func workOrderStatusColor(_ raw: String) -> Color {
        switch raw {
        case "replied": return ShellColors.accent
        case "closed": return .secondary
        default: return ShellColors.orange
        }
    }

    private func workOrderCategoryLabel(_ raw: String) -> String {
        switch raw {
        case "file_download_cdn": return "CDN 下载"
        case "upload": return "上传问题"
        case "account": return "账号问题"
        case "billing": return "计费问题"
        case "other": return "其他"
        default: return raw
        }
    }

    private func shareDetail(_ file: BridgeFile) -> String {
        guard let share = file.activeShare else { return "永久有效" }
        if let code = share.extractionCode, !code.isEmpty {
            return "提取码：\(code)"
        }
        return "永久有效"
    }

    private func copyShareLink(_ file: BridgeFile) {
        guard let share = file.activeShare else { return }
        var text = "https://user.edgecos.com/s/\(share.shareId)"
        if let code = share.extractionCode, !code.isEmpty {
            text += "\n提取码：\(code)"
        }
        UIPasteboard.general.string = text
        ShellBridge.shared.message(text: "分享链接已复制")
    }

    private func openWebsite() {
        guard let url = URL(string: "https://user.edgecos.com") else { return }
        UIApplication.shared.open(url)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary).font(.system(size: 14))
            Spacer(minLength: 12)
            Text(value).font(.system(size: 14)).multilineTextAlignment(.trailing)
        }
    }

    private func navRow(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            // 图标统一用强调色，跟「我的」「设置」里的入口行同一套观感
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(ShellColors.accent)
                .frame(width: 26)
            Text(title)
                .foregroundColor(ShellColors.label(shell.isDark))
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(UIColor.tertiaryLabel))
        }
    }

    @ViewBuilder
    private func errorSection(_ message: String?) -> some View {
        if let message = message, !message.isEmpty {
            Section {
                Text(message).font(.system(size: 13)).foregroundColor(.red)
            }
        }
    }
}

/// 工单详情 + 回复。
///
/// 系统 sheet：正文、回复气泡、底部输入条。回复走后端 `workorder/{id}/reply`，
/// 发送后由 Kotlin 侧重拉列表、`dataRevision` 变化带来新气泡（这里额外做一次本地乐观显示，
/// 免得网络慢时输入框清空了却看不到自己的话）。
private struct WorkOrderDetailSheet: View {
    let title: String
    let meta: String
    let statusText: String
    let content: String
    let replies: [MiscView.WorkOrdersPayload.Item.Reply]
    let isDark: Bool
    let onSend: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @State private var optimistic: [String] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(title)
                                    .font(.system(size: 18, weight: .bold))
                                Spacer()
                                Text(statusText)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(ShellColors.accent)
                            }
                            Text(meta)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }

                        Text(content)
                            .font(.system(size: 15))
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(uiColor: .secondarySystemBackground))
                            )

                        if !replies.isEmpty || !optimistic.isEmpty {
                            Text("回复")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary)
                        }

                        ForEach(replies) { reply in
                            bubble(text: reply.content, isAdmin: reply.isAdminReply)
                        }
                        ForEach(Array(optimistic.enumerated()), id: \.offset) { _, text in
                            bubble(text: text, isAdmin: false)
                        }
                    }
                    .padding(20)
                }

                Divider()

                HStack(spacing: 10) {
                    TextField("回复工单…", text: $draft, axis: .vertical)
                        .lineLimit(1...4)
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color(uiColor: .secondarySystemBackground))
                        )

                    Button("发送") {
                        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        onSend(text)
                        optimistic.append(text)
                        draft = ""
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .navigationTitle("工单详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
    }

    private func bubble(text: String, isAdmin: Bool) -> some View {
        HStack {
            if !isAdmin { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                if isAdmin {
                    Text("官方")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                Text(text)
                    .font(.system(size: 14))
                    .foregroundColor(isAdmin ? ShellColors.label(isDark) : .white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        isAdmin
                            ? Color(uiColor: .secondarySystemBackground)
                            : ShellColors.accent
                    )
            )
            if isAdmin { Spacer(minLength: 40) }
        }
    }
}

/// 公告详情：完整正文，系统 sheet + 可滚动文本。
private struct AnnouncementDetailSheet: View {
    let title: String
    let time: String
    let content: String
    let isDark: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(title)
                        .font(.system(size: 20, weight: .bold))
                    Text(time)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Divider()
                    Text(content)
                        .font(.system(size: 15))
                        .lineSpacing(4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("公告详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
    }
}

/// 与 Compose `OpenSourceScreen` 逐项对齐的开源组件清单。
private struct OssItem: Identifiable {
    let id: String
    let name: String
    let license: String
}

private let ossItems: [OssItem] = [
    OssItem(id: "Kotlin", name: "Kotlin", license: "JetBrains · Apache-2.0"),
    OssItem(id: "Compose Multiplatform", name: "Compose Multiplatform", license: "JetBrains · Apache-2.0"),
    OssItem(id: "Ktor", name: "Ktor", license: "JetBrains · Apache-2.0"),
    OssItem(id: "kotlinx.serialization", name: "kotlinx.serialization", license: "JetBrains · Apache-2.0"),
    OssItem(id: "kotlinx.coroutines", name: "kotlinx.coroutines", license: "JetBrains · Apache-2.0"),
    OssItem(id: "OkHttp", name: "OkHttp", license: "Square · Apache-2.0"),
]


