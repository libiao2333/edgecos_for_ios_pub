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

/// 底部 Tab 定义。图标全部用 Apple SF Symbols。
struct ShellTab {
    let label: String
    let icon: String
    let selectedIcon: String
}

let shellTabs: [ShellTab] = [
    ShellTab(label: "首页", icon: "house", selectedIcon: "house.fill"),
    ShellTab(label: "文件", icon: "folder", selectedIcon: "folder.fill"),
    ShellTab(label: "传输", icon: "arrow.up.arrow.down", selectedIcon: "arrow.up.arrow.down"),
    ShellTab(label: "我的", icon: "person.crop.circle", selectedIcon: "person.crop.circle.fill"),
]

/// 原生浮动胶囊 TabBar：真毛玻璃材质 + spring 选中动效。
/// 原生浮动胶囊 TabBar。
///
/// 选中态是跟在手指后面滑动的胶囊（`matchedGeometryEffect`），
/// 切换时带系统同款 spring + 选中触感，而不是「原地淡入淡出」。
struct NativeTabBar: View {
    let selectedIndex: Int
    let isDark: Bool
    let onSelect: (Int) -> Void

    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<shellTabs.count, id: \.self) { index in
                item(at: index)
            }
        }
        .padding(5)
        .frame(height: 54)
        // 胶囊靠三层叠出来：毛玻璃底 → 顶部高光 → 白色描边，
        // 再加一层投影，才看得出是「浮」在内容上面的，而不是贴在底部的横条。
        .background {
            ZStack {
                Capsule(style: .continuous).fill(.ultraThinMaterial)
                Capsule(style: .continuous).fill(
                    LinearGradient(
                        colors: isDark
                            ? [Color.white.opacity(0.10), Color.white.opacity(0.02)]
                            : [Color.white.opacity(0.55), Color.white.opacity(0.14)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.70), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(isDark ? 0.55 : 0.13), radius: 18, x: 0, y: 8)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: selectedIndex)
    }

    private func item(at index: Int) -> some View {
        let selected = index == selectedIndex
        let tab = shellTabs[index]
        return Button {
            guard index != selectedIndex else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            onSelect(index)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: selected ? tab.selectedIcon : tab.icon)
                    .font(.system(size: 19, weight: selected ? .semibold : .regular))
                Text(tab.label)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(isDark ? Color.white.opacity(0.14) : Color.white)
                        .shadow(
                            color: Color.black.opacity(isDark ? 0.0 : 0.10),
                            radius: 5,
                            x: 0,
                            y: 2
                        )
                        .matchedGeometryEffect(id: "tabSelection", in: selection)
                }
            }
            .foregroundColor(selected ? ShellColors.label(isDark) : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 文件页圆形加号按钮：点击弹出系统 `Menu`（和「文件」App 的加号一致），
/// 不再自绘 sheet，也就没有那段奇怪的弹出动画。
struct NativeFilesFab: View {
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
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 56, height: 56)
                .background(Circle().fill(ShellColors.accent))
                .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 4)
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
    let onBack: () -> Void
    let onTrailing: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(title)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(ShellColors.label(isDark))
                Spacer()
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
