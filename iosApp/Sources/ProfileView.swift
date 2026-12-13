import SwiftUI
import ComposeApp

/// 我的页（tab 3）。
///
/// 圆形头像账号卡 + 套餐存储用量 + 入口列表 + 退出登录。
/// 入口全部走 Kotlin 路由（`openRoute`），这样侧滑返回与导航栈仍以 Kotlin 为准。
struct ProfileView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    @State private var showsLogout = false

    struct Payload: Decodable {
        let user: User?
        let me: Plan?
        let loading: Bool
        let error: String?

        struct User: Decodable {
            let username: String
            let email: String?
        }

        struct Plan: Decodable {
            let plan: PlanInfo?
            let quota: String
            let used: String
            let expireTime: String?

            struct PlanInfo: Decodable {
                let name: String
            }
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Circle()
                        .fill(ShellColors.accent.opacity(0.15))
                        .frame(width: 56, height: 56)
                        .overlay(
                            Text(avatarLetter)
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundColor(ShellColors.accent)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(payload?.user?.username ?? "—")
                            .font(.system(size: 17, weight: .semibold))
                        Text(payload?.me?.plan?.name ?? "未订阅套餐")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("存储空间") {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: usageRatio)
                    HStack {
                        Text("已用 \(NativeFormatter.bytes(payload?.me?.used ?? ""))")
                        Spacer()
                        Text("共 \(NativeFormatter.bytes(payload?.me?.quota ?? ""))")
                    }
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
            }

            Section {
                entryRow("套餐", "creditcard", "plan")
                entryRow("钱包", "wallet.pass", "wallet")
                entryRow("订单", "list.bullet.rectangle", "orders")
                entryRow("工单中心", "envelope", "work-order")
                entryRow("分享管理", "square.and.arrow.up", "share-management")
                entryRow("公告通知", "megaphone", "announcements")
            }

            Section {
                entryRow("设置", "gearshape", "settings")
                entryRow("关于", "info.circle", "about")
                entryRow("开源致谢", "heart", "oss")
                entryRow("用户协议", "doc.text", "legal-agreement")
                entryRow("隐私政策", "hand.raised", "legal-privacy")
            }

            Section {
                Button(role: .destructive) {
                    showsLogout = true
                } label: {
                    Text("退出登录").frame(maxWidth: .infinity, alignment: .center)
                }
            }

            if let error = payload?.error, !error.isEmpty {
                Section {
                    Text(error).font(.system(size: 13)).foregroundColor(.red)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable {
            ShellBridge.shared.refreshPlans()
        }
        .confirmationDialog("退出登录", isPresented: $showsLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                ShellBridge.shared.logout()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新登录才能访问文件")
        }
        .onAppear {
            pull()
            if payload == nil { ShellBridge.shared.refreshPlans() }
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    private func pull() {
        payload = bridgeDecode(Payload.self, from: ShellBridge.shared.profileJson(), label: "profile")
    }

    private var avatarLetter: String {
        let name = payload?.user?.username ?? ""
        return name.isEmpty ? "?" : String(name.prefix(1)).uppercased()
    }

    private var usageRatio: Double {
        guard let me = payload?.me else { return 0 }
        let total = Double(me.quota) ?? 0
        let used = Double(me.used) ?? 0
        guard total > 0 else { return 0 }
        return min(max(used / total, 0), 1)
    }

    private func entryRow(_ title: String, _ icon: String, _ route: String) -> some View {
        Button {
            ShellBridge.shared.openRoute(key: route)
        } label: {
            HStack {
                Image(systemName: icon)
                    .frame(width: 26)
                    .foregroundColor(ShellColors.accent)
                Text(title).foregroundColor(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(UIColor.tertiaryLabel))
            }
        }
    }
}