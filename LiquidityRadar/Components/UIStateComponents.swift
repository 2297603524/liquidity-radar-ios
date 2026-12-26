import SwiftUI
import UIKit

// MARK: - 通用空状态 / 骨架加载 / 异常重试 / 筛选面板标签系统（v10.0 TITAN）

/// 顶级金融 App 质感空状态视图（含图标光环 + 明确原因 + 可执行主/次操作按钮，绝无死路）
struct RadarEmptyStateView: View {
    @Environment(\.radarTheme) private var theme

    let icon: String
    let title: String
    let message: String
    var primaryTitle: String? = nil
    var primaryAction: (() -> Void)? = nil
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

    init(
        icon: String,
        title: String,
        message: String,
        primaryTitle: String? = nil,
        primaryAction: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.message = message
        self.primaryTitle = primaryTitle
        self.primaryAction = primaryAction
        self.secondaryTitle = nil
        self.secondaryAction = nil
    }

    init(
        icon: String,
        title: String,
        message: String,
        primaryTitle: String? = nil,
        primaryAction: (() -> Void)? = nil,
        secondaryTitle: String?,
        secondaryAction: (() -> Void)? = nil
    ) {
        self.icon = icon
        self.title = title
        self.message = message
        self.primaryTitle = primaryTitle
        self.primaryAction = primaryAction
        self.secondaryTitle = secondaryTitle
        self.secondaryAction = secondaryAction
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.14))
                    .frame(width: 68, height: 68)
                Circle()
                    .strokeBorder(theme.accent.opacity(0.32), lineWidth: 1)
                    .frame(width: 68, height: 68)
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Text(message)
                    .font(.system(size: 13))
                    .lineSpacing(3.5)
                    .foregroundStyle(theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            HStack(spacing: 10) {
                if let pTitle = primaryTitle, let pAct = primaryAction {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        pAct()
                    } label: {
                        Text(pTitle)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(ScalePressStyle())
                }

                if let sTitle = secondaryTitle, let sAct = secondaryAction {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        sAct()
                    } label: {
                        Text(sTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(
                                Capsule()
                                    .fill(theme.cardSecondary)
                                    .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 0.9))
                            )
                    }
                    .buttonStyle(ScalePressStyle())
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 18)
        .radarCard()
    }
}

/// 120Hz 金融终端流光扫描骨架加载态
struct RadarLoadingSkeletonView: View {
    @Environment(\.radarTheme) private var theme
    var rows: Int = 4
    var message: String = "正在直连实时金融通道…"
    @State private var phase: CGFloat = -1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                LivePulseDot(color: theme.accent, size: 6.5)
                Text(message)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
                Spacer()
            }
            ForEach(0..<rows, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(theme.cardSecondary.opacity(0.85))
                    .frame(height: idx == 0 ? 74 : 52)
                    .overlay(
                        GeometryReader { geo in
                            LinearGradient(
                                colors: [.clear, theme.accent.opacity(theme.isDark ? 0.14 : 0.20), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: geo.size.width * 0.65)
                            .offset(x: geo.size.width * phase)
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
        .radarCard()
        .onAppear {
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                phase = 1.6
            }
        }
    }
}

/// 网络/通道异常内联提示条（带即时重试按钮）
struct RadarErrorBanner: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let message: String
    var retryTitle: String = "立即重试"
    let retryAction: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(theme.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                Text(message).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(2)
            }
            Spacer(minLength: 4)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                retryAction()
            } label: {
                Text(retryTitle)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(theme.accent))
            }
            .buttonStyle(ScalePressStyle())
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.orange.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.orange.opacity(0.35), lineWidth: 1))
        )
    }
}

/// 高级筛选面板触发按钮（带已生效筛选条件角标）
struct FilterTriggerButton: View {
    @Environment(\.radarTheme) private var theme
    var title: String = "高级筛选"
    let activeCount: Int
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease.circle\(activeCount > 0 ? ".fill" : "")")
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .contentTransition(.numericText())
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(theme.accent))
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .foregroundStyle(activeCount > 0 ? theme.accent : theme.inkSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .liquidGlassBubble(highlighted: activeCount > 0)
            .animation(RadarMotion.snappy, value: activeCount)
        }
        .buttonStyle(ScalePressStyle())
    }
}

/// 当前已激活筛选条件横条（支持逐个点击 × 移除或一键清空）
struct ActiveFilterChip: Identifiable {
    let id: String
    let label: String
    let onRemove: () -> Void
}

struct ActiveFilterChipsBar: View {
    @Environment(\.radarTheme) private var theme
    let chips: [ActiveFilterChip]
    let onResetAll: () -> Void

    var body: some View {
        if !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(chips) { ch in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(RadarMotion.snappy) { ch.onRemove() }
                        } label: {
                            HStack(spacing: 4) {
                                Text(ch.label).font(.system(size: 11, weight: .semibold))
                                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                            }
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(theme.accent.opacity(0.14)))
                        }
                        .buttonStyle(ScalePressStyle())
                        .transition(.scale(scale: 0.82).combined(with: .opacity))
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(RadarMotion.snappy) { onResetAll() }
                    } label: {
                        Text("重置全部")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(theme.cardSecondary))
                    }
                    .buttonStyle(ScalePressStyle())
                }
                .animation(RadarMotion.snappy, value: chips.map(\.id))
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

/// 统一数据实时鲜度徽章（LIVE 声呐脉冲 / 最新日期）
struct FreshnessPill: View {
    @Environment(\.radarTheme) private var theme
    let text: String
    var isLive: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            if isLive {
                LivePulseDot(color: theme.rawGreen, size: 5.5)
            } else {
                Circle().fill(theme.accent).frame(width: 6, height: 6)
            }
            Text(text)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.inkSecondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .liquidGlassBubble()
    }
}
