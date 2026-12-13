import SwiftUI
import ComposeApp

/// 计费相关的三个次级页：套餐 / 钱包 / 订单。
///
/// 三页共用一个视图，用 [Mode] 区分，避免三份几乎一样的骨架。
/// 购买走系统 `confirmationDialog`（挂在 `AppShell.page(for:)` 上），
/// 这里只负责把选中的套餐告诉 Kotlin。
struct BillingView: View {
    enum Mode {
        case plans
        case wallet
        case orders
    }

    @ObservedObject var shell: ShellModel
    let mode: Mode

    @State private var planPayload: PlanPayload?
    @State private var orderPayload: OrdersPayload?

    struct PlanPayload: Decodable {
        let me: Me?
        let plans: [PlanItem]
        let loading: Bool
        let error: String?

        struct Me: Decodable {
            let plan: PlanItem?
            let quota: String
            let used: String
            let trafficQuota: String
            let trafficUsed: String
            let expireTime: String?
        }
    }

    struct PlanItem: Decodable, Identifiable {
        let id: Int64
        let name: String
        let quota: String
        let trafficQuota: String
        let price: String
        let duration: Int64
        let contactOnly: Bool
        let contactEmail: String?
    }

    struct OrdersPayload: Decodable {
        let items: [OrderItem]
        let loading: Bool
        let error: String?

        struct OrderItem: Decodable, Identifiable {
            let id: Int64
            let tradeNo: String
            let amount: String
            let status: String
            let payTime: String?
            let expireAt: String?
            let Plan: PlanItem?
        }
    }

    var body: some View {
        Group {
            switch mode {
            case .plans:
                plansList
            case .wallet:
                walletList
            case .orders:
                ordersList
            }
        }
        .onAppear {
            pull()
            refresh()
        }
        .onChange(of: shell.dataRevision) { _ in pull() }
    }

    // MARK: - 套餐

    private var plansList: some View {
        List {
            Section("当前套餐") {
                if let me = planPayload?.me {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(me.plan?.name ?? "未订阅")
                                .font(.system(size: 17, weight: .semibold))
                            Spacer()
                            if let expire = me.expireTime, !expire.isEmpty {
                                Text("到期 \(NativeFormatter.time(expire))")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                            }
                        }
                        ProgressView(value: ratio(used: me.used, total: me.quota))
                        HStack {
                            Text("已用 \(NativeFormatter.bytes(me.used))")
                            Spacer()
                            Text("共 \(NativeFormatter.bytes(me.quota))")
                        }
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        HStack {
                            Text("流量 \(NativeFormatter.bytes(me.trafficUsed)) / \(NativeFormatter.bytes(me.trafficQuota))")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                } else if planPayload?.loading == true {
                    ProgressView()
                } else {
                    Text("暂无套餐").foregroundColor(.secondary)
                }
            }

            Section("可选套餐") {
                if (planPayload?.plans ?? []).isEmpty {
                    if planPayload?.loading == true {
                        ProgressView()
                    } else {
                        Text("暂无可购买套餐").foregroundColor(.secondary)
                    }
                } else {
                    ForEach(planPayload?.plans ?? []) { plan in
                        Button {
                            if plan.contactOnly {
                                ShellBridge.shared.message(text: "该套餐需联系客服购买")
                            } else {
                                ShellBridge.shared.choosePlan(id: plan.id)
                            }
                        } label: {
                            planRow(plan)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            errorSection(planPayload?.error)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshPlans() }
    }

    private func planRow(_ plan: PlanItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.name).font(.system(size: 16, weight: .medium))
                Text("存储 \(NativeFormatter.bytes(plan.quota)) · 流量 \(NativeFormatter.bytes(plan.trafficQuota)) · \(NativeFormatter.duration(plan.duration))")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 8)
            Text("¥\(plan.price)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(ShellColors.accent)
        }
        .padding(.vertical, 2)
    }

    // MARK: - 钱包

    private var walletList: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("钱包余额").font(.system(size: 14)).foregroundColor(.secondary)
                    Text("¥ 0.00")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(ShellColors.accent)
                }
                .padding(.vertical, 6)
            }

