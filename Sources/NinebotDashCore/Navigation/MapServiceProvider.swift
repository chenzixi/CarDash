// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Selectable map & routing backend. Both providers are queried in GCJ-02 space by callers;
/// each client handles its own datum conversion internally (Baidu uses BD-09 on the wire).
public enum MapServiceProvider: String, CaseIterable, Codable, Sendable, Identifiable {
    case amap = "amap"
    case baidu = "baidu"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .amap: return "高德地图"
        case .baidu: return "百度地图"
        }
    }

    public var shortName: String {
        switch self {
        case .amap: return "高德"
        case .baidu: return "百度"
        }
    }

    public var consoleURL: String {
        switch self {
        case .amap: return "https://console.amap.com/dev/key/app"
        case .baidu: return "https://lbsyun.baidu.com/apiconsole/key"
        }
    }

    public var keyFieldTitle: String {
        switch self {
        case .amap: return "粘贴您的高德地图 Key"
        case .baidu: return "粘贴您的百度地图 AK"
        }
    }

    /// Short, provider-accurate console instructions rendered in the navigation sheet.
    public var keySetupSteps: [String] {
        switch self {
        case .amap:
            return [
                "前往高德开放平台控制台，完成个人实名认证并创建应用；",
                "点击添加 Key，服务平台务必选择「Web服务」；",
                "复制生成的 Key 粘贴到上方保存即可（密钥仅加密保存在本机）。"
            ]
        case .baidu:
            return [
                "前往百度地图开放平台控制台创建应用，应用类型选「服务端」；",
                "为该应用勾选「地点检索」「骑行路线规划」「静态图」三项服务；",
                "复制生成的 AK 粘贴到上方保存即可（AK 仅加密保存在本机）。"
            ]
        }
    }
}

/// Minimal surface the dashboard needs from a map backend: key probe, POI search, cycling route, static tile.
public protocol MapRouteServicing: AnyObject {
    func validateKey(_ rawKey: String) async throws
    func searchInputTips(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?
    ) async throws -> [NavigationPOI]
    func searchPlaceText(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?,
        pageSize: Int
    ) async throws -> [NavigationPOI]
    func planCyclingRoute(
        key rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Bool,
        allowLongDistanceFallback: Bool,
        waypoints: [NavigationWaypoint]
    ) async throws -> NavigationRoute
    func fetchStaticMapPNG(
        key rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int,
        sizePx: Int
    ) async throws -> Data
}

extension AmapWebServiceClient: MapRouteServicing {}

/// Shared datum conversion between GCJ-02 (Amap / China GPS-corrected) and BD-09 (Baidu).
public enum BaiduDatum {
    private static let xPi = Double.pi * 3000.0 / 180.0

    public static func gcj02ToBd09(_ point: NavigationGeoPoint) -> NavigationGeoPoint {
        let x = point.longitude
        let y = point.latitude
        let z = (x * x + y * y).squareRoot() + 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) + 0.000003 * cos(x * xPi)
        return NavigationGeoPoint(
            latitude: z * sin(theta) + 0.006,
            longitude: z * cos(theta) + 0.0065
        )
    }

    public static func bd09ToGcj02(_ point: NavigationGeoPoint) -> NavigationGeoPoint {
        let x = point.longitude - 0.0065
        let y = point.latitude - 0.006
        let z = (x * x + y * y).squareRoot() - 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) - 0.000003 * cos(x * xPi)
        return NavigationGeoPoint(latitude: z * sin(theta), longitude: z * cos(theta))
    }

    /// `lat,lng` (6 dp) as required by Baidu `origin` / `destination` / `location`.
    public static func latLngString(_ point: NavigationGeoPoint) -> String {
        String(format: "%.6f,%.6f", point.latitude, point.longitude)
    }

    /// `lng,lat` (6 dp) as required by Baidu `center` / step `path` decoding.
    public static func lngLatString(_ point: NavigationGeoPoint) -> String {
        String(format: "%.6f,%.6f", point.longitude, point.latitude)
    }
}
