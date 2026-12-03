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

/// 壳层与 CarWithin 之间的唯一通道：只用于「切到别的 Tab 时停掉这边的会话」。
/// 不改变模块内部的任何按钮行为。
enum CarWithinModuleBridge {
    fileprivate static weak var controller: ReceiverViewController?

    static var isLoaded: Bool { controller != nil }

    /// 停止 CarWithin 当前的投屏/连接会话（用于两个模块互斥）。
    static func stop() {
        controller?.stopForModuleSwitch()
    }
}

struct CarWithinModuleView: View {
    var body: some View {
        CarWithinRootRepresentable()
            .background(Color(uiColor: .systemGroupedBackground))
    }
}

private struct CarWithinRootRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        let receiver = ReceiverViewController()
        CarWithinModuleBridge.controller = receiver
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
