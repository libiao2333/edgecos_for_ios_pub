import SwiftUI
import UIKit

/// 与 Compose 主题逐项对齐的 iOS 系统色。
enum ShellColors {
    static let backgroundLight = Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 247.0 / 255.0)
    static let backgroundDark = Color.black
    static let accent = Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0)
    static let red = Color(red: 1.0, green: 59.0 / 255.0, blue: 48.0 / 255.0)
    static let orange = Color(red: 1.0, green: 149.0 / 255.0, blue: 0.0)

    static func background(_ isDark: Bool) -> Color {
        isDark ? backgroundDark : backgroundLight
    }

    static func label(_ isDark: Bool) -> Color {
        isDark ? .white : .black
    }
}

/// 文件页「加号」：系统 `Menu`，放在大标题右侧（和「文件」App 的加号一致）。
///
/// 之前是浮在 TabBar 右边的大圆按钮，会和胶囊压边、层级也说不清；
/// 挪进标题栏后由系统 Menu 弹窗接管，点击热区与动效都是原生的。
struct NativeAddMenu: View {
    let onUpload: () -> Void
    let onCreateFolder: () -> Void

    var body: some View {
        Menu {
            Button {
                onUpload()
            } label: {
                Label("上传文件", systemImage: "arrow.up.doc")
            }
            Button {
                onCreateFolder()
            } label: {
                Label("新建文件夹", systemImage: "folder.badge.plus")
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 26))
                .foregroundColor(ShellColors.accent)
        }
        .menuStyle(.button)
    }
}

/// 系统风格的分段胶囊：外层浅灰轨道 + 内层滑块，直接浮在页面背景上。
///
/// 刻意不放在 `List` 行里 —— 白色行底 + 分段条会套出「两层底」，
/// 和系统「音乐」App 那种贴在大标题下的分段控件不是一回事。
struct NativeSegmentedPill: View {
    let options: [String]
    let selectedIndex: Int
    let isDark: Bool
    let onSelect: (Int) -> Void

    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let selected = index == selectedIndex
                Button {
                    guard index != selectedIndex else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    onSelect(index)
                } label: {
                    Text(options[index])
                        .font(.system(size: 15, weight: selected ? .semibold : .regular))
                        .foregroundColor(selected ? ShellColors.label(isDark) : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selectedFill)
                                    .shadow(
                                        color: Color.black.opacity(isDark ? 0.45 : 0.08),
                                        radius: 3,
                                        x: 0,
                                        y: 1
                                    )
                                    .matchedGeometryEffect(id: "segmentPill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(trackFill)
        )
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: selectedIndex)
    }

    private var trackFill: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.05)
    }

    private var selectedFill: Color {
        isDark ? Color(red: 0.25, green: 0.25, blue: 0.27) : .white
    }
}

/// 液态玻璃条底：超薄毛玻璃 + 顶部高光 + 底部发丝线。
///
/// 不用 iOS 26 的 `.glassEffect`（deploymentTarget 是 16，直接引用新 API 在旧 SDK 上编译不过），
/// 用材质加高光模拟同一观感：内容从底下滑过去时能看到透光与模糊。
struct GlassBarBackground: View {
    let isDark: Bool

    var body: some View {
        ZStack {
            if isDark {
                // 深色下不要材质也不要渐变：白色高光会在状态栏底下压出一条灰带，
                // 跟黑色内容区拼接起来很明显。深色直接铺纯背景色。
                Rectangle().fill(ShellColors.backgroundDark)
            } else {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.50), Color.white.opacity(0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }
}

/// iOS Large Title 导航栏 + 可选面包屑。
struct NativeHeader: View {
    let title: String
    let isDark: Bool
    let showsBreadcrumb: Bool
    let breadcrumb: [String]
    let canGoUp: Bool
    let trailingTitle: String?
    /// 右侧附加控件（目前只有文件页的加号 Menu）。
    var trailingMenu: AnyView? = nil
    let onBack: () -> Void
    let onTrailing: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(ShellColors.label(isDark))
                Spacer()
                if let trailingMenu = trailingMenu {
                    trailingMenu
                }
                if let trailingTitle = trailingTitle {
                    Button(trailingTitle, action: onTrailing)
                        .font(.system(size: 15))
                        .foregroundColor(ShellColors.accent)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)

            if showsBreadcrumb {
                breadcrumbRow
                    .frame(height: 32)
            }
        }
        .padding(.top, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GlassBarBackground(isDark: isDark)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            if !isDark {
                Rectangle()
                    .fill(Color.primary.opacity(0.07))
                    .frame(height: 0.5)
            }
        }
    }

    private var breadcrumbRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if canGoUp {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(ShellColors.accent)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(breadcrumb.indices, id: \.self) { index in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.secondary)
                    }
                    Text(breadcrumb[index])
                        .font(.system(size: 13))
                        .foregroundColor(
                            index == breadcrumb.count - 1
                                ? ShellColors.label(isDark)
                                : Color.secondary
                        )
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
