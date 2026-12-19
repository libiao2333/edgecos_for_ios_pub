import SwiftUI
import ComposeApp

/// 文件页（tab 1）。
///
/// 系统 `List` + `.insetGrouped`：图标 / 名称 / 大小时间 / 已分享角标，
/// 点文件夹进下一级、点文件进预览，长按走系统 `contextMenu`（不再是自绘弹窗）。
/// 路径与面包屑由原生外壳负责，这里只画内容。
struct FilesView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    /// 首帧只触发一次网络刷新，之后靠 dataRevision 与下拉刷新。
    @State private var didLoad = false

    struct Payload: Decodable {
        let items: [BridgeFile]
        let loading: Bool
        let error: String?
    }

    var body: some View {
        List {
            if let payload, payload.loading, payload.items.isEmpty {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 24)
                }
            } else if let payload = payload, payload.items.isEmpty {
                Section {
                    if let error = payload.error, !error.isEmpty {
                        Text(error).font(.system(size: 13)).foregroundColor(.red)
                    } else {
                        emptyState
                    }
                }
            } else {
                Section {
                    ForEach(payload?.items ?? []) { file in
                        row(file)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if file.isDirectory {
                                    ShellBridge.shared.openDirectory(id: file.id)
                                } else {
                                    ShellBridge.shared.openFile(id: file.id)
                                }
                            }
                            .contextMenu {
                                Button {
                                    ShellBridge.shared.fileActionOn(id: file.id, kind: "open")
                                } label: {
                                    Label("打开", systemImage: "eye")
                                }
                                Button {
                                    ShellBridge.shared.fileActionOn(id: file.id, kind: "share")
                                } label: {
                                    Label("分享", systemImage: "square.and.arrow.up")
                                }
                                Button {
                                    ShellBridge.shared.fileActionOn(id: file.id, kind: "direct")
                                } label: {
                                    Label("直链", systemImage: "link")
                                }
                                if !file.isDirectory {
                                    Button {
                                        ShellBridge.shared.fileActionOn(id: file.id, kind: "download")
                                    } label: {
                                        Label("下载", systemImage: "arrow.down.circle")
                                    }
                                }
                                // 菜单里的 Label + role 组合不会给图标上色，显式染红才稳
                                Button(role: .destructive) {
                                    ShellBridge.shared.fileActionOn(id: file.id, kind: "delete")
                                } label: {
                                    Label("删除", systemImage: "trash")
                                        .labelStyle(.titleAndIcon)
                                        .foregroundColor(.red)
                                        .tint(.red)
                                }
                            }
                    }
                }
            }

        }
        .listStyle(.insetGrouped)
        .refreshable {
            ShellBridge.shared.refreshFileList()
        }
        .onAppear {
            pull()
            // 不要写成 `if payload == nil`：pull() 一定能把信封解出来，条件永远不成立，
            // 首次进入就再也不会拉数据（我的页当初就卡在「套餐信息加载中」）。
            if !didLoad {
                didLoad = true
                ShellBridge.shared.refreshFileList()
            }
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    private func pull() {
        payload = bridgeDecode(Payload.self, from: ShellBridge.shared.filesJson(), label: "files")
    }

    private func row(_ file: BridgeFile) -> some View {
        HStack(spacing: 12) {
            // 与「文件」App 一致：图标偏大、左侧固定列宽，两行文字紧贴
            Image(systemName: NativeFormatter.symbol(for: file.basename, isDirectory: file.isDirectory))
                .font(.system(size: 22))
                .frame(width: 30)
                .foregroundColor(file.isDirectory ? ShellColors.accent : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(file.basename)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(file.isDirectory ? "文件夹" : NativeFormatter.bytes(file.size))
                    Text("·")
                    let timeText = NativeFormatter.time(file.lastmod)
                    Text(timeText.isEmpty ? "—" : timeText)
                }
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            if file.isShared {
                Text("已分享")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(ShellColors.accent.opacity(0.12)))
                    .foregroundColor(ShellColors.accent)
            }

            if file.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(UIColor.tertiaryLabel))
            }
        }
        .padding(.vertical, 4)
    }

    /// `ContentUnavailableView` 是 iOS 17 API，deploymentTarget 是 16，这里手写。
    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 36))
                .foregroundColor(Color(UIColor.tertiaryLabel))
            Text("当前目录为空").font(.system(size: 15, weight: .medium))
            Text("点击下方「上传 / 新建」上传文件或新建文件夹")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}