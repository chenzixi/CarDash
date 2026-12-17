// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public enum BaiduNavigationError: LocalizedError, Equatable, Sendable {
    case missingKey
    case invalidKeyFormat
    case networkUnavailable(diagnosticCode: String)
    case networkTimeout(diagnosticCode: String)
    case serviceUnavailable(diagnosticCode: String)
    case serviceError(status: String, message: String)
    case emptyRoute
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingKey:
            return "请先配置您自己的百度地图 AK"
        case .invalidKeyFormat:
            return "百度地图 AK 格式无效，请检查是否完整复制"
        case .networkUnavailable:
            return "网络连接失败，请检查手机网络后重试"
        case .networkTimeout:
            return "网络连接超时，请稍后重试"
        case .serviceUnavailable:
            return "地图服务暂时无响应，请稍后重试"
        case .serviceError(_, let message):
            return message
        case .emptyRoute:
            return "未找到可用骑行路线，请换个目的地重试"
        case .invalidResponse:
            return "地图服务返回格式异常，请稍后重试"
        }
    }

    public var diagnosticCategory: String {
        switch self {
        case .missingKey: return "missing_baidu_ak"
        case .invalidKeyFormat: return "invalid_baidu_ak_format"
        case .networkUnavailable(let code): return code
        case .networkTimeout(let code): return code
        case .serviceUnavailable(let code): return code
        case .serviceError(let status, _):
            let clean = status.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
            return clean.isEmpty ? "baidu_service_error" : "baidu_status_\(clean)"
        case .emptyRoute: return "empty_route"
        case .invalidResponse: return "invalid_response"
        }
    }
}

/// Pure Foundation (`URLSession`) client for Baidu Map Web Service cycling navigation.
/// Callers always pass GCJ-02 coordinates; BD-09 conversion happens inside this client.
public final class BaiduWebServiceClient: MapRouteServicing {
    public static let baseURL = "https://api.map.baidu.com"
    private let session: URLSession

