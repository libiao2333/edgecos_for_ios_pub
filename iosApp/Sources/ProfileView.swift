import SwiftUI
import ComposeApp

/// 我的页（tab 3）。
///
/// 圆形头像账号卡 + 套餐存储/流量用量 + 入口列表。
/// 入口全部走 Kotlin 路由（`openRoute`），侧滑返回与导航栈以 Kotlin 为准。
struct ProfileView: View {
    @ObservedObject var shell: ShellModel

    @State private var payload: Payload?
    /// 首页信封里的存储用量：账户卡里的「存储空间」用它，和原来首页那张卡是同一份数据。
    @State private var homeQuota: HomeQuotaEnvelope?
    /// 首帧只触发一次网络刷新，之后靠 dataRevision 与下拉刷新。
    @State private var didLoad = false

    struct HomeQuotaEnvelope: Decodable {
        let quota: Quota?

        struct Quota: Decodable {
            let quota: String
            let used: String
        }
    }

    struct Payload: Decodable {
        let user: User?
        let me: Plan?
        let loading: Bool
        let error: String?

        struct User: Decodable {
            let username: String
            let email: String?
            let role: String
        }

        struct Plan: Decodable {
            let plan: PlanInfo?
            let quota: String
            let used: String
            let expireTime: String?
            let trafficQuota: String
            let monthlyTrafficUsed: String
            let trafficUsagePercent: Double
            let trafficStatus: String

            struct PlanInfo: Decodable {
                let name: String
            }
        }
    }

    var body: some View {
        List {
            Section("账户") {
                // 整块必须是「一个」单元格：HStack + Divider + VStack 并列写在 Section 里，
                // List 会把它们当成三四个独立行，各带一条分隔线，最后拼出错位的横竖线。
                VStack(alignment: .leading, spacing: 14) {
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
                            HStack(spacing: 6) {
                                Text(payload?.user?.username ?? "—")
                                    .font(.system(size: 17, weight: .semibold))
                                if payload?.user?.role == "admin" {
                                    Text("管理员")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(ShellColors.accent)
                                }
                            }
                            Text(payload?.user?.email ?? "未绑定邮箱")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 0)
                    }

                    Divider()

                    // 套餐名与到期时间（没拿到 myPlan 就不显示，不再画骨架条）
                    if let me = payload?.me {
                        HStack {
                            Text(me.plan?.name ?? "未订阅")
                                .font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Text(expireText(me.expireTime))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }

                    // 存储空间：原来在首页的那张卡，整体搬到账户卡里
                    if let used = storageUsed, let total = storageTotal {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("存储空间").font(.system(size: 13))
                                Spacer()
                                Text("\(NativeFormatter.bytes(used)) / \(NativeFormatter.bytes(total))")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                            ProgressView(value: progress(used, total))
                                .tint(progress(used, total) >= 0.9 ? ShellColors.red : ShellColors.accent)
                        }
                    }

                    // 本月流量（myPlan 里才有）
                    if let me = payload?.me {
                        usageRow(
                            label: "本月流量",
                            used: me.monthlyTrafficUsed,
                            total: me.trafficQuota,
                            progress: trafficRatio(me),
                            color: trafficColor(me)
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            Section("资源管理") {
                entryRow("分享管理", "square.and.arrow.up", "share-management")
                entryRow("工单中心", "envelope", "work-order")
                entryRow("公告通知", "megaphone", "announcements")
            }

            Section("套餐与账单") {
                entryRow("我的套餐", "creditcard", "plan")
                entryRow("我的订单", "list.bullet.rectangle", "orders")
                entryRow("钱包", "wallet.pass", "wallet")
            }

            Section("设置") {
                entryRow("设置", "gearshape", "settings")
            }

            if let error = payload?.error, !error.isEmpty {
                Section {
                    Text(error).font(.system(size: 13)).foregroundColor(.red)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            ShellBridge.shared.refreshPlans()
        }
        .onAppear {
            pull()
            // 不要写成 `if payload == nil`：pull() 一定能把信封解出来，条件永远不成立，
            // 首次进入就再也不会拉数据（我的页当初就卡在「套餐信息加载中」）。
            if !didLoad {
                didLoad = true
                ShellBridge.shared.refreshPlans()
                // 存储用量来自首页那份配额，进「我的」时补拉一次
                ShellBridge.shared.refreshHome()
            }
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    private func pull() {
        payload = bridgeDecode(Payload.self, from: ShellBridge.shared.profileJson(), label: "profile")
        homeQuota = bridgeDecode(HomeQuotaEnvelope.self, from: ShellBridge.shared.homeJson(), label: "home-quota")
    }

    /// 存储用量优先取套餐信息，拿不到就退回首页配额（两者是同一份用户配额）。
    private var storageUsed: String? {
        // 未开通套餐时 Kotlin 侧把 null 归一成空串，空串要走首页配额兜底
        if let used = payload?.me?.used, !used.isEmpty { return used }
        return homeQuota?.quota?.used
    }

    private var storageTotal: String? {
        if let total = payload?.me?.quota, !total.isEmpty { return total }
        return homeQuota?.quota?.quota
    }

    private func progress(_ used: String, _ total: String) -> Double {
        let totalValue = Double(total) ?? 0
        let usedValue = Double(used) ?? 0
        guard totalValue > 0 else { return 0 }
        return min(max(usedValue / totalValue, 0), 1)
    }

    private var avatarLetter: String {
        let name = payload?.user?.username ?? ""
        return name.isEmpty ? "?" : String(name.prefix(1)).uppercased()
    }

    private func expireText(_ expireTime: String?) -> String {
        guard let expireTime, !expireTime.isEmpty else { return "永久" }
        return "到期 \(expireTime)"
    }

    private func storageRatio(_ me: Payload.Plan) -> Double {
        let total = Double(me.quota) ?? 0
        let used = Double(me.used) ?? 0
        guard total > 0 else { return 0 }
        return min(max(used / total, 0), 1)
    }

    private func trafficRatio(_ me: Payload.Plan) -> Double {
        min(max(me.trafficUsagePercent / 100.0, 0), 1)
    }

    private func trafficColor(_ me: Payload.Plan) -> Color {
        switch me.trafficStatus {
        case "exhausted": return ShellColors.red
        case "warning": return ShellColors.orange
        default: return ShellColors.accent
        }
    }

    private func usageRow(label: String, used: String, total: String, progress: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 13))
                Spacer()
                Text("\(NativeFormatter.bytes(used)) / \(NativeFormatter.bytes(total))")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            ProgressView(value: progress)
                .tint(color)
        }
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
