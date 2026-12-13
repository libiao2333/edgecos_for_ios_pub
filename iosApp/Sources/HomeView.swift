import SwiftUI
import ComposeApp

/// 首页（tab 0）。
///
/// 数据全部来自 `ShellBridge.homeJson()`：最近文件、存储用量、概览四项计数。
/// 拉取式设计 —— 只在首次进入和 `shell.dataRevision` 变化时重新取，
/// 不在这里触发网络请求，避免「刷新 → 版本号变 → 又刷新」的循环。
struct HomeView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    /// 首帧只触发一次网络刷新，之后靠 dataRevision 与下拉刷新。
    @State private var didLoad = false

    struct Payload: Decodable {
        let summary: Summary?
        let quota: Quota?
        let recent: [BridgeFile]
        let loading: Bool
        let error: String?

        struct Summary: Decodable {
            let fileCount: Int64
            let folderCount: Int64
            let recentCount: Int64
            let sharedCount: Int64
        }

        struct Quota: Decodable {
            let quota: String
            let used: String
        }
    }

    var body: some View {
        List {
            Section("最近文件") {
                if let payload = payload, payload.loading, payload.recent.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else if (payload?.recent ?? []).isEmpty {
                    HStack {
                        Spacer()
                        Text("最近无文件")
                            .font(.system(size: 15, weight: .medium))
                        Spacer()
                    }
                    .padding(.vertical, 24)
                } else {
                    ForEach(payload?.recent ?? []) { file in
                        Button {
                            ShellBridge.shared.openFile(id: file.id)
                        } label: {
                            fileRow(file)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let error = payload?.error, !error.isEmpty {
                Section {
                    Text(error).font(.system(size: 13)).foregroundColor(.red)
                }
            }

            Section("存储空间") {
                if let quota = payload?.quota {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: usageRatio(quota))
                            .tint(usageRatio(quota) >= 0.9 ? Color.red : ShellColors.accent)
                        HStack {
                            Text("已用 \(NativeFormatter.bytes(quota.used))")
                            Spacer()
                            Text("共 \(NativeFormatter.bytes(quota.quota))")
                        }
                        .font(.system(size: 13))
                    }
                } else {
                    Text("暂无数据").foregroundColor(.secondary)
                }
            }

            Section("概览") {
                // 2×2 用 Grid 排，内部不再插分隔线：
                // 之前是两个 HStack + 一条 Divider 当成 List 的三行，各带分隔线，拼出错位的横竖线。
                Grid(horizontalSpacing: 16, verticalSpacing: 14) {
                    GridRow {
                        summaryCell("文件", payload?.summary?.fileCount)
                        summaryCell("文件夹", payload?.summary?.folderCount)
                    }
                    GridRow {
                        summaryCell("最近", payload?.summary?.recentCount)
                        summaryCell("分享", payload?.summary?.sharedCount)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable {
            ShellBridge.shared.refreshHome()
        }
        .onAppear {
            pull()
            // 注意不要写成 `if payload == nil`：pull() 一定能把信封解出来，
            // 条件永远不成立，首次进入就再也不会去拉数据（我的页当初就卡在「套餐信息加载中」）。
            if !didLoad {
                didLoad = true
                ShellBridge.shared.refreshHome()
            }
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    private func pull() {
        payload = bridgeDecode(Payload.self, from: ShellBridge.shared.homeJson(), label: "home")
    }

    private func usageRatio(_ quota: Payload.Quota) -> Double {
        let total = Double(quota.quota) ?? 0
        let used = Double(quota.used) ?? 0
        guard total > 0 else { return 0 }
        return min(max(used / total, 0), 1)
    }

    private func fileRow(_ file: BridgeFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: NativeFormatter.symbol(for: file.basename, isDirectory: file.isDirectory))
                .frame(width: 24)
                .foregroundColor(ShellColors.accent)
            Text(file.basename).lineLimit(1)
            Spacer()
            if file.isShared {
                Text("已分享").font(.system(size: 12)).foregroundColor(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(UIColor.tertiaryLabel))
        }
    }

    private func summaryCell(_ title: String, _ value: Int64?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.map { String($0) } ?? "—")
                .font(.system(size: 22, weight: .bold))
            Text(title).font(.system(size: 12)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}