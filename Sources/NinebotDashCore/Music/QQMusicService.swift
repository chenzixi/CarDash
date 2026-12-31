// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// QQ 音乐非官方客户端：QQ 扫码授权、搜索、取流地址与逐行歌词。
/// 协议实现与 QQ 音乐登录流程参考公开的 QQ Connect / QQ 音乐 Light 接口；
/// 未直接拷贝 Coda（AGPL-3.0）源码，保持 CarDash 的 GPL-3.0 许可兼容。
public actor QQMusicService {
    private struct QRSession {
        var cookies: [String: String]
        let qrsig: String
    }

    private struct PersistedSession: Codable {
        var cookies: [String: String]
        var nickname: String
        var avatarURL: String?
    }

    private static let chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    private static let firefoxUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:80.0) Gecko/20100101 Firefox/80.0"
    private static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 QQMusic/9.0.5"
    private static let musicuURL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!
    private static let defaultsKey = "nd_qq_music_session_v1"
    private static let guidKey = "nd_qq_music_guid_v1"

    private let defaults: UserDefaults
    private let plainSession: URLSession
    private var cookies: [String: String] = [:]
    private var nickname: String = ""
    private var avatarURL: String = ""
    private var qrSessions: [String: QRSession] = [:]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 25
        self.plainSession = URLSession(configuration: config)
        if let data = defaults.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode(PersistedSession.self, from: data) {
            self.cookies = saved.cookies
            self.nickname = saved.nickname
            self.avatarURL = saved.avatarURL ?? ""
        }
    }

    // MARK: - Session

    public func sessionSummary() -> QQMusicSessionSummary {
        let loggedIn = hasUsableAccount && !loginKey.isEmpty
        if loggedIn {
            applyProfileFallbacks()
        }
        return QQMusicSessionSummary(isLoggedIn: loggedIn, nickname: nickname, uin: uin, avatarURL: avatarURL)
    }

    /// 恢复会话时读取 QQ 音乐账号资料（昵称与头像），失败时沿用本地缓存与头像兜底。
    public func loadSessionSummary() async -> QQMusicSessionSummary {
        guard hasUsableAccount && !loginKey.isEmpty else {
            return QQMusicSessionSummary(isLoggedIn: false, nickname: "", uin: uin, avatarURL: "")
        }
        if let profile = await fetchAccountProfile() {
            if let nick = Self.usableNickname(profile.nickname) {
                nickname = nick
            }
            if let avatar = profile.avatarURL {
                avatarURL = avatar
            }
        }
        applyProfileFallbacks()
        persistSession()
        return sessionSummary()
    }

    public func logout() {
        cookies = [:]
        nickname = ""
        avatarURL = ""
        qrSessions.removeAll()
        Self.clearSharedQQCookies()
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    private var uin: String {
        Self.normalizedUIN(Self.accountID(from: cookies))
    }

    private var loginKey: String {
        for key in ["qm_keyst", "qqmusic_key", "musickey", "music_key", "wxskey", "p_skey"] {
            if let value = cookies[key], !value.isEmpty { return value }
        }
        return ""
    }

    private var hasUsableAccount: Bool {
        let account = Self.accountID(from: cookies)
        return !account.isEmpty && account != "0" && account != "o0"
    }

    private func persistSession() {
        let saved = PersistedSession(cookies: cookies, nickname: nickname, avatarURL: avatarURL)
        if let data = try? JSONEncoder().encode(saved) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    // MARK: - QR Login

    /// 获取 QQ 登录二维码（图像原始字节由服务端返回，直接可解码为 UIImage）。
    public func startQRLogin() async throws -> QQMusicQRLogin {
        var jar: [String: String] = [:]
        Self.clearSharedQQCookies()

        // 预热 xlogin 页面，获取 pt_login_sig 等必要 Cookie。
        if let preURL = URL(string: "https://xui.ptlogin2.qq.com/cgi-bin/xlogin?appid=716027609&daid=383&style=33&login_text=%E7%99%BB%E5%BD%95&hide_title_bar=1&hide_border=1&target=self&s_url=https%3A%2F%2Fgraph.qq.com%2Foauth2.0%2Flogin_jump&pt_3rd_aid=100497308&theme=2&verify_theme=") {
            let req = makeRequest(url: preURL, method: "GET", headers: ["Referer": "https://xui.ptlogin2.qq.com/"], jar: jar)
            if let result = try? await perform(req, jar: jar, followRedirects: true, captureSharedCookies: true) {
                jar = result.cookies
            }
        }

        let random = String(format: "%.6f", Double.random(in: 0..<1))
        let qrString = "https://ssl.ptlogin2.qq.com/ptqrshow?appid=716027609&e=2&l=M&s=3&d=72&v=4&t=\(random)&daid=383&pt_3rd_aid=100497308"
        guard let qrURL = URL(string: qrString) else {
            throw QQMusicError.invalidResponse("二维码地址无效")
        }
        let qrReq = makeRequest(
            url: qrURL,
            method: "GET",
            headers: ["Referer": "https://xui.ptlogin2.qq.com/"],
            jar: jar
        )
        let qrResult = try await perform(qrReq, jar: jar, followRedirects: true, captureSharedCookies: true)
        jar = qrResult.cookies
        let imageData = qrResult.data
        let qrResponse = qrResult.response
        guard qrResponse.statusCode == 200, !imageData.isEmpty else {
            throw QQMusicError.server("获取 QQ 二维码失败，请检查网络后重试")
        }
        guard let qrsig = jar["qrsig"], !qrsig.isEmpty else {
            throw QQMusicError.server("获取 QQ 二维码失败，请稍后重试")
        }

        let key = UUID().uuidString
        qrSessions[key] = QRSession(cookies: jar, qrsig: qrsig)
        return QQMusicQRLogin(key: key, imageData: imageData, prompt: "请使用 QQ 扫一扫并确认登录")
    }

    public func cancelQRLogin(key: String) {
        qrSessions.removeValue(forKey: key)
    }

    /// 轮询 QQ 扫码状态；扫码确认后自动完成 OAuth 换取 QQ 音乐登录 Cookie。
    public func pollQRLogin(key: String) async -> QQMusicQRPollResult {
        guard var session = qrSessions[key] else { return .expired }

        let token = Self.hash33(session.qrsig)
        var components = URLComponents(string: "https://ssl.ptlogin2.qq.com/ptqrlogin")
        let loginSig = session.cookies["pt_login_sig"] ?? ""
        let action = "0-0-\(Int(Date().timeIntervalSince1970 * 1000.0))"
        components?.queryItems = [
            URLQueryItem(name: "u1", value: "https://graph.qq.com/oauth2.0/login_jump"),
            URLQueryItem(name: "ptqrtoken", value: String(token)),
            URLQueryItem(name: "ptredirect", value: "0"),
            URLQueryItem(name: "h", value: "1"),
            URLQueryItem(name: "t", value: "1"),
            URLQueryItem(name: "g", value: "1"),
            URLQueryItem(name: "from_ui", value: "1"),
            URLQueryItem(name: "ptlang", value: "2052"),
            URLQueryItem(name: "action", value: action),
            URLQueryItem(name: "js_ver", value: "22080914"),
            URLQueryItem(name: "js_type", value: "1"),
            URLQueryItem(name: "login_sig", value: loginSig),
            URLQueryItem(name: "pt_uistyle", value: "40"),
            URLQueryItem(name: "aid", value: "716027609"),
            URLQueryItem(name: "daid", value: "383"),
            URLQueryItem(name: "pt_3rd_aid", value: "100497308"),
            URLQueryItem(name: "o1vId", value: "49283d5cbb01a744d46314da4608d929")
        ]
        guard let url = components?.url else { return .error("登录接口地址无效") }

        var pollCookie = "qrsig=\(session.qrsig)"
        if !loginSig.isEmpty { pollCookie += "; pt_login_sig=\(loginSig)" }
        let req = makeRequest(
            url: url,
            method: "GET",
            headers: [
                "Referer": "https://xui.ptlogin2.qq.com/",
                "Cookie": pollCookie
            ],
            jar: session.cookies
        )

        do {
            let pollResult = try await perform(req, jar: session.cookies, followRedirects: true, captureSharedCookies: true)
            session.cookies = pollResult.cookies
            let data = pollResult.data
            let response = pollResult.response
            guard response.statusCode == 200 else {
                qrSessions[key] = session
                return .error("QQ 登录接口异常（HTTP \(response.statusCode)）")
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            guard let parsed = Self.parsePTUI(text) else {
                qrSessions[key] = session
                return .error("QQ 登录接口返回异常，请重试")
            }

            if parsed.code == "65" || parsed.code == "68" {
                qrSessions.removeValue(forKey: key)
                return .expired
            }
            if parsed.code == "67" {
                qrSessions[key] = session
                return .scanned
            }
            if parsed.code == "0" {
                guard let redirectURL = parsed.url else {
                    qrSessions[key] = session
                    return .error("登录成功但凭证获取失败，请重试")
                }
                do {
                    session = try await completeQQOAuth(session: session, redirectURL: redirectURL)
                } catch {
                    qrSessions[key] = session
                    return .error((error as? LocalizedError)?.errorDescription ?? "QQ 登录失败，请重试")
                }
                qrSessions.removeValue(forKey: key)
                cookies = session.cookies
                nickname = Self.usableNickname(parsed.nickname) ?? ""
                avatarURL = ""
                applyProfileFallbacks()
                persistSession()
                return .confirmed(nickname: nickname, uin: uin, avatarURL: avatarURL)
            }

            qrSessions[key] = session
            return .waiting
        } catch is CancellationError {
            qrSessions[key] = session
            return .waiting
        } catch {
            qrSessions[key] = session
            if (error as NSError).domain == NSURLErrorDomain {
                return .waiting
            }
            return .error((error as? LocalizedError)?.errorDescription ?? "QQ 登录网络异常，请重试")
        }
    }

    private func completeQQOAuth(session: QRSession, redirectURL: String) async throws -> QRSession {
        var session = session
        var current = redirectURL
        for _ in 0..<10 {
            guard let url = URL(string: current), let host = url.host else {
                throw QQMusicError.server("QQ 登录跳转地址无效，请重新扫码")
            }
            if url.scheme != "https" || (host != "qq.com" && !host.hasSuffix(".qq.com")) {
                throw QQMusicError.server("QQ 登录跳转地址无效，请重新扫码")
            }
            let req = makeRequest(
                url: url,
                method: "GET",
                headers: ["Referer": "https://xui.ptlogin2.qq.com/"],
                jar: session.cookies
            )
            let pageResult = try await perform(req, jar: session.cookies, followRedirects: false, captureSharedCookies: true)
            session.cookies = pageResult.cookies
            let response = pageResult.response
            if response.statusCode >= 400 {
                throw QQMusicError.server("QQ 扫码已确认，但登录会话建立失败，请重新扫码")
            }
            guard (300..<400).contains(response.statusCode),
                  let location = response.value(forHTTPHeaderField: "Location"),
                  let next = URL(string: location, relativeTo: url)?.absoluteURL else {
                break
            }
            current = next.absoluteString
        }

        Self.mergeSharedCookies(into: &session.cookies)
        guard let graphKey = session.cookies["p_skey"] ?? session.cookies["skey"], !graphKey.isEmpty else {
            let names = session.cookies.keys.sorted().joined(separator: ",")
            throw QQMusicError.server("QQ 扫码已确认，但未取得授权会话，请重新扫码（Cookie: \(names)）")
        }

        let fields: [String: String] = [
            "response_type": "code",
            "client_id": "100497308",
            "redirect_uri": "https://y.qq.com/portal/wx_redirect.html?login_type=1&surl=https://y.qq.com/",
            "scope": "all",
            "state": "state",
            "switch": "",
            "from_ptlogin": "1",
            "src": "1",
            "update_auth": "1",
            "openapi": "80901010_1030",
            "g_tk": String(Self.hash5381(graphKey)),
            "auth_time": String(Int(Date().timeIntervalSince1970 * 1000.0)),
            "ui": "DFEC5395-9E69-4D3E-96A6-300BB770874D"
        ]
        let body = Self.formEncode(fields).data(using: .utf8)
        guard let authURL = URL(string: "https://graph.qq.com/oauth2.0/authorize") else {
            throw QQMusicError.invalidResponse("QQ 授权地址无效")
        }
        let authReq = makeRequest(
            url: authURL,
            method: "POST",
            headers: [
                "Content-Type": "application/x-www-form-urlencoded",
                "Referer": "https://graph.qq.com/"
            ],
            body: body,
            jar: session.cookies
        )
        let authResult = try await perform(authReq, jar: session.cookies, followRedirects: false, captureSharedCookies: true)
        session.cookies = authResult.cookies
        let authResponse = authResult.response
        let resolvedLocation = authResponse.value(forHTTPHeaderField: "Location")
            .flatMap { URL(string: $0, relativeTo: authURL)?.absoluteURL }
        func codeFromURL(_ url: URL) -> String? {
            URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value
        }
        let code = resolvedLocation.flatMap(codeFromURL) ?? authResponse.url.flatMap(codeFromURL)
        guard let code, !code.isEmpty else {
            throw QQMusicError.server("QQ 授权未返回凭证，请重新扫码")
        }
        return try await exchangeQQCode(session: session, code: code)
    }

    private func exchangeQQCode(session: QRSession, code: String) async throws -> QRSession {
        var session = session
        let payload: [String: Any] = [
            "comm": [
                "g_tk": 5381,
                "platform": "yqq",
                "ct": 24,
                "cv": 0
            ],
            "req": [
                "module": "QQConnectLogin.LoginServer",
                "method": "QQLogin",
                "param": ["code": code]
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(
            url: Self.musicuURL,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "Referer": "https://y.qq.com/"
            ],
            body: body,
            jar: session.cookies
        )
        let loginResult = try await perform(req, jar: session.cookies, followRedirects: true, captureSharedCookies: true)
        session.cookies = loginResult.cookies
        let data = loginResult.data
        let response = loginResult.response
        guard (200..<300).contains(response.statusCode) else {
            throw QQMusicError.server("QQ 授权已完成，但 QQ 音乐登录失败，请重试")
        }
        guard let json = Self.parseJSONObject(data) else {
            throw QQMusicError.server("QQ 音乐登录响应异常，请重试")
        }
        if let topCode = Self.intValue(json["code"]), topCode != 0 {
            throw QQMusicError.server("QQ 音乐拒绝登录（\(topCode)），请重新登录")
        }
        let reqObject = (json["req"] as? [String: Any]) ?? (json["req_0"] as? [String: Any])
        if let reqCode = reqObject.flatMap({ Self.intValue($0["code"]) }), reqCode != 0 {
            throw QQMusicError.server("QQ 音乐凭证换取失败（\(reqCode)），请重新登录")
        }

        if let dataObject = reqObject?["data"] as? [String: Any] {
            if let key = Self.stringValue(dataObject["musickey"]), !key.isEmpty {
                session.cookies["musickey"] = key
                session.cookies["qm_keyst"] = key
                session.cookies["qqmusic_key"] = key
            }
            if let id = Self.stringValue(dataObject["str_musicid"]), Self.hasUsableID(id) {
                session.cookies["str_musicid"] = id
                session.cookies["uin"] = id
            } else if let id = Self.stringValue(dataObject["musicid"]), Self.hasUsableID(id) {
                session.cookies["uin"] = id
            }
            if let encrypted = Self.stringValue(dataObject["encryptUin"]), !encrypted.isEmpty {
                session.cookies["encryptUin"] = encrypted
            }
            if let loginType = Self.intValue(dataObject["loginType"]), (1...2).contains(loginType) {
                session.cookies["music_login_type"] = String(loginType)
            }
            for key in ["openid", "unionid", "refresh_token", "refresh_key", "musickeyCreateTime", "keyExpiresIn"] {
                if let value = Self.stringValue(dataObject[key]), !value.isEmpty {
                    session.cookies[key] = value
                }
            }
        }

        let hasKey = ["musickey", "qm_keyst", "qqmusic_key", "music_key"].contains { key in
            if let value = session.cookies[key] { return !value.isEmpty }
            return false
        }
        let account = Self.accountID(from: session.cookies)
        guard hasKey, Self.hasUsableID(account) else {
            throw QQMusicError.server("QQ 已授权，但未取得 QQ 音乐登录凭证，请重新登录")
        }
        return session
    }

    // MARK: - Account profile

    /// 登录后读取 QQ 音乐账号昵称与头像；使用移动端会话参数，失败时由本地 Cookie 与头像地址兜底。
    private func fetchAccountProfile() async -> (nickname: String?, avatarURL: String?)? {
        guard hasUsableAccount && !loginKey.isEmpty else { return nil }
        let uid = uin
        let musicKey = loginKey
        let loginType: Int = (cookies["music_login_type"] == "1" || musicKey.hasPrefix("W_X")) ? 1 : 2
        var comm: [String: Any] = [
            "ct": 11,
            "cv": 14090008,
            "v": 14090008,
            "chid": "10003505",
            "os_ver": "15",
            "phonetype": "24122RKC7C",
            "tmeAppID": "qqmusic",
            "nettype": "NETWORK_WIFI",
            "udid": "0",
            "OpenUDID": "0",
            "QIMEI36": "0",
            "uin": uid,
            "qq": uid,
            "authst": musicKey,
            "tmeLoginType": loginType
        ]

        // 先获取客户端会话 uid/sid/userip，供用户资料接口识别登录态。
        if let sessionJSON = await postAccountMusicu(
            comm: comm,
            module: "music.getSession.session",
            method: "GetSession",
            param: ["caller": 0, "uid": uid, "vkey": 0]
        ), let block = Self.responseBlock(sessionJSON),
           Self.intValue(block["code"]) == 0,
           let data = block["data"] as? [String: Any],
           let session = data["session"] as? [String: Any] {
            for key in ["uid", "sid", "userip"] {
                if let value = Self.optionalString(session[key]) {
                    comm[key] = value
                }
            }
        }

        guard let json = await postAccountMusicu(
            comm: comm,
            module: "music.UserInfo.userInfoServer",
            method: "GetLoginUserInfo",
            param: [:]
        ), let block = Self.responseBlock(json) else { return nil }
        if let code = Self.intValue(block["code"]), code != 0 { return nil }
        guard let data = block["data"] as? [String: Any] else { return nil }
        let info = (data["info"] as? [String: Any])
            ?? (data["user_info"] as? [String: Any])
            ?? (data["userInfo"] as? [String: Any])
            ?? (data["profile"] as? [String: Any])
            ?? data

        let nick = Self.optionalString(info["nick"])
            ?? Self.optionalString(info["nickname"])
            ?? Self.optionalString(info["name"])
            ?? Self.optionalString(info["nickName"])
        let avatarRaw = Self.optionalString(info["logo"])
            ?? Self.optionalString(info["headpic"])
            ?? Self.optionalString(info["headimgurl"])
            ?? Self.optionalString(info["avatar"])
            ?? Self.optionalString(info["avatarUrl"])
            ?? Self.optionalString(info["headurl"])
            ?? Self.optionalString(info["headUrl"])
            ?? Self.optionalString(info["pic"])
        let avatar = avatarRaw.flatMap(Self.normalizedAvatarURL)
        if nick == nil && avatar == nil { return nil }
        return (nickname: nick, avatarURL: avatar)
    }

    private func postAccountMusicu(
        comm: [String: Any],
        module: String,
        method: String,
        param: [String: Any]
    ) async -> [String: Any]? {
        let payload: [String: Any] = [
            "comm": comm,
            "request": [
                "module": module,
                "method": method,
                "param": param
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        let req = makeRequest(
            url: Self.musicuURL,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "User-Agent": "QQMusic 14090008(android 15)",
                "Referer": "https://y.qq.com/"
            ],
            body: body,
            jar: cookies
        )
        guard let result = try? await perform(req, jar: cookies, followRedirects: true),
              result.response.statusCode == 200,
              let json = Self.parseJSONObject(result.data) else { return nil }
        return json
    }

    private static func responseBlock(_ json: [String: Any]) -> [String: Any]? {
        for key in ["request", "req_0", "req"] {
            if let block = json[key] as? [String: Any] { return block }
        }
        return nil
    }

    /// 资料接口不可用时仍保证有昵称和头像可展示：昵称取 Cookie 或用户编号，头像用 QQ 头像地址兜底。
    private func applyProfileFallbacks() {
        guard hasUsableAccount && !loginKey.isEmpty else { return }
        if avatarURL.isEmpty {
            avatarURL = Self.fallbackAvatarURL(uin: uin) ?? ""
        }
        if nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nickname = Self.cookieNickname(cookies, uin: uin) ?? "QQ音乐用户\(uin.suffix(4))"
        }
    }

    private static func cookieNickname(_ cookies: [String: String], uin: String) -> String? {
        let keys = ["ptnick_\(uin)", "ptnick_0\(uin)", "ptnick", "nick", "nickname"]
        for key in keys {
            if let raw = cookies[key] {
                let decoded = raw.removingPercentEncoding ?? raw
                if let usable = usableNickname(decoded) {
                    return decodeHTMLEntities(usable)
                }
            }
        }
        return nil
    }

    private static func fallbackAvatarURL(uin: String) -> String? {
        guard hasUsableID(uin) else { return nil }
        return "https://q.qlogo.cn/headimg_dl?dst_uin=\(encodeURIComponent(uin))&spec=100"
    }

    private static func normalizedAvatarURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("//") {
            value = "https:" + value
        } else if value.lowercased().hasPrefix("http://") {
            value = "https://" + String(value.dropFirst(7))
        }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return value
    }

    // MARK: - Search

    public func searchSongs(keyword: String, limit: Int = 30, page: Int = 1) async throws -> [QQMusicTrack] {
        let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }

        // 新版移动端统一网关优先；旧网页 CGI 在部分网络/未登录会话下会返回空结构或验证页，作为兜底。
        do {
            let tracks = try await searchSongsViaMobileGateway(query: query, limit: limit, page: page)
            if !tracks.isEmpty { return tracks }
        } catch {
            if Task.isCancelled { throw QQMusicError.cancelled }
        }

        return try await searchSongsViaLegacyWebCGI(query: query, limit: limit, page: page)
    }

    private func searchSongsViaMobileGateway(query: String, limit: Int, page: Int) async throws -> [QQMusicTrack] {
        let pageSize = max(1, min(limit, 30))
        let payload: [String: Any] = [
            "comm": [
                "ct": "19",
                "cv": "1859",
                "uin": hasUsableAccount ? uin : "0",
                "platform": "h5"
            ],
            "req_0": [
                "module": "music.search.SearchCgiService",
                "method": "DoSearchForQQMusicMobile",
                "param": [
                    "searchid": String(Int64(Date().timeIntervalSince1970 * 1000)),
                    "query": query,
                    "search_type": 0,
                    "num_per_page": pageSize,
                    "page_num": max(1, page),
                    "highlight": 1,
                    "grp": 1
                ]
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(
            url: Self.musicuURL,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "User-Agent": Self.mobileUA,
                "Referer": "https://y.qq.com/",
                "Origin": "https://y.qq.com"
            ],
            body: body,
            jar: cookies
        )
        let result = try await perform(req, jar: cookies, followRedirects: true)
        guard result.response.statusCode == 200, let json = Self.parseJSONObject(result.data) else {
            throw QQMusicError.invalidResponse("QQ 音乐搜索响应异常（移动网关 HTTP \(result.response.statusCode)）")
        }
        guard let block = Self.responseBlock(json) else {
            throw QQMusicError.invalidResponse("QQ 音乐搜索数据结构异常")
        }
        if let code = Self.intValue(block["code"]), code != 0 {
            let message = Self.optionalString(block["code_desc"]) ?? "搜索服务返回 \(code)"
            throw QQMusicError.server(message)
        }

        let dataObject = block["data"] as? [String: Any]
        if let dataCode = Self.intValue(dataObject?["code"]), dataCode != 0 {
            let message = Self.optionalString(dataObject?["msg"]) ?? "搜索服务返回 \(dataCode)"
            throw QQMusicError.server(message)
        }
        let bodyObject = dataObject?["body"] as? [String: Any]
        let list = (bodyObject?["item_song"] as? [[String: Any]])
            ?? ((bodyObject?["song"] as? [String: Any])?["list"] as? [[String: Any]])
        guard let list else {
            throw QQMusicError.invalidResponse("QQ 音乐搜索结果结构异常")
        }
        return list.compactMap { Self.mapTrack($0) }
    }

    private func searchSongsViaLegacyWebCGI(query: String, limit: Int, page: Int) async throws -> [QQMusicTrack] {
        var components = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "w", value: query),
            URLQueryItem(name: "n", value: String(max(1, min(limit, 30)))),
            URLQueryItem(name: "p", value: String(max(1, page))),
            URLQueryItem(name: "t", value: "0")
        ]
        guard let url = components?.url else { return [] }
        var jar = cookies
        let req = makeRequest(
            url: url,
            method: "GET",
            headers: [
                "User-Agent": Self.mobileUA,
                "Referer": "https://y.qq.com/portal/player.html"
            ],
            jar: jar
        )
        let searchResult = try await perform(req, jar: jar, followRedirects: true)
        jar = searchResult.cookies
        let data = searchResult.data
        let response = searchResult.response
        guard response.statusCode == 200, let json = Self.parseJSONObject(data) else {
            throw QQMusicError.invalidResponse("QQ 音乐搜索响应异常（HTTP \(response.statusCode)）")
        }
        if let code = Self.intValue(json["code"]), code != 0 {
            throw QQMusicError.server("QQ 音乐搜索失败（\(code)）")
        }
        guard let dataObj = json["data"] as? [String: Any],
              let songObj = dataObj["song"] as? [String: Any],
              let list = songObj["list"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap { Self.mapTrack($0) }
    }

    // MARK: - Recommendations

    /// 获取 QQ 音乐歌曲推荐：综合推荐混合热歌/新歌/飙升榜，榜单分类直接读取对应榜单。
    public func fetchRecommendedSongs(category: QQMusicRecommendCategory, limit: Int = 30) async throws -> [QQMusicTrack] {
        let maxCount = max(1, min(limit, 60))
        if let topID = category.topListID {
            return try await fetchTopListSongs(topID: topID, limit: maxCount)
        }

        let perList = max(8, (maxCount + 2) / 3)
        var lists: [[QQMusicTrack]] = []
        var lastError: Error?
        for topID in [26, 27, 62] {
            do {
                lists.append(try await fetchTopListSongs(topID: topID, limit: perList))
            } catch {
                lastError = error
            }
        }
        guard !lists.isEmpty else {
            throw lastError ?? QQMusicError.invalidResponse("QQ 音乐推荐数据异常")
        }

        var seen = Set<String>()
        var output: [QQMusicTrack] = []
        var index = 0
        while output.count < maxCount {
            var addedAny = false
            for list in lists where index < list.count {
                let track = list[index]
                if seen.insert(track.songMID).inserted {
                    output.append(track)
                    addedAny = true
                    if output.count >= maxCount { break }
                }
            }
            if !addedAny && lists.allSatisfy({ index >= $0.count }) { break }
            index += 1
        }
        guard !output.isEmpty else {
            throw QQMusicError.invalidResponse("QQ 音乐推荐暂无歌曲")
        }
        return output
    }

    /// 获取 QQ 音乐推荐歌单（公开接口，不依赖个人收藏设备凭证）。
    public func fetchRecommendedPlaylists(limit: Int = 12) async throws -> [QQMusicPlaylist] {
        let size = max(1, min(limit, 30))
        let payload: [String: Any] = [
            "comm": [
                "ct": 24,
                "cv": 0,
                "uin": 0,
                "g_tk": 5381,
                "platform": "yqq"
            ],
            "req_1": [
                "module": "music.playlist.PlaylistSquare",
                "method": "GetRecommendFeed",
                "param": ["From": 0, "Size": size]
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let req = makeRequest(
            url: Self.musicuURL,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "User-Agent": Self.mobileUA,
                "Referer": "https://y.qq.com/"
            ],
            body: body,
            jar: cookies
        )
        let result = try await perform(req, jar: cookies, followRedirects: true)
        guard result.response.statusCode == 200, let json = Self.parseJSONObject(result.data) else {
            throw QQMusicError.invalidResponse("QQ 音乐推荐歌单响应异常")
        }
        let block = json["req_1"] as? [String: Any]
        if let code = Self.intValue(block?["code"]), code != 0 {
            throw QQMusicError.server("QQ 音乐推荐歌单请求失败（\(code)）")
        }
        guard let data = block?["data"] as? [String: Any],
              let list = data["List"] as? [[String: Any]] else {
            return []
        }
        var playlists: [QQMusicPlaylist] = []
        var seen = Set<String>()
        for entry in list {
            let playlistObject = entry["Playlist"] as? [String: Any] ?? entry
            let basic = playlistObject["basic"] as? [String: Any] ?? playlistObject
            guard let id = Self.optionalString(basic["tid"]) ?? Self.optionalString(basic["dissid"]) ?? Self.optionalString(basic["id"]),
                  !id.isEmpty,
                  !seen.contains(id) else { continue }
            let title = Self.optionalString(basic["title"]) ?? Self.optionalString(basic["dissname"]) ?? "推荐歌单"
            let creatorObject = basic["creator"] as? [String: Any]
            let creator = Self.optionalString(creatorObject?["nick"]) ?? Self.optionalString(basic["nickname"]) ?? ""
            let coverObject = basic["cover"] as? [String: Any]
            let cover = Self.optionalString(coverObject?["medium_url"])
                ?? Self.optionalString(coverObject?["big_url"])
                ?? Self.optionalString(coverObject?["small_url"])
                ?? Self.optionalString(coverObject?["default_url"])
                ?? Self.optionalString(basic["cover"])
            let playCount = Self.int64Value(basic["play_cnt"]) ?? Self.int64Value(basic["listennum"]) ?? 0
            let trackCount = Int(Self.int64Value(basic["song_cnt"]) ?? Self.int64Value(basic["songnum"]) ?? 0)
            seen.insert(id)
            playlists.append(QQMusicPlaylist(
                id: id,
                title: Self.decodeHTMLEntities(title),
                coverURL: cover,
                creator: Self.decodeHTMLEntities(creator),
                playCount: playCount,
                trackCount: trackCount
            ))
            if playlists.count >= size { break }
        }
        return playlists
    }

    /// 读取公开歌单内的歌曲列表。
    public func fetchPlaylistTracks(id: String, limit: Int = 120) async throws -> [QQMusicTrack] {
        let cleanID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else { return [] }
        let loginUin = hasUsableAccount ? uin : "0"
        var components = URLComponents(string: "https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg")
        components?.queryItems = [
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "utf8", value: "1"),
            URLQueryItem(name: "onlysong", value: "0"),
            URLQueryItem(name: "new_format", value: "1"),
            URLQueryItem(name: "disstid", value: cleanID),
            URLQueryItem(name: "loginUin", value: loginUin),
            URLQueryItem(name: "hostUin", value: "0"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "inCharset", value: "utf8"),
            URLQueryItem(name: "outCharset", value: "utf-8"),
            URLQueryItem(name: "notice", value: "0"),
            URLQueryItem(name: "platform", value: "yqq.json"),
            URLQueryItem(name: "needNewCode", value: "0")
        ]
        guard let url = components?.url else {
            throw QQMusicError.invalidResponse("歌单地址无效")
        }
        let jar = cookies
        let req = makeRequest(
            url: url,
            method: "GET",
            headers: ["Referer": "https://y.qq.com/n/yqq/playlist"],
            jar: jar
        )
        let result = try await perform(req, jar: jar, followRedirects: true)
        guard result.response.statusCode == 200, let json = Self.parseJSONObject(result.data) else {
            throw QQMusicError.invalidResponse("QQ 音乐歌单响应异常")
        }
        guard let cdlist = json["cdlist"] as? [[String: Any]],
              let detail = cdlist.first,
              let songList = detail["songlist"] as? [[String: Any]] else {
            throw QQMusicError.invalidResponse("QQ 音乐歌单暂无歌曲")
        }
        var tracks: [QQMusicTrack] = []
        var seen = Set<String>()
        for item in songList {
            let raw = (item["track_info"] as? [String: Any]) ?? item
            guard let track = Self.mapTrack(raw), !seen.contains(track.songMID) else { continue }
            seen.insert(track.songMID)
            tracks.append(track)
            if tracks.count >= max(1, limit) { break }
        }
        guard !tracks.isEmpty else {
            throw QQMusicError.invalidResponse("QQ 音乐歌单暂无歌曲")
        }
        return tracks
    }

    private func fetchTopListSongs(topID: Int, limit: Int) async throws -> [QQMusicTrack] {
        var components = URLComponents(string: "https://c.y.qq.com/v8/fcg-bin/fcg_v8_toplist_cp.fcg")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "page", value: "detail"),
            URLQueryItem(name: "type", value: "top"),
            URLQueryItem(name: "topid", value: String(topID)),
            URLQueryItem(name: "song_begin", value: "0"),
            URLQueryItem(name: "song_num", value: String(max(1, limit)))
        ]
        guard let url = components?.url else {
            throw QQMusicError.invalidResponse("QQ 音乐榜单地址无效")
        }
        let jar = cookies
        let req = makeRequest(
            url: url,
            method: "GET",
            headers: ["Referer": "https://y.qq.com/"],
            jar: jar
        )
        let result = try await perform(req, jar: jar, followRedirects: true)
        guard result.response.statusCode == 200, let json = Self.parseJSONObject(result.data) else {
            throw QQMusicError.invalidResponse("QQ 音乐榜单响应异常")
        }
        let list = json["songlist"] as? [[String: Any]] ?? []
        let tracks = list.compactMap { Self.mapTrack($0) }
        guard !tracks.isEmpty else {
            throw QQMusicError.invalidResponse("QQ 音乐榜单暂无歌曲")
        }
        return tracks
    }

    // MARK: - Lyrics

    public func fetchLyrics(for track: QQMusicTrack) async throws -> [LyricLine] {
        // 主接口使用 crypt=0，直接返回 Base64 编码的标准 LRC。
        let payload: [String: Any] = [
            "comm": [
                "ct": 11,
                "cv": "1003006",
                "uin": 0,
                "tmeAppID": "qqmusiclight"
            ],
            "req_0": [
                "module": "music.musichallSong.PlayLyricInfo",
                "method": "GetPlayLyricInfo",
                "param": [
                    "songID": track.songID,
                    "songMID": track.songMID,
                    "crypt": 0,
                    "ct": 19,
                    "cv": 2111,
                    "trans": 0,
                    "roma": 0,
                    "qrc": 0,
                    "qrc_t": 0,
                    "lrc_t": 0,
                    "trans_t": 0,
                    "type": 0
                ]
            ]
        ]
        if let lrc = try await fetchLyricText(payload: payload), !lrc.isEmpty {
            let lines = QQLyricParser.parse(lrc)
            if !lines.isEmpty { return lines }
        }

        // 旧接口兜底。
        var components = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")
        components?.queryItems = [
            URLQueryItem(name: "songmid", value: track.songMID),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "0"),
            URLQueryItem(name: "g_tk", value: "5381"),
            URLQueryItem(name: "platform", value: "yqq")
        ]
        if let url = components?.url {
            var jar = cookies
            let req = makeRequest(
                url: url,
                method: "GET",
                headers: ["Referer": "https://y.qq.com/portal/player.html"],
                jar: jar
            )
            if let fallbackResult = try? await perform(req, jar: jar, followRedirects: true),
               fallbackResult.response.statusCode == 200,
               let json = Self.parseJSONObject(fallbackResult.data),
               let encoded = json["lyric"] as? String,
               let text = Self.decodeBase64Text(encoded) {
                return QQLyricParser.parse(text)
            }
        }
        return []
    }

    private func fetchLyricText(payload: [String: Any]) async throws -> String? {
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload),
              let bodyText = String(data: bodyData, encoding: .utf8) else { return nil }
        var components = URLComponents(url: Self.musicuURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "data", value: bodyText)
        ]
        guard let url = components?.url else { return nil }
        var jar = cookies
        let req = makeRequest(url: url, method: "GET", headers: ["Referer": "https://y.qq.com/"], jar: jar)
        let lyricResult = try await perform(req, jar: jar, followRedirects: true)
        let data = lyricResult.data
        let response = lyricResult.response
        guard response.statusCode == 200, let json = Self.parseJSONObject(data) else { return nil }
        let reqObject = json["req_0"] as? [String: Any]
        guard let dataObject = reqObject?["data"] as? [String: Any] else { return nil }
        guard let encoded = dataObject["lyric"] as? String, !encoded.isEmpty else { return nil }
        return Self.decodeBase64Text(encoded)
    }

    // MARK: - Playback URL

    /// 返回可尝试的音频地址候选列表（优先 320k MP3，回退 128k MP3）。
    public func playURLs(for track: QQMusicTrack) async throws -> [URL] {
        guard hasUsableAccount && !loginKey.isEmpty else {
            throw QQMusicError.notLoggedIn
        }
        let uid = uin
        let guid: String = {
            if let saved = defaults.string(forKey: Self.guidKey), saved.count >= 8 { return saved }
            let value = String(Int.random(in: 100000000...999999999))
            defaults.set(value, forKey: Self.guidKey)
            return value
        }()
        let key = loginKey
        let mediaMid = (track.mediaMID?.isEmpty == false) ? track.mediaMID! : track.songMID

        var filenames: [String] = []
        for (prefix, ext) in [("M800", "mp3"), ("M500", "mp3")] {
            let candidates = [
                "\(prefix)\(track.songMID)\(mediaMid).\(ext)",
                "\(prefix)\(mediaMid).\(ext)",
                "\(prefix)\(track.songMID)\(track.songMID).\(ext)",
                "\(prefix)\(track.songMID).\(ext)"
            ]
            for name in candidates where !filenames.contains(name) {
                filenames.append(name)
            }
        }

        var comm: [String: Any] = [
            "uin": Int64(uid) ?? 0,
            "format": "json",
            "ct": 19,
            "cv": 0,
            "g_tk": Self.hash5381(key)
        ]
        if !key.isEmpty { comm["authst"] = key }

        let payload: [String: Any] = [
            "comm": comm,
            "req": [
                "module": "CDN.SrfCdnDispatchServer",
                "method": "GetCdnDispatch",
                "param": [
                    "guid": guid,
                    "calltype": 0,
                    "userip": ""
                ]
            ],
            "req_0": [
                "module": "vkey.GetVkeyServer",
                "method": "CgiGetVkey",
                "param": [
                    "filename": filenames,
                    "guid": guid,
                    "songmid": Array(repeating: track.songMID, count: filenames.count),
                    "songtype": Array(repeating: 0, count: filenames.count),
                    "uin": uid,
                    "loginflag": 1,
                    "platform": "20"
                ]
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        guard let bodyText = String(data: body, encoding: .utf8),
              var components = URLComponents(url: Self.musicuURL, resolvingAgainstBaseURL: false) else {
            throw QQMusicError.invalidResponse("播放请求构造失败")
        }
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "data", value: bodyText)
        ]
        guard let requestURL = components.url else {
            throw QQMusicError.invalidResponse("播放请求地址无效")
        }
        var jar = cookies
        // 补全兼容字段，避免部分接口只认 uin。
        if jar["uin"] == nil || jar["uin"] == "0" { jar["uin"] = uid }
        let req = makeRequest(
            url: requestURL,
            method: "GET",
            headers: [
                "User-Agent": Self.firefoxUA,
                "Referer": "https://y.qq.com/",
                "Origin": "https://y.qq.com"
            ],
            jar: jar
        )
        let playResult = try await perform(req, jar: jar, followRedirects: true)
        jar = playResult.cookies
        let data = playResult.data
        let response = playResult.response
        guard response.statusCode == 200, let json = Self.parseJSONObject(data) else {
            throw QQMusicError.invalidResponse("播放接口响应异常")
        }
        if let topCode = Self.intValue(json["code"]), topCode != 0 {
            throw QQMusicError.server("播放接口返回错误（\(topCode)）")
        }
        guard let req0 = json["req_0"] as? [String: Any] else {
            throw QQMusicError.invalidResponse("播放接口返回了无法识别的数据")
        }
        if let code = Self.intValue(req0["code"]), code != 0 {
            throw QQMusicError.server("播放请求被拒绝（\(code)）")
        }
        guard let dataObj = req0["data"] as? [String: Any] else {
            throw QQMusicError.invalidResponse("播放接口缺少音频数据")
        }
        let sips = (dataObj["sip"] as? [String])?.filter { !$0.isEmpty } ?? []
        let infos = dataObj["midurlinfo"] as? [[String: Any]] ?? []
        guard let purl = infos.compactMap({ Self.stringValue($0["purl"]) }).first(where: { !$0.isEmpty }) else {
            let results = infos.compactMap { Self.intValue($0["result"]) }.filter { $0 != 0 }
            if results.contains(104003) || results.contains(1048577) {
                throw QQMusicError.noStream("当前账号没有这首歌的播放权限（可能需要绿钻/会员，或版权受限）")
            }
            throw QQMusicError.noStream("未获取到播放地址（可能需要登录会员账号或该歌曲无版权）")
        }

        var urls: [URL] = []
        let bases = sips.isEmpty ? ["https://ws.stream.qqmusic.qq.com/"] : sips
        for rawBase in bases {
            var base = rawBase
            if base.hasPrefix("http://") { base = "https://" + base.dropFirst(7) }
            if !base.hasSuffix("/") && !purl.hasPrefix("/") { base += "/" }
            let full: String
            if purl.hasPrefix("http://") || purl.hasPrefix("https://") {
                full = purl
            } else {
                full = base + purl
            }
            if let url = URL(string: full), !urls.contains(url) {
                urls.append(url)
            }
        }
        // 备用 CDN 域名（部分节点不支持 https 时使用官方 isure 节点）。
        if let firstPath = urls.first {
            let querySuffix = firstPath.query.map { "?\($0)" } ?? ""
            let fallbackString = "https://isure.stream.qqmusic.qq.com/\(firstPath.lastPathComponent)\(querySuffix)"
            if let fallback = URL(string: fallbackString), !urls.contains(fallback) {
                urls.append(fallback)
            }
        }
        guard !urls.isEmpty else {
            throw QQMusicError.invalidResponse("播放地址无效")
        }
        return urls
    }

    // MARK: - Helpers

    private func makeRequest(
        url: URL,
        method: String,
        headers: [String: String] = [:],
        body: Data? = nil,
        jar: [String: String]
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 20
        request.setValue(Self.chromeUA, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        if !jar.isEmpty {
            request.setValue(Self.cookieHeader(jar), forHTTPHeaderField: "Cookie")
        }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    private func perform(
        _ request: URLRequest,
        jar: [String: String],
        followRedirects: Bool,
        captureSharedCookies: Bool = false
    ) async throws -> (data: Data, response: HTTPURLResponse, cookies: [String: String]) {
        let data: Data
        let response: URLResponse
        if captureSharedCookies {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = true
            config.httpCookieStorage = HTTPCookieStorage.shared
            config.httpCookieAcceptPolicy = .always
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 25
            let session: URLSession
            if followRedirects {
                session = URLSession(configuration: config)
            } else {
                session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
            }
            defer { session.finishTasksAndInvalidate() }
            (data, response) = try await session.data(for: request)
        } else if followRedirects {
            (data, response) = try await plainSession.data(for: request)
        } else {
            let delegate = NoRedirectDelegate()
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.httpCookieAcceptPolicy = .never
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 25
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            (data, response) = try await session.data(for: request)
        }
        guard let http = response as? HTTPURLResponse else {
            throw QQMusicError.invalidResponse("网络响应无效")
        }
        var merged = jar
        Self.mergeSetCookies(from: http, into: &merged)
        if captureSharedCookies {
            Self.mergeSharedCookies(into: &merged)
        }
        return (data, http, merged)
    }

    private static func cookieHeader(_ jar: [String: String]) -> String {
        let priority = ["uin", "qqmusic_uin", "qm_keyst", "qqmusic_key", "musickey", "music_key", "wxskey", "p_skey", "skey", "pt4_token", "wxuin"]
        var seen = Set<String>()
        var pairs: [String] = []
        // 兼容微信/QQ 账号：没有可用 uin 但存在 wxuin 时补一个 uin，便于老接口识别。
        if !hasUsableID(jar["uin"]), let wxuin = jar["wxuin"], !wxuin.isEmpty {
            pairs.append("uin=\(wxuin)")
            seen.insert("uin")
        }
        for key in priority where seen.insert(key).inserted {
            if let value = jar[key], !value.isEmpty {
                pairs.append("\(key)=\(value)")
            }
        }
        for key in jar.keys.sorted() where seen.insert(key).inserted {
            if let value = jar[key], !value.isEmpty {
                pairs.append("\(key)=\(value)")
            }
        }
        return pairs.joined(separator: "; ")
    }

    private static func mergeSetCookies(from response: HTTPURLResponse, into jar: inout [String: String]) {
        if let url = response.url {
            var fields: [String: String] = [:]
            for (rawKey, rawValue) in response.allHeaderFields {
                let rawName = String(describing: rawKey)
                let key = rawName.lowercased() == "set-cookie" ? "Set-Cookie" : rawName
                let value: String
                if let string = rawValue as? String {
                    value = string
                } else if let array = rawValue as? [Any] {
                    value = array.map { String(describing: $0) }.joined(separator: "\n")
                } else {
                    value = String(describing: rawValue)
                }
                if let existing = fields[key] {
                    fields[key] = existing + "\n" + value
                } else {
                    fields[key] = value
                }
            }
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                jar[cookie.name] = cookie.value
            }
        }
        for (rawKey, rawValue) in response.allHeaderFields {
            guard String(describing: rawKey).lowercased() == "set-cookie" else { continue }
            let pieces: [String]
            if let value = rawValue as? String {
                pieces = value.replacingOccurrences(
                    of: ",(?=\\s*[A-Za-z0-9_\\-]+=)",
                    with: "\n",
                    options: .regularExpression
                ).components(separatedBy: "\n")
            } else if let values = rawValue as? [Any] {
                pieces = values.flatMap { value -> [String] in
                    String(describing: value).replacingOccurrences(
                        of: ",(?=\\s*[A-Za-z0-9_\\-]+=)",
                        with: "\n",
                        options: .regularExpression
                    ).components(separatedBy: "\n")
                }
            } else {
                pieces = String(describing: rawValue).components(separatedBy: "\n")
            }
            for piece in pieces {
                let parts = piece.split(separator: ";", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let first = parts.first, let eq = first.firstIndex(of: "=") else { continue }
                let name = first[..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
                let val = first[first.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let attributes = parts.dropFirst().joined(separator: ";").lowercased()
                // 扁平 Cookie 字典不区分域名：忽略删除指令，避免 qq.com 的过期 p_skey 覆盖 graph.qq.com 的有效 p_skey。
                let isDeletion = val.isEmpty
                    || attributes.contains("max-age=0")
                    || attributes.contains("expires=thu, 01 jan 1970")
                    || attributes.contains("expires=fri, 01 jan 1970")
                if isDeletion { continue }
                jar[name] = val
            }
        }
    }

    private static func isQQHost(_ host: String) -> Bool {
        let value = host.lowercased()
        return value == "qq.com" || value.hasSuffix(".qq.com")
    }

    private static func clearSharedQQCookies() {
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where cookie.domain.lowercased().contains("qq.com") {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    private static func mergeSharedCookies(into jar: inout [String: String]) {
        for cookie in HTTPCookieStorage.shared.cookies ?? [] {
            var domain = cookie.domain.lowercased()
            if domain.hasPrefix(".") { domain.removeFirst() }
            guard isQQHost(domain) else { continue }
            if !cookie.name.isEmpty && !cookie.value.isEmpty {
                jar[cookie.name] = cookie.value
            }
        }
    }

    private static func unwrapSongItem(_ item: [String: Any]) -> [String: Any] {
        if item["songmid"] != nil || item["mid"] != nil || item["songname"] != nil || item["name"] != nil {
            return item
        }
        for key in ["songInfo", "songinfo", "track_info", "trackInfo", "data", "song"] {
            if let nested = item[key] as? [String: Any] {
                let unwrapped = unwrapSongItem(nested)
                if unwrapped["songmid"] != nil || unwrapped["mid"] != nil || unwrapped["songname"] != nil || unwrapped["name"] != nil {
                    return unwrapped
                }
            }
        }
        return item
    }

    private static func optionalString(_ value: Any?) -> String? {
        guard let string = stringValue(value)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else {
            return nil
        }
        return string
    }

    private static func mapTrack(_ rawItem: [String: Any]) -> QQMusicTrack? {
        let item = unwrapSongItem(rawItem)
        guard let songMID = optionalString(item["songmid"]) ?? optionalString(item["mid"]), !songMID.isEmpty else {
            return nil
        }
        let songID = int64Value(item["songid"]) ?? int64Value(item["id"]) ?? 0
        let name = optionalString(item["songname"]) ?? optionalString(item["name"]) ?? optionalString(item["title"]) ?? "未知歌曲"
        let albumObject = item["album"] as? [String: Any]
        let album = optionalString(item["albumname"]) ?? optionalString(albumObject?["name"]) ?? optionalString(item["albumName"]) ?? ""
        let albumMID = optionalString(item["albummid"]) ?? optionalString(albumObject?["mid"]) ?? optionalString(item["albumMID"])
        let fileObject = item["file"] as? [String: Any]
        let mediaMID = optionalString(item["media_mid"])
            ?? optionalString(item["strMediaMid"])
            ?? optionalString(item["mediaMid"])
            ?? optionalString(fileObject?["media_mid"])
        let duration = Int(int64Value(item["interval"]) ?? int64Value(item["duration"]) ?? 0)

        let singerObjects = (item["singer"] as? [[String: Any]]) ?? (item["songer"] as? [[String: Any]]) ?? []
        var singers = singerObjects.compactMap { optionalString($0["name"]) }
        if singers.isEmpty, let singerNames = item["singer"] as? [String] {
            singers = singerNames.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        if singers.isEmpty, let singer = optionalString(item["singer"]) {
            singers = [singer]
        }
        let artist = singers.isEmpty ? "未知歌手" : singers.joined(separator: " / ")
        let cover: String? = albumMID.map { "https://y.gtimg.cn/music/photo_new/T002R300x300M000\($0).jpg" }
        return QQMusicTrack(
            songID: songID,
            songMID: songMID,
            name: decodeHTMLEntities(name),
            artist: decodeHTMLEntities(artist),
            album: decodeHTMLEntities(album),
            albumMID: albumMID,
            mediaMID: mediaMID,
            durationSec: duration,
            coverURL: cover
        )
    }

    private static func parseJSONObject(_ data: Data) -> [String: Any]? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let stripped = text.replacingOccurrences(of: "while(1);", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = stripped.firstIndex(of: "{"), let end = stripped.lastIndex(of: "}"), start <= end else { return nil }
        let slice = String(stripped[start...end]).data(using: .utf8)
        return slice.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func parsePTUI(_ text: String) -> (code: String, url: String?, nickname: String)? {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close else { return nil }
        let inner = text[text.index(after: open)..<close]
        var parts: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false
        for ch in inner {
            if let q = quote {
                if escaping {
                    current.append(ch)
                    escaping = false
                } else if ch == "\\" {
                    escaping = true
                } else if ch == q {
                    parts.append(current)
                    current = ""
                    quote = nil
                } else {
                    current.append(ch)
                }
            } else if ch == "'" || ch == "\"" {
                quote = ch
                current = ""
            }
        }
        guard parts.count >= 5 else { return nil }
        let code = parts[0]
        let url = parts.dropFirst().first(where: { $0.hasPrefix("https://") || $0.hasPrefix("http://") })
        let nickname = parts.last ?? ""
        return (code, url, nickname)
    }

    private static func decodeBase64Text(_ encoded: String) -> String? {
        let cleaned = encoded.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func hash33(_ text: String) -> Int32 {
        var value: Int64 = 0
        for unit in text.utf16 {
            value = (value + (value << 5) + Int64(unit)) & 0x7fffffff
        }
        return Int32(value)
    }

    private static func hash5381(_ text: String) -> Int {
        var value: Int64 = 5381
        for unit in text.utf16 {
            value = (value + (value << 5) + Int64(unit)) & 0x7fffffff
        }
        return Int(value)
    }

    private static func formEncode(_ fields: [String: String]) -> String {
        fields.keys.sorted().map { key in
            "\(encodeURIComponent(key))=\(encodeURIComponent(fields[key] ?? ""))"
        }.joined(separator: "&")
    }

    private static func encodeURIComponent(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func normalizedUIN(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("o") { return String(value.dropFirst()) }
        return value
    }

    private static func hasUsableID(_ raw: String?) -> Bool {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !value.isEmpty && value != "0" && value != "o0"
    }

    private static func accountID(from map: [String: String]) -> String {
        for key in ["str_musicid", "qqmusic_uin", "uin", "wxuin", "pt2gguin"] {
            if let value = map[key], hasUsableID(value) { return value.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return "0"
    }

    private static func usableNickname(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.lowercased().contains("http") { return nil }
        return value
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
