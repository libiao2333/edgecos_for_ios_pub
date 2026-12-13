import SwiftUI
import ComposeApp

/// 传输页（tab 2）。
///
/// 传输队列完全在 Kotlin 侧（协程推进度），这里只做展示：
/// 拉 `ShellBridge.transferJson()`，进度变化由 `shell.dataRevision` 驱动重新解码。
struct TransferView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    /// 首帧只触发一次网络刷新，之后靠 dataRevision 与下拉刷新。
    @State private var didLoad = false
    @State private var selectedIndex: Int = 0

    struct Payload: Decodable {
        let items: [Item]
        let loading: Bool
        let error: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            items = try container.decodeIfPresent([Item].self, forKey: .items) ?? []
            loading = try container.decodeIfPresent(Bool.self, forKey: .loading) ?? false
            error = try container.decodeIfPresent(String.self, forKey: .error)
        }

        enum CodingKeys: String, CodingKey { case items, loading, error }
    }

    struct Item: Decodable, Identifiable {
        let id: String
        let fileName: String
        let direction: String
        let status: String
        let progress: Double
        let message: String?
        let size: Int64

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
            fileName = try container.decodeIfPresent(String.self, forKey: .fileName) ?? ""
            direction = try container.decodeIfPresent(String.self, forKey: .direction) ?? ""
            status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
            progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 0
            message = try container.decodeIfPresent(String.self, forKey: .message)
            size = try container.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        }

        enum CodingKeys: String, CodingKey {
            case id, fileName, direction, status, progress, message, size
        }

        var isUpload: Bool { direction == "upload" }
        var isRunning: Bool { status == "running" }
    }

    private var filtered: [Item] {
        (payload?.items ?? []).filter { selectedIndex == 0 ? $0.isUpload : !$0.isUpload }
    }

    var body: some View {
        VStack(spacing: 0) {
            NativeSegmentedPill(
                options: ["上传", "下载"],
                selectedIndex: selectedIndex,
                isDark: shell.isDark,
                onSelect: { selectedIndex = $0 }
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            pull()
            // 不要写成 `if payload == nil`：pull() 一定能把信封解出来，条件永远不成立，
            // 首次进入就再也不会拉数据（我的页当初就卡在「套餐信息加载中」）。
            if !didLoad {
                didLoad = true
                ShellBridge.shared.refreshTransfers()
            }
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    @ViewBuilder
    private var content: some View {
        if payload?.loading == true && filtered.isEmpty {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 24)
        } else if filtered.isEmpty {
            emptyState
        } else {
            List {
                ForEach(filtered) { item in
                    row(item)
                }
                if let error = payload?.error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 13))
                        .foregroundColor(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { ShellBridge.shared.refreshTransfers() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Text(selectedIndex == 0 ? "暂无上传任务" : "暂无下载任务")
                .font(.system(size: 16, weight: .semibold))
            if let error = payload?.error, !error.isEmpty {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Spacer()
            Spacer()
        }
    }

    private func row(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(item.fileName)
                    .font(.system(size: 15))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                Text(statusText(item))
                    .font(.system(size: 12))
                    .foregroundColor(statusColor(item))
            }

            if item.isRunning {
                ProgressView(value: clampedProgress(item))
                    .tint(ShellColors.accent)
            }

            Text(subtitle(item))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func statusText(_ item: Item) -> String {
        switch item.status {
        case "running":
            return "\(Int(clampedProgress(item) * 100))%"
        case "success":
            return "已完成"
        case "failed":
            return "失败"
        default:
            return item.status
        }
    }

    private func statusColor(_ item: Item) -> Color {
        switch item.status {
        case "running":
            return .secondary
        case "success":
            return .green
        case "failed":
            return .red
        default:
            return .secondary
        }
    }

    private func subtitle(_ item: Item) -> String {
        var text = NativeFormatter.bytes(item.size)
        if let message = item.message, !message.isEmpty {
            text += " · \(message)"
        }
        return text
    }

    private func clampedProgress(_ item: Item) -> Double {
        min(max(item.progress, 0), 1)
    }

    private func pull() {
        payload = bridgeDecode(
            Payload.self,
            from: ShellBridge.shared.transferJson(),
            label: "transfer"
        )
    }
}
