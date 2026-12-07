import SwiftUI
import HealthKit
import UIKit

struct DeviceView: View {
    @EnvironmentObject private var store: AppStore
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    // 设备
                    SectionHeader(text: "设备状态")
                    HStack(spacing: 12) {
                        IconBadge(icon: "antenna.radiowaves.left.and.right", color: Theme.blue, size: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Garmin Connect")
                                .font(.system(size: 15, weight: .bold))
                            Text(store.loggedIn ? (store.username ?? "账户已连接") : "连接账号后同步设备和健康数据")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.dim)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        StatusPill(text: store.loggedIn ? "在线" : "离线",
                                   color: store.loggedIn ? Theme.green : Theme.amber)
                    }
                    .padding(14)
                    .liquidSurface(cornerRadius: 21, tint: Theme.blue.opacity(0.08))

                    SectionHeader(text: "已添加的设备")
                    if let d = store.snapshot?.device {
                        HStack(spacing: 13) {
                            IconBadge(icon: "applewatch", color: Theme.accent, size: 48)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(d.name)
                                    .font(.system(size: 17, weight: .bold))
                                Text("固件 \(d.firmware) · \(d.key)")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.dim)
                                StatusPill(text: "已连接", color: Theme.green)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.faint)
                        }
                        .padding(16)
                        .liquidSurface(cornerRadius: 23, tint: Theme.accent.opacity(0.11))
                    }

                    // 同步
                    SectionHeader(text: "健康同步")
                    Panel {
                        ListRow(label: "连接状态", value: store.loggedIn ? "已连接" : "未登录", valueColor: store.loggedIn ? Theme.green : Theme.accent)
                        ListRow(label: "上次同步", value: store.snapshot.map { Self.df.string(from: $0.pulledAt) } ?? "从未")
                        ListRow(label: "数据范围", value: "\(store.snapshot?.days.count ?? 0) 天 · \(store.snapshot?.activities.count ?? 0) 条活动")
                        if let r = store.lastReport {
                            ListRow(label: "上次写入", value: summary(r))
                        }
                        Button {
                            Task { await store.probeHealth() }
                        } label: {
                            ListRow(label: "健康权限", value: store.lastProbe ?? "未检测，点此检测",
                                    valueColor: (store.healthDiagnostic?.level == .good) ? Theme.green : Theme.amber)
                        }
                        .buttonStyle(.plain)

                        if let d = store.healthDiagnostic {
                            HealthDiagnosticPanel(diagnostic: d)
                        } else if let sig = store.signatureCheck {
                            ListRow(label: "运行身份", value: sig,
                                    valueColor: Theme.amber)
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await store.requestHealthAuthorization() }
                            } label: {
                                Label("请求健康授权", systemImage: "heart.text.square")
                                    .frame(maxWidth: .infinity)
                            }
                            .liquidProminentButton()
                            .tint(Theme.accent)
                            .disabled(store.healthDiagnostic?.canRequestAuthorization == false)

                            Button {
                                if let text = store.healthDiagnostic?.copyText ?? store.signatureCheck {
                                    UIPasteboard.general.string = text
                                    store.flash("诊断信息已复制")
                                }
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .frame(width: 42, height: 34)
                            }
                            .liquidButton()
                            .tint(Theme.dim)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 12)
                    }

                    // 同步范围：直接在这里选，不用跳设置页
                    SectionHeader(text: "同步范围")
                    Panel {
                        ForEach(AppStore.SyncRange.allCases) { r in
                            Button {
                                store.syncRange = r
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: store.syncRange == r ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(store.syncRange == r ? Theme.accent : Theme.dim)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.label).font(.system(size: 14.5))
                                            .foregroundStyle(Theme.txt)
                                        Text(r.subtitle).font(.system(size: 11))
                                            .foregroundStyle(Theme.dim)
                                    }
                                    Spacer()
                                    if r == .all {
                                        Text("慢").font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(Theme.amber.opacity(0.15), in: Capsule())
                                            .foregroundStyle(Theme.amber)
                                    }
                                }
                                .padding(.horizontal, 15).padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Theme.line).frame(height: 0.6).padding(.leading, 15)
                            }
                        }
                    }

                    Button {
                        Task { await store.sync() }
                    } label: {
                        HStack {
                            if store.isSyncing { ProgressView().tint(.white) }
                            Text(store.isSyncing
                                 ? "同步中 \(store.syncProgress ?? "")"
                                 : "同步健康数据")
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .liquidProminentButton()
                    .tint(Theme.accent)
                    .disabled(store.isSyncing)
                    .padding(.top, 11)

                    // 写入开关
                    SectionHeader(text: "写入 Apple 健康")
                    Text("Garmin Connect 不写的指标默认开启；它已经写入的默认关闭，避免重复。")
                        .font(.system(size: 12)).foregroundStyle(Theme.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.bottom, 6)

                    Panel {
                        ForEach(HealthMetric.allCases) { m in
                            MetricRow(metric: m)
                        }
                    }

                    // 数据管理
                    SectionHeader(text: "数据管理")
                    Panel {
                        Toggle(isOn: $store.clearBeforeSync) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("同步前清除旧数据").font(.system(size: 14.5))
                                Text("每次同步先删掉本 App 写入的记录，避免重复累加")
                                    .font(.system(size: 11)).foregroundStyle(Theme.dim)
                            }
                        }
                        .tint(Theme.green)
                        .padding(.horizontal, 15).padding(.vertical, 11)

                        Button {
                            confirmClear = true
                        } label: {
                            HStack {
                                if store.isClearing {
                                    ProgressView().scaleEffect(0.8)
                                    Text("清除中…")
                                } else {
                                    Text("清除本 App 写入的健康数据")
                                }
                                Spacer()
                                if !store.isClearing {
                                    Image(systemName: "trash").font(.system(size: 13))
                                }
                            }
                            .font(.system(size: 14.5))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 15).padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isClearing || store.isSyncing)
                    }

                    // 诊断日志
                    SectionHeader(text: "诊断")
                    NavigationLink {
                        LogView()
                    } label: {
                        HStack {
                            Text("查看运行日志").font(.system(size: 14.5))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color(hex: 0x4A4F5F))
                        }
                        .padding(15)
                        .liquidSurface(cornerRadius: 18, tint: Theme.blue.opacity(0.06), interactive: true)
                    }

                    if let err = store.lastError {
                        Text(err).font(.footnote).foregroundStyle(Theme.accent)
                            .padding(.top, 10)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("设备")
            .toolbarBackground(.hidden, for: .navigationBar)
            .confirmationDialog(
                "只删除 HealthBridge 写入的数据，其他 App 和 Apple Watch 的记录不受影响。",
                isPresented: $confirmClear,
                titleVisibility: .visible
            ) {
                Button("清除", role: .destructive) {
                    Task { await store.clearAllWritten() }
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func summary(_ r: WriteReport) -> String {
        let saved = r.saved.values.reduce(0, +)
        let skipped = r.skipped.values.reduce(0, +)
        return "写入 \(saved) · 跳过 \(skipped)" + (r.denied.isEmpty ? "" : " · \(r.denied.count) 项未授权")
    }

    static let df: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"; return f
    }()
}

struct MetricRow: View {
    @EnvironmentObject private var store: AppStore
    let metric: HealthMetric

    var body: some View {
        HStack(spacing: 11) {
            IconBadge(icon: metric.symbol, color: Color(hex: metric.tintHex), size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(metric.title).font(.system(size: 14.5, weight: .semibold))
                    if metric.upstreamAlreadyWrites {
                        Text("已有").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Theme.amber.opacity(0.15), in: Capsule())
                            .foregroundStyle(Theme.amber)
                    }
                }
                if !metric.detail.isEmpty {
                    Text(metric.detail).font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { store.enabledMetrics.contains(metric) },
                set: { on in
                    if on { store.enabledMetrics.insert(metric) }
                    else { store.enabledMetrics.remove(metric) }
                }
            ))
            .labelsHidden()
            .tint(Theme.green)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.line).frame(height: 0.6).padding(.leading, 15)
        }
    }
}

/// 运行日志查看页：崩溃前的最后一条就是线索
struct LogView: View {
    @State private var text: String = CrashLogger.readAll()
    @State private var tick = 0

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 10.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .screenBackground()
        .navigationTitle("运行日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIPasteboard.general.string = text
                } label: { Image(systemName: "doc.on.doc") }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button("刷新") { text = CrashLogger.readAll() }
            }
        }
    }
}