    private static let queryValueAllowed: CharacterSet = {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "+&=/?#")
        return cs
    }()

    public init(timeoutSeconds: TimeInterval = 10.0) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeoutSeconds
        cfg.timeoutIntervalForResource = timeoutSeconds + 4.0
        cfg.waitsForConnectivity = false
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        self.session = URLSession(configuration: cfg)
    }

    public static func normalizedKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Baidu AKs are 24–48 chars of alphanumerics (uppercase heavy); keep the check permissive but strict on charset.
    public static func isPlausibleKey(_ raw: String) -> Bool {
        let k = normalizedKey(raw)
        guard k.count >= 16, k.count <= 64 else { return false }
        return k.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    /// Maps Baidu `status` codes into fixed plain Chinese (never forwards raw provider `message`).
    public static func friendlyErrorMessage(status: String) -> String {
        switch status {
        case "2":
            return "百度地图请求参数异常，请重试"
        case "3", "202":
            return "百度地图 AK 权限校验失败，请检查控制台服务勾选"
        case "4", "203", "302":
            return "百度地图 AK 今日配额已用完，请明日再试"
        case "5":
            return "百度地图 AK 无效或不存在，请核对后重新保存"
        case "101":
            return "百度地图 AK 未开通该服务，请在控制台勾选对应服务"
        case "200":
            return "百度地图应用不存在，请检查 AK 所属应用"
        case "201":
            return "百度地图账号已被禁用，无法使用该服务"
        case "240":
            return "百度地图 AK 的应用服务被禁用，请在控制台勾选「地点检索 / 骑行路线规划 / 静态图」并确认 AK 类型为「服务端」"
        case "401":
            return "百度地图并发超过配额限制，请稍后再试"
        default:
            return "百度地图服务暂不可用，请稍后重试"
        }
    }

    // MARK: - Live Async Requests

    public func validateKey(_ rawKey: String) async throws {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw BaiduNavigationError.missingKey }
        guard Self.isPlausibleKey(key) else { throw BaiduNavigationError.invalidKeyFormat }
        _ = try await searchPlaceText(key: key, keywords: "天安门", nearGcj02: nil, pageSize: 5)
        let probeOrigin = NavigationGeoPoint(latitude: 39.9977, longitude: 116.4806)
        let probeDest = NavigationGeoPoint(latitude: 39.9997, longitude: 116.4806)
        _ = try await planCyclingRoute(
            key: key,
            originGcj02: probeOrigin,
            destinationGcj02: probeDest,
            destinationName: "验证路线",
            mode: .electrobike,
            avoidHighwayForMotorcycle: true,
            allowLongDistanceFallback: true
        )
    }

    public func searchInputTips(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?
    ) async throws -> [NavigationPOI] {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw BaiduNavigationError.missingKey }
        let q = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }

        var params: [(String, String)] = [
            ("ak", key),
            ("query", q),
            ("output", "json")
        ]
        if let nearGcj02 {
            let bd = BaiduDatum.gcj02ToBd09(nearGcj02)
            params.append(("location", BaiduDatum.latLngString(bd)))
            params.append(("city_limit", "false"))
        } else {
            params.append(("region", "全国"))
            params.append(("city_limit", "false"))
        }
        let data = try await getData(path: "/place/v2/suggestion", params: params)
        return try Self.parseSuggestionResponse(data, nearGcj02: nearGcj02)
    }

    public func searchPlaceText(
        key rawKey: String,
        keywords: String,
        nearGcj02: NavigationGeoPoint?,
        pageSize: Int = 15
    ) async throws -> [NavigationPOI] {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw BaiduNavigationError.missingKey }
        let q = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let pageSizeValue = "\(max(1, min(20, pageSize)))"

        var params: [(String, String)] = [
            ("ak", key),
            ("query", q),
            ("output", "json"),
            ("scope", "2"),
            ("page_size", pageSizeValue),
            ("page_num", "0")
        ]
        if let nearGcj02 {
            let bd = BaiduDatum.gcj02ToBd09(nearGcj02)
            params.append(("location", BaiduDatum.latLngString(bd)))
            params.append(("radius", "50000"))
        } else {
            params.append(("region", "全国"))
            params.append(("city_limit", "false"))
        }
        let data = try await getData(path: "/place/v2/search", params: params)
        return try Self.parsePlaceSearchResponse(data, nearGcj02: nearGcj02)
    }

    public func planCyclingRoute(
        key rawKey: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode,
        avoidHighwayForMotorcycle: Bool = true,
        allowLongDistanceFallback: Bool = true,
        waypoints: [NavigationWaypoint] = []
    ) async throws -> NavigationRoute {
        let key = Self.normalizedKey(rawKey)
        guard !key.isEmpty else { throw BaiduNavigationError.missingKey }

        // 百度骑行接口不接受途经点参数：多途经点时逐段算路，再复用高德侧的拼接口径合并成一条路线。
        let cleanWaypoints = AmapWebServiceClient.sanitizeWaypoints(
            waypoints,
            originGcj02: originGcj02,
            destinationGcj02: destinationGcj02
        )
        guard !cleanWaypoints.isEmpty else {
            return try await planSingleLegCyclingRoute(
                key: key,
                originGcj02: originGcj02,
                destinationGcj02: destinationGcj02,
                destinationName: destinationName,
                mode: mode
            )
        }

        let chainPoints = [originGcj02] + cleanWaypoints.map(\.coordinate) + [destinationGcj02]
        var legs: [NavigationRoute] = []
        legs.reserveCapacity(chainPoints.count - 1)
        for legIdx in 0..<(chainPoints.count - 1) {
            let legOrigin = chainPoints[legIdx]
            let legDest = chainPoints[legIdx + 1]
            let legName = legIdx < cleanWaypoints.count
                ? cleanWaypoints[legIdx].displayName(index: legIdx)
                : destinationName
            let leg = try await planSingleLegCyclingRoute(
                key: key,
                originGcj02: legOrigin,
                destinationGcj02: legDest,
                destinationName: legName,
                mode: mode
            )
            legs.append(leg)
        }
        guard let stitched = AmapWebServiceClient.stitchLegRoutes(
            legs,
            waypoints: cleanWaypoints,
            mode: mode,
            originGcj02: originGcj02,
            destinationGcj02: destinationGcj02,
            destinationName: destinationName
        ) else {
            throw BaiduNavigationError.emptyRoute
        }
        return stitched
    }

    private func planSingleLegCyclingRoute(
        key: String,
        originGcj02: NavigationGeoPoint,
        destinationGcj02: NavigationGeoPoint,
        destinationName: String,
        mode: NavigationTravelMode
    ) async throws -> NavigationRoute {
        let params: [(String, String)] = [
            ("ak", key),
            ("origin", BaiduDatum.latLngString(BaiduDatum.gcj02ToBd09(originGcj02))),
            ("destination", BaiduDatum.latLngString(BaiduDatum.gcj02ToBd09(destinationGcj02))),
            // 0 = 普通自行车, 1 = 电动车（影响推荐道路与耗时估算）
            ("riding_type", mode == .electrobike ? "1" : "0"),
            ("output", "json")
        ]
        let data = try await getData(path: "/directionlite/v1/riding", params: params)
        return try Self.parseRidingResponse(
            data,
            mode: mode,
            fallbackOrigin: originGcj02,
            fallbackDestination: destinationGcj02,
            destinationName: destinationName
        )
    }

    public static func buildStaticMapURL(
        key rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int = 16,
        sizePx: Int = 512
    ) -> URL? {
        let key = normalizedKey(rawKey)
        guard !key.isEmpty else { return nil }
        let bd = BaiduDatum.gcj02ToBd09(centerGcj02)
        let side = max(64, min(1024, sizePx))
        return buildQueryURL(path: "/staticimage/v2", params: [
            ("ak", key),
            ("center", BaiduDatum.lngLatString(bd)),
            ("width", "\(side)"),
            ("height", "\(side)"),
            ("zoom", "\(max(3, min(19, zoom)))"),
            ("coordtype", "bd09ll"),
            ("scale", "1")
        ])
    }

    public func fetchStaticMapPNG(
        key rawKey: String,
        centerGcj02: NavigationGeoPoint,
        zoom: Int = 16,
        sizePx: Int = 512
    ) async throws -> Data {
        guard let url = Self.buildStaticMapURL(
            key: rawKey,
            centerGcj02: centerGcj02,
            zoom: zoom,
            sizePx: sizePx
        ) else {
            throw BaiduNavigationError.missingKey
        }
        let data = try await fetchDataWithTransientRetry(url: url)
        let isPNG = data.count > 16 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
        let isJPG = data.count > 16 && data[0] == 0xFF && data[1] == 0xD8
        if !isPNG && !isJPG {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let status = Self.stringValue(obj["status"])
                throw BaiduNavigationError.serviceError(
                    status: status,
                    message: Self.friendlyErrorMessage(status: status)
                )
            }
            throw BaiduNavigationError.invalidResponse
        }
        return data
    }

    // MARK: - Pure Offline-Testable Parsers

    public static func parseSuggestionResponse(
        _ data: Data,
        nearGcj02: NavigationGeoPoint? = nil
    ) throws -> [NavigationPOI] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BaiduNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let items = root["result"] as? [[String: Any]] else { return [] }
        var results: [NavigationPOI] = []
        results.reserveCapacity(items.count)
        for (idx, item) in items.enumerated() {
            guard let loc = item["location"] as? [String: Any],
                  let bdPoint = pointFromBaiduLocation(loc) else { continue }
            let gcj = BaiduDatum.bd09ToGcj02(bdPoint)
            let name = stringValue(item["name"])
            guard !name.isEmpty else { continue }
            let rawId = stringValue(item["uid"])
            let id = rawId.isEmpty ? "bdtip_\(idx)_\(BaiduDatum.latLngString(bdPoint))" : "bd_\(rawId)"
            let address = stringValue(item["address"])
            let city = stringValue(item["city"])
            let district = stringValue(item["district"])
            let merged = district.isEmpty ? city : district
            let dist = nearGcj02.map { GeoCoordMath.haversineMeters($0, gcj) }
            results.append(NavigationPOI(
                id: id,
                name: name,
                address: address,
                district: merged,
                coordinate: gcj,
                distanceMeters: dist
            ))
        }
        return results
    }

    public static func parsePlaceSearchResponse(
        _ data: Data,
        nearGcj02: NavigationGeoPoint? = nil
    ) throws -> [NavigationPOI] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BaiduNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let items = root["results"] as? [[String: Any]] else { return [] }
        var results: [NavigationPOI] = []
        results.reserveCapacity(items.count)
        for (idx, item) in items.enumerated() {
            guard let loc = item["location"] as? [String: Any],
                  let bdPoint = pointFromBaiduLocation(loc) else { continue }
            let gcj = BaiduDatum.bd09ToGcj02(bdPoint)
            let name = stringValue(item["name"])
            guard !name.isEmpty else { continue }
            let rawId = stringValue(item["uid"])
            let id = rawId.isEmpty ? "bdpoi_\(idx)_\(BaiduDatum.latLngString(bdPoint))" : "bd_\(rawId)"
            let address = stringValue(item["address"])
            let district = stringValue(item["area"])
            let detail = item["detail_info"] as? [String: Any]
            let providerDistance = finiteNonNegativeDouble(detail?["distance"])
            let dist = providerDistance ?? nearGcj02.map { GeoCoordMath.haversineMeters($0, gcj) }
            results.append(NavigationPOI(
                id: id,
                name: name,
                address: address,
                district: district,
                coordinate: gcj,
                distanceMeters: dist
            ))
        }
        return results
    }

    public static func parseRidingResponse(
        _ data: Data,
        mode: NavigationTravelMode,
        fallbackOrigin: NavigationGeoPoint,
        fallbackDestination: NavigationGeoPoint,
        destinationName: String
    ) throws -> NavigationRoute {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BaiduNavigationError.invalidResponse
        }
        try checkStatus(root)
        guard let result = root["result"] as? [String: Any],
              let routes = result["routes"] as? [[String: Any]],
              let best = routes.first else {
            throw BaiduNavigationError.emptyRoute
        }

        let originBD = (result["origin"] as? [String: Any]).flatMap(pointFromBaiduLocation)
        let destBD = (result["destination"] as? [String: Any]).flatMap(pointFromBaiduLocation)
        let origin = originBD.map(BaiduDatum.bd09ToGcj02) ?? fallbackOrigin
        let destination = destBD.map(BaiduDatum.bd09ToGcj02) ?? fallbackDestination
        let totalDistance = finiteNonNegativeDouble(best["distance"]) ?? 0.0
        let totalDuration = finiteNonNegativeDouble(best["duration"]) ?? 0.0

        let rawSteps = (best["steps"] as? [[String: Any]]) ?? []
        var steps: [NavigationRouteStep] = []
        steps.reserveCapacity(rawSteps.count)
        var sumDist = 0.0
        var sumDur = 0.0

        for stepObj in rawSteps {
            let instruction = stringValue(stepObj["instruction"])
            let roadName = stringValue(stepObj["road_name"])
            let rawPath = stringValue(stepObj["path"])
            let poly = parseBaiduPath(rawPath)
            guard !poly.isEmpty else { continue }

            let geoLength = polylineLengthMeters(poly)
            let parsedDist = finiteNonNegativeDouble(stepObj["distance"]) ?? 0.0
            let stepDist = parsedDist > 0.0 ? parsedDist : geoLength
            let parsedDur = finiteNonNegativeDouble(stepObj["duration"])
            let stepDur = parsedDur ?? max(1.0, stepDist / (mode == .electrobike ? 5.5 : 3.8))
            let turnType = stringValue(stepObj["turn_type"])
            let maneuver = NavigationManeuver.fromBaiduInstruction(instruction, turnType: turnType)
            sumDist += stepDist
            sumDur += stepDur
            steps.append(NavigationRouteStep(
                instruction: instruction,
                roadName: roadName,
                orientation: "",
                distanceMeters: stepDist,
                durationSeconds: stepDur,
                maneuver: maneuver,
                rawAction: turnType,
                polyline: poly
            ))
        }

        if steps.isEmpty {
            // Baidu occasionally returns a single step without `path`; fall back to a straight connector
            // so navigation still starts instead of hard-failing the whole session.
            if totalDistance > 1.0 {
                let fallbackPoly = [origin, destination]
                steps = [NavigationRouteStep(
                    instruction: "沿路线前行",
                    roadName: "",
                    orientation: "",
                    distanceMeters: totalDistance,
                    durationSeconds: totalDuration > 0 ? totalDuration : max(1.0, totalDistance / 5.5),
                    maneuver: .straight,
                    rawAction: "",
                    polyline: fallbackPoly
                )]
                sumDist = totalDistance
                sumDur = totalDuration
            } else {
                throw BaiduNavigationError.emptyRoute
            }
        }

        return NavigationRoute(
            travelMode: mode,
            origin: origin,
            destination: destination,
            destinationName: destinationName.isEmpty ? "目的地" : destinationName,
            totalDistanceMeters: totalDistance > 0.0 ? totalDistance : sumDist,
            totalDurationSeconds: totalDuration > 0.0 ? totalDuration : sumDur,
            steps: steps
        )
    }

    /// Baidu `path` is `lng,lat;lng,lat;…` in BD-09; dedupe and convert to GCJ-02.
    public static func parseBaiduPath(_ raw: String) -> [NavigationGeoPoint] {
        guard !raw.isEmpty else { return [] }
        var pts: [NavigationGeoPoint] = []
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: ",")
            guard parts.count == 2,
                  let lng = Double(parts[0].trimmingCharacters(in: .whitespaces)),
                  let lat = Double(parts[1].trimmingCharacters(in: .whitespaces)),
                  lat.isFinite, lng.isFinite,
                  abs(lat) <= 90.0, abs(lng) <= 180.0 else { continue }
            let gcj = BaiduDatum.bd09ToGcj02(NavigationGeoPoint(latitude: lat, longitude: lng))
            if let last = pts.last,
               abs(last.latitude - gcj.latitude) < 1e-7 && abs(last.longitude - gcj.longitude) < 1e-7 {
                continue
            }
            pts.append(gcj)
        }
        return pts
    }

    private static func polylineLengthMeters(_ pts: [NavigationGeoPoint]) -> Double {
        guard pts.count >= 2 else { return 0.0 }
        var total = 0.0
        for i in 0..<(pts.count - 1) {
            total += GeoCoordMath.haversineMeters(pts[i], pts[i + 1])
        }
        return total
    }

    // MARK: - Internal Helpers

    static func buildQueryURL(path: String, params: [(String, String)]) -> URL? {
        let encoded = params.map { pair -> String in
            let k = pair.0.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? pair.0
            let v = pair.1.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? pair.1
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return URL(string: "\(baseURL)\(path)?\(encoded)")
    }

    private func getData(path: String, params: [(String, String)]) async throws -> Data {
        guard let url = Self.buildQueryURL(path: path, params: params) else {
            throw BaiduNavigationError.invalidResponse
        }
        return try await fetchDataWithTransientRetry(url: url)
    }

    private func fetchDataWithTransientRetry(url: URL) async throws -> Data {
        var lastError: BaiduNavigationError = .networkUnavailable(diagnosticCode: "network_error")
        for attempt in 0..<2 {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    throw BaiduNavigationError.serviceUnavailable(diagnosticCode: "http_\(http.statusCode)")
                }
                return data
            } catch let cancel as CancellationError {
                throw cancel
            } catch let baiduErr as BaiduNavigationError {
                throw baiduErr
            } catch let urlErr as URLError {
                if urlErr.code == .cancelled {
                    throw CancellationError()
                }
                if urlErr.code == .timedOut {
                    lastError = .networkTimeout(diagnosticCode: "url_timeout")
                } else {
                    lastError = .networkUnavailable(diagnosticCode: "url_\(urlErr.code.rawValue)")
                }
                let retryable = urlErr.code == .networkConnectionLost
                    || urlErr.code == .notConnectedToInternet
                    || urlErr.code == .cannotConnectToHost
                if attempt == 0 && retryable {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    continue
                }
                throw lastError
            } catch {
                throw BaiduNavigationError.networkUnavailable(diagnosticCode: "transport_error")
            }
        }
        throw lastError
    }

    private static func checkStatus(_ root: [String: Any]) throws {
        let rawStatus = stringValue(root["status"])
        if rawStatus.isEmpty {
            guard root["result"] != nil || root["results"] != nil else {
                throw BaiduNavigationError.invalidResponse
            }
            return
        }
        if rawStatus == "0" { return }
        throw BaiduNavigationError.serviceError(
            status: rawStatus,
            message: friendlyErrorMessage(status: rawStatus)
        )
    }

    private static func pointFromBaiduLocation(_ obj: [String: Any]) -> NavigationGeoPoint? {
        let lat = finiteDouble(obj["lat"])
        let lng = finiteDouble(obj["lng"])
        guard let lat, let lng, abs(lat) <= 90.0, abs(lng) <= 180.0 else { return nil }
        return NavigationGeoPoint(latitude: lat, longitude: lng)
    }

    private static func stringValue(_ raw: Any?) -> String {
        if let s = raw as? String {
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let n = raw as? NSNumber {
            return n.stringValue
        }
        return ""
    }

    private static func finiteDouble(_ raw: Any?) -> Double? {
        let candidate: Double?
        if let d = raw as? Double {
            candidate = d
        } else if let i = raw as? Int {
            candidate = Double(i)
        } else if let n = raw as? NSNumber {
            candidate = n.doubleValue
        } else if let s = raw as? String {
            candidate = Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            candidate = nil
        }
        guard let v = candidate, v.isFinite else { return nil }
        return v
    }

    private static func finiteNonNegativeDouble(_ raw: Any?) -> Double? {
        guard let v = finiteDouble(raw), v >= 0.0, v <= 1e8 else { return nil }
        return v
    }
}

extension NavigationManeuver {
    /// Parses Baidu `instruction` prose (primary) with `turn_type` as a secondary hint.
    public static func fromBaiduInstruction(_ instruction: String, turnType: String = "") -> NavigationManeuver {
        let text = instruction
        if text.contains("到达") || text.contains("终点") || text.contains("目的地") { return .arrive }
        if text.contains("掉头") || text.contains("调头") { return .uTurn }
        if text.contains("环岛") { return .roundabout }
        if text.contains("左后") { return .sharpLeft }
        if text.contains("右后") { return .sharpRight }
        if text.contains("左前方") || text.contains("靠左") || text.contains("偏左") { return .slightLeft }
        if text.contains("右前方") || text.contains("靠右") || text.contains("偏右") { return .slightRight }
        if text.contains("左转") { return .left }
        if text.contains("右转") { return .right }
        if text.contains("直行") || text.contains("骑行") || text.contains("前行") { return .straight }
        switch turnType {
        case "2": return .slightRight
        case "3", "11": return .right
        case "4": return .sharpRight
        case "5", "12": return .left
        case "6": return .slightLeft
        case "7": return .sharpLeft
        case "8", "13", "14": return .uTurn
        case "10": return .arrive
        default: return .straight
        }
    }
}
