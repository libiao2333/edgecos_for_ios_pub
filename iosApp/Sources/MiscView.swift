import SwiftUI
import ComposeApp

/// 「其余」次级页面：公告、工单中心、分享管理、关于、开源致谢、协议、文件预览。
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
                            ShellBridge.shared.readAnnouncement(id: item.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    if !item.isRead {
                                        Circle().fill(ShellColors.accent).frame(width: 7, height: 7)
                                    }
                                    Text(item.title)
                                        .font(.system(size: 15, weight: item.isRead ? .regular : .semibold))
                                        .foregroundColor(.primary)
                                    Spacer()
                                }
                                Text(item.content)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                                Text(NativeFormatter.time(item.createdAt))
                                    .font(.system(size: 11))
                                    .foregroundColor(Color(UIColor.tertiaryLabel))
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            errorSection(announcements?.error)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshAnnouncements() }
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
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.title)
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                Text(item.status)
                                    .font(.system(size: 11))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                                    .foregroundColor(.secondary)
                            }
                            Text(item.content)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                            Text(NativeFormatter.time(item.createdAt))
                                .font(.system(size: 11))
                                .foregroundColor(Color(UIColor.tertiaryLabel))
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            errorSection(workOrders?.error)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshWorkOrders() }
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
                            Text(file.basename).font(.system(size: 15))
                            Text(file.activeShare.map { "提取码 \($0.extractionCode ?? "无")" } ?? "")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Button("取消分享", role: .destructive) {
                                ShellBridge.shared.closeShareOn(id: file.id)
                            }
                            .font(.system(size: 13))
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            errorSection(shares?.error)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshShares() }
    }

    // MARK: - 文件预览

    private var previewPage: some View {
        List {
            if let file = preview?.file {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(file.basename).font(.system(size: 17, weight: .semibold))
                        Text(file.isDirectory ? "文件夹" : NativeFormatter.bytes(file.size))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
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
        .scrollContentBackground(.hidden)
    }

    // MARK: - 关于 / 致谢 / 协议

    private var aboutPage: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 44))
                        .foregroundColor(ShellColors.accent)
                    Text("EdgeCOS").font(.system(size: 20, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }
            Section {
                Button {
                    ShellBridge.shared.message(text: "访问 https://user.edgecos.com")
                } label: {
                    Text("官网")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var openSourcePage: some View {
        List {
            Section("开源组件") {
                Text("Kotlin Multiplatform").font(.system(size: 14))
                Text("Ktor").font(.system(size: 14))
                Text("Compose Multiplatform").font(.system(size: 14))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var legalPage: some View {
        ScrollView {
            Text(route == "legal-privacy" ? "隐私政策" : "用户协议")
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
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

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundColor(.secondary).font(.system(size: 14))
            Spacer(minLength: 12)
            Text(value).font(.system(size: 14)).multilineTextAlignment(.trailing)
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