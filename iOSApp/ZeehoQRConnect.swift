#if os(iOS)
import SwiftUI
import UIKit
import AVFoundation
import VisionKit
import NetworkExtension

/// 极核扫码连接过程中的提示信息（SwiftUI alert 用）。
struct ZeehoQRNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let offersWIFISettings: Bool
}

/// 极核仪表二维码扫码连接：解析二维码 → 尝试自动加入仪表 Wi-Fi → 启动极核投屏。
@MainActor
enum ZeehoQRConnectFlow {
    static func handleScannedText(
        _ text: String,
        controller: DashboardController,
        onNotice: @escaping (ZeehoQRNotice) -> Void
    ) {
        guard let qr = EasyConnInstrumentQR(text: text) else {
            controller.appendLog("极核扫码：无法识别二维码内容（\(text.count) 字符）", category: "NINEBOT")
            onNotice(ZeehoQRNotice(
                title: "无法识别二维码",
                message: "请扫描极核仪表投屏/互联页面上显示的二维码。",
                offersWIFISettings: false
            ))
            return
        }
        let passwordDescription: String
        if let password = qr.password {
            passwordDescription = password.isEmpty ? "开放网络" : "已读取(\(password.count)位)"
        } else {
            passwordDescription = "未提供"
        }
        controller.appendLog(
            "极核扫码：SSID=\(qr.ssid)，密码=\(passwordDescription)，仪表IP=\(qr.address ?? "自动查找")",
            category: "NINEBOT"
        )
        if controller.isStreamingToNinebot {
            controller.stopNinebotStreaming()
        }
        if let address = qr.address {
            controller.targetIP = address
        } else {
            // 二维码没带仪表 IP 时清空历史地址，交给投屏器按当前 Wi-Fi 子网自动查找。
            controller.targetIP = ""
        }
        UserDefaults.standard.removeObject(forKey: ZeehoPXCDiscovery.savedAddressKey)

        ZeehoQRWiFi.join(ssid: qr.ssid, password: qr.password) { result in
            Task { @MainActor in
                switch result {
                case .joined:
                    controller.appendLog("极核扫码：已加入 Wi-Fi「\(qr.ssid)」，开始极核仪表投屏", category: "NINEBOT")
                    controller.startNinebotStreaming()
                case .failed(let reason):
                    controller.appendLog("极核扫码：自动加入 Wi-Fi「\(qr.ssid)」失败：\(reason)", category: "NINEBOT")
                    if let password = qr.password, !password.isEmpty {
                        UIPasteboard.general.string = password
                    }
                    let passwordLine: String
                    if let password = qr.password {
                        passwordLine = password.isEmpty ? "该热点为开放网络，无需密码。" : "Wi-Fi 密码已复制到剪贴板。"
                    } else {
                        passwordLine = "二维码未包含密码，请查看仪表屏幕上的热点密码。"
                    }
                    onNotice(ZeehoQRNotice(
                        title: "需要手动加入仪表 Wi-Fi",
                        message: "无法自动加入「\(qr.ssid)」：\(reason)\n\(passwordLine)\n请在系统「设置 → WLAN」中加入「\(qr.ssid)」，连好后回到 CarDash 点「开始投屏」，或重新点「扫码连接极核仪表」。",
                        offersWIFISettings: true
                    ))
                }
            }
        }
    }
}

/// 使用系统 NEHotspotConfiguration 尝试自动加入仪表热点。
enum ZeehoQRWiFi {
    enum JoinResult {
        case joined
        case failed(String)
    }

    static func join(ssid: String, password: String?, completion: @escaping (JoinResult) -> Void) {
        let cleanedSSID = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedSSID.isEmpty, cleanedSSID.utf8.count <= 32 else {
            completion(.failed("二维码中的 Wi-Fi 名称无效"))
            return
        }
        #if targetEnvironment(simulator)
        completion(.failed("模拟器不支持加入 Wi-Fi"))
        #else
        let configuration: NEHotspotConfiguration
        if let password, !password.isEmpty {
            configuration = NEHotspotConfiguration(ssid: cleanedSSID, passphrase: password, isWEP: false)
        } else {
            configuration = NEHotspotConfiguration(ssid: cleanedSSID)
        }
        // 不设 joinOnce：加入过一次后，后续上车/重连可由系统自动回到该热点。
        configuration.joinOnce = false
        NEHotspotConfigurationManager.shared.apply(configuration) { error in
            DispatchQueue.main.async {
                if let error {
                    let nsError = error as NSError
                    if nsError.domain == NEHotspotConfigurationErrorDomain,
                       nsError.code == NEHotspotConfigurationError.alreadyAssociated.rawValue {
                        completion(.joined)
                    } else {
                        completion(.failed(nsError.localizedDescription))
                    }
                } else {
                    completion(.joined)
                }
            }
        }
        #endif
    }
}

/// SwiftUI 包装：全屏扫码页面。
struct ZeehoQRScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onCancel: () -> Void
    let onUnavailable: (String) -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let host = ZeehoQRScannerHostController(onScan: onScan, onCancel: onCancel, onUnavailable: onUnavailable)
        let navigation = UINavigationController(rootViewController: host)
        navigation.modalPresentationStyle = .fullScreen
        return navigation
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}

final class ZeehoQRScannerHostController: UIViewController, DataScannerViewControllerDelegate {
    private let onScan: (String) -> Void
    private let onCancel: () -> Void
    private let onUnavailable: (String) -> Void
    private var scanner: DataScannerViewController?
    private let hintLabel = UILabel()
    private var startedCamera = false
    private var finished = false

    init(onScan: @escaping (String) -> Void, onCancel: @escaping () -> Void, onUnavailable: @escaping (String) -> Void) {
        self.onScan = onScan
        self.onCancel = onCancel
        self.onUnavailable = onUnavailable
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        title = "扫描极核仪表二维码"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "取消", style: .plain, target: self, action: #selector(cancelTapped))
        hintLabel.text = "对准极核仪表屏幕上的投屏/互联二维码"
        hintLabel.textColor = .white
        hintLabel.font = .preferredFont(forTextStyle: .subheadline)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        hintLabel.layer.cornerRadius = 10
        hintLabel.clipsToBounds = true
        view.addSubview(hintLabel)
        NSLayoutConstraint.activate([
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            hintLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            hintLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 40)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !startedCamera else { return }
        startedCamera = true
        requestCameraAndStart()
    }

    override func viewWillDisappear(_ animated: Bool) {
        scanner?.stopScanning()
        super.viewWillDisappear(animated)
    }

    private func requestCameraAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startScanner()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.startScanner()
                    } else {
                        self.finish(unavailable: "未授予相机权限，请在系统设置中允许 CarDash 使用相机。")
                    }
                }
            }
        default:
            finish(unavailable: "相机权限被拒绝，请在系统设置中允许 CarDash 访问相机。")
        }
    }

    private func startScanner() {
        guard !finished else { return }
        guard DataScannerViewController.isSupported else {
            finish(unavailable: "此设备不支持实时扫码。")
            return
        }
        guard DataScannerViewController.isAvailable else {
            finish(unavailable: "实时扫码当前不可用，请确认相机未被其他应用占用。")
            return
        }
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isGuidanceEnabled: true
        )
        controller.delegate = self
        addChild(controller)
        view.insertSubview(controller.view, belowSubview: hintLabel)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        controller.didMove(toParent: self)
        scanner = controller
        DispatchQueue.main.async { [weak self, weak controller] in
            guard let self, let controller, !self.finished else { return }
            do {
                try controller.startScanning()
            } catch {
                self.finish(unavailable: "无法启动相机扫码：\(error.localizedDescription)")
            }
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        guard !finished else { return }
        for item in addedItems {
            guard case .barcode(let barcode) = item,
                  let text = barcode.payloadStringValue,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            finish(scanned: text)
            return
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didTapOn item: RecognizedItem) {
        guard !finished else { return }
        if case .barcode(let barcode) = item, let text = barcode.payloadStringValue, !text.isEmpty {
            finish(scanned: text)
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        finish(unavailable: "相机扫码当前不可用，请稍后重试。")
    }

    @objc private func cancelTapped() {
        finish()
    }

    private func finish(scanned: String? = nil, unavailable: String? = nil) {
        guard !finished else { return }
        finished = true
        scanner?.stopScanning()
        let onScan = self.onScan
        let onCancel = self.onCancel
        let onUnavailable = self.onUnavailable
        let dismisser = navigationController ?? presentingViewController
        dismisser?.dismiss(animated: true) {
            if let scanned {
                onScan(scanned)
            } else if let unavailable {
                onUnavailable(unavailable)
            } else {
                onCancel()
            }
        }
    }
}
#endif
