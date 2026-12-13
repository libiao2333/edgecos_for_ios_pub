import SwiftUI
import ComposeApp

/// 传输页（tab 2）。
///
/// 队列本身活在 Kotlin 侧（上传/下载协程在里面推进度），这里只负责展示：
/// 拉 `ShellBridge.transferJson()`，进度变化由 `shell.dataRevision` 驱动重拉。
struct TransferView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    @State private var index: Int = 0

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

        var isUpload: Bool { direction == "upload" }
        var isRunning: Bool { status == "running" }
        var isFailed: Bool { status == "failed" }
    }

    private var filtered: [Item] {
        (payload?.items ?? []).filter { index == 0 ? $0.isUpload : !$0.isUpload }
    }

    var body: some View {
        VStack(spacing: 0) {
            NativeSegmentedPill(
                options: ["上传", "下载"],
                selectedIndex: index,
                isDark: shell.isDark,
                onSelect: { index = $0 }
            )
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 10)

            if filtered.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(filtered) { item in
                        row(item)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable { ShellBridge.shared.refreshTransfers() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear(perform: reload)
        .onChange(of: shell.dataRevision) { _ in reload() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: index == 0 ? "arrow.up.circle" : "arrow.down.circle")
                .font(.system(size: 42, weight: .light))
                .foregroundColor(.secondary)
            Text(index == 0 ? "暂无上传任务" : "暂无下载任务")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.secondary)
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
        HStack(spacing: 12) {
            Image(systemName: item.isUpload ? "arrow.up.doc.fill" : "arrow.down.doc.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(item.isFailed ? .red : ShellColors.accent)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 6) {
                Text(item.fileName)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if item.isRunning {
                    ProgressView(value: min(max(item.progress, 0), 1))
                        .progressViewStyle(.linear)
                        .tint(ShellColors.accent)
                }

                Text(subtitle(item))
                    .font(.system(size: 12))
                    .foregroundColor(item.isFailed ? .red : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if item.isRunning {
                Text("\(Int((min(max(item.progress, 0), 1)) * 100))%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            } else {
                Image(systemName: item.isFailed ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundColor(item.isFailed ? .red : .green)
            }
        }
        .padding(.vertical, 4)
    }

    private func subtitle(_ item: Item) -> String {
        if let message = item.message, !message.isEmpty { return message }
        switch item.status {
        case "success": return "已完成 · \(NativeFormatter.bytes(item.size))"
        case "failed": return "失败 · 点击右上角清除"
        default: return "传输中 · \(NativeFormatter.bytes(item.size))"
        }
    }

    private func reload() {
        payload = bridgeDecode(Payload.self, from: ShellBridge.shared.transferJson(), label: "transfers")
    }
}