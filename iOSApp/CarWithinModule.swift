// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
//
// CarWithin 模块的宿主外壳。
// CarWithin 是一个独立的 UIKit App（xmz28/CarWithin，AGPL-3.0-only），
// 这里只负责：把它原来的根界面（UINavigationController(ReceiverViewController)）
// 原样塞进 CarDash 的 SwiftUI 视图树，并在最上面加一条属于 CarDash 壳层的返回条。
// 模块内部的任何投屏/连接按钮与流程都保持原样，不做改动。

#if os(iOS)
import SwiftUI
import UIKit

// MARK: - 壳层入口

struct CarWithinModuleView: View {
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                CarWithinRootRepresentable()
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .background(DS.bg.ignoresSafeArea())
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: onClose) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text("CarDash")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(DS.accentText)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(DS.surfaceHigh)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(DS.border, lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回 CarDash 仪表")

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Image(systemName: "airplayvideo")
                    .font(.system(size: 13, weight: .semibold))
                Text("CarWithin 投屏模块")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(DS.textSecondary)

            Spacer(minLength: 0)

            // 与左侧按钮等宽，保证标题视觉居中
            Color.clear.frame(width: 78, height: 34)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DS.bg)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DS.separator)
                .frame(height: 0.5)
        }
    }
}

// MARK: - UIKit 桥

private struct CarWithinRootRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: ReceiverViewController())
        navigation.navigationBar.prefersLargeTitles = false
        return navigation
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}

#endif
