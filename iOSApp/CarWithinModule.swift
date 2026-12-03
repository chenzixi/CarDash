// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
//
// CarWithin 模块的宿主外壳。
// CarWithin 是一个独立的 UIKit App（xmz28/CarWithin，AGPL-3.0-only），
// 这里只负责：把它原来的根界面（UINavigationController(ReceiverViewController)）
// 原样塞进 CarDash 的 SwiftUI 视图树，作为底部「投屏」Tab 的一页。
// 模块内部的任何投屏/连接按钮与流程都保持原样，不做改动。

#if os(iOS)
import SwiftUI
import UIKit

/// 壳层与 CarWithin 之间的唯一通道：用于「一边手动开始投屏时，另一边自动停下」。
/// 只在另一模块真正启动时触发，不改变模块内部任何按钮的行为。
enum CarWithinModuleBridge {
    fileprivate static weak var controller: ReceiverViewController?

    /// CarWithin 开始投屏时，外壳接住这个回调去停掉 CarDash 那边的推流。
    static var onModuleStarted: (() -> Void)?

    static var isRunning: Bool { controller?.isModuleRunning ?? false }

    /// 停止 CarWithin 当前的投屏/连接会话（仅在它确实在跑时调用，避免无谓地重置界面状态）。
    static func stopIfRunning() {
        guard isRunning else { return }
        controller?.stopForModuleSwitch()
    }
}

struct CarWithinModuleView: View {
    /// CarWithin 开始投屏时回调（外层用它停掉 CarDash 的推流）。
    var onStarted: () -> Void = {}

    var body: some View {
        CarWithinRootRepresentable()
            .background(Color(uiColor: .systemGroupedBackground))
            .onAppear { CarWithinModuleBridge.onModuleStarted = onStarted }
    }
}

private struct CarWithinRootRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        let receiver = ReceiverViewController()
        CarWithinModuleBridge.controller = receiver
        receiver.onModuleStarted = { CarWithinModuleBridge.onModuleStarted?() }
        let navigation = UINavigationController(rootViewController: receiver)
        navigation.navigationBar.prefersLargeTitles = false
        return navigation
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: UINavigationController, coordinator: ()) {
        CarWithinModuleBridge.controller = nil
    }
}

#endif