            Section {
                HStack(spacing: 12) {
                    Button("充值") { ShellBridge.shared.message(text: "钱包充值请在网页端完成") }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    Button("提现") { ShellBridge.shared.message(text: "钱包提现在网页端完成") }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                }
            }

            Section("交易记录") {
                Text("暂无交易记录").foregroundColor(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshOrders() }
    }

    // MARK: - 订单

    @State private var filter: Int = 0

    private var ordersList: some View {
        VStack(spacing: 0) {
            // 订单筛选：与设置页同款分段胶囊，浮在页面上，不套白色行底。
            NativeSegmentedPill(
                options: ["全部", "待支付", "已支付", "已取消"],
                selectedIndex: filter,
                isDark: shell.isDark,
                onSelect: { filter = $0 }
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ordersRows
        }
    }

    private var ordersRows: some View {
        List {
            if let payload = orderPayload, payload.loading, payload.items.isEmpty {
                Section { ProgressView() }
            } else if filtered.isEmpty {
                Section {
                    Text(emptyOrderText).foregroundColor(.secondary)
                }
            } else {
                Section {
                    ForEach(filtered) { order in
                        orderRow(order)
                    }
                }
            }

            errorSection(orderPayload?.error)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { ShellBridge.shared.refreshOrders() }
    }

    private var filtered: [OrdersPayload.OrderItem] {
        let all = orderPayload?.items ?? []
        switch filter {
        case 1: return all.filter { $0.status == "pending" }
        case 2: return all.filter { $0.status == "paid" }
        case 3: return all.filter { $0.status == "cancelled" }
        default: return all
        }
    }

    private var emptyOrderText: String {
        (orderPayload?.items ?? []).isEmpty ? "暂无订单" : "该状态下暂无订单"
    }

    private func orderRow(_ order: OrdersPayload.OrderItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(order.Plan?.name ?? "订单")
                    .font(.system(size: 15, weight: .medium))
                Spacer()
                Text(statusText(order.status))
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(statusColor(order.status).opacity(0.14)))
                    .foregroundColor(statusColor(order.status))
            }
            HStack {
                Text("¥\(order.amount)").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(NativeFormatter.time(order.payTime ?? order.expireAt ?? ""))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            Text(order.tradeNo)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(1)
            if order.status == "pending" {
                Button("取消订单", role: .destructive) {
                    ShellBridge.shared.cancelOrderOn(tradeNo: order.tradeNo)
                }
                .font(.system(size: 13))
            }
        }
        .padding(.vertical, 4)
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "paid": return "已支付"
        case "pending": return "待支付"
        case "cancelled": return "已取消"
        case "expired": return "已过期"
        default: return status
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "paid": return .green
        case "pending": return .orange
        case "cancelled": return .secondary
        case "expired": return .red
        default: return .secondary
        }
    }

    // MARK: - 公共

    private func refresh() {
        switch mode {
        case .plans:
            ShellBridge.shared.refreshPlans()
        case .wallet:
            ShellBridge.shared.refreshOrders()
        case .orders:
            ShellBridge.shared.refreshOrders()
        }
    }

    private func pull() {
        switch mode {
        case .plans:
            planPayload = bridgeDecode(PlanPayload.self, from: ShellBridge.shared.planJson(), label: "plan")
        case .wallet, .orders:
            orderPayload = bridgeDecode(OrdersPayload.self, from: ShellBridge.shared.ordersJson(), label: "orders")
        }
    }

    private func ratio(used: String, total: String) -> Double {
        let t = Double(total) ?? 0
        let u = Double(used) ?? 0
        guard t > 0 else { return 0 }
        return min(max(u / t, 0), 1)
    }

    @ViewBuilder
    private func errorSection(_ message: String?) -> some View {
        if let message, !message.isEmpty {
            Section {
                Text(message).font(.system(size: 13)).foregroundColor(.red)
            }
        }
    }
}