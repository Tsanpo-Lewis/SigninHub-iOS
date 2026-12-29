import SafariServices
import UIKit
import WebKit
import Security
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = HubController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

struct Account: Codable {
    var id: String
    var provider: String
    var name: String
    var endpoint: String
    var strategy: String?
    var body: String
    var successPath: String
    var successValue: String
    var pointsPath: String
    var hasToken: Bool
}
struct Record: Codable {
    var id: String
    var accountId: String
    var provider: String
    var name: String
    var day: String
    var timestamp: Double
    var status: String
    var points: Int?
    var message: String
}

enum HubError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}
final class Vault {
    private let service = "com.lumenarc.signinhub.ios.account"
    private func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: id]
    }
    func get(_ id: String) throws -> String? {
        var q = query(id); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) else { throw HubError.invalid("无法读取钥匙串，请解锁设备后重试。") }
        return value
    }
    func set(_ value: String, id: String) throws {
        let data = Data(value.utf8)
        var q = query(id)
        let update = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw HubError.invalid("钥匙串写入失败。") }
        } else if update != errSecSuccess { throw HubError.invalid("钥匙串更新失败。") }
    }
    func delete(_ id: String) throws {
        let result = SecItemDelete(query(id) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw HubError.invalid("钥匙串清理失败。") }
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

@MainActor
final class HubController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply, WKURLSchemeHandler {
    let vault = Vault()
    let defaults = UserDefaults.standard
    var accounts: [Account] = []
    var records: [Record] = []
    var running = Set<String>()
    var web: WKWebView!
    let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    let providers: [[String: String]] = [
        ["id":"workbuddy","name":"WorkBuddy","url":"https://www.codebuddy.cn/"],
        ["id":"workbuddy_global","name":"WorkBuddy 国际版","url":"https://www.workbuddy.ai/"],
        ["id":"traesolo","name":"Trae Solo","url":"https://www.trae.cn/"],
        ["id":"qoder","name":"Qoder","url":"https://qoder.com/"],
        ["id":"minimax","name":"MiniMax","url":"https://agent.minimax.cn/"],
        ["id":"huawei","name":"华为码道","url":"https://codearts.huaweicloud.com/"],
        ["id":"doubao","name":"豆包","url":"https://www.doubao.com/"],
        ["id":"doubaowork","name":"豆包工作（电脑端手动）","url":"https://www.doubao.com/pc/agent-explore"],
        ["id":"zhipu","name":"智谱清言","url":"https://chatglm.cn/"]
    ]
    override func viewDidLoad() {
        super.viewDidLoad()
        accounts = decode([Account].self, key: "accounts") ?? []
        records = decode([Record].self, key: "records") ?? []
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(self, forURLScheme: "signhub")
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "hub")
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1)
        web.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = web.backgroundColor
        view.addSubview(web)
        NSLayoutConstraint.activate([web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), web.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor), web.leadingAnchor.constraint(equalTo: view.leadingAnchor), web.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        web.load(URLRequest(url: URL(string: "signhub://local/index.html")!))
    }
    func decode<T: Decodable>(_ t: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(t, from: data)
    }
    func persist() throws {
        defaults.set(try JSONEncoder().encode(accounts), forKey: "accounts")
        defaults.set(try JSONEncoder().encode(records), forKey: "records")
    }
    func json<T: Encodable>(_ value: T) throws -> Any { try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) }
    func state() throws -> [String: Any] {
        ["providers": providers, "accounts": try json(accounts), "records": try json(records), "today": dateFormatter.string(from: Date()), "reminder": defaults.string(forKey:"reminder") ?? "", "theme": defaults.string(forKey:"theme") ?? "dark"]
    }
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, url.host == "local", let root = Bundle.main.url(forResource: "Web", withExtension: nil), !url.pathComponents.contains("..") else { urlSchemeTask.didFailWithError(HubError.invalid("invalid asset")); return }
        let path = url.path == "/" ? "/index.html" : url.path
        let file = root.appendingPathComponent(String(path.dropFirst())).standardizedFileURL
        guard file.path.hasPrefix(root.standardizedFileURL.path + "/"), let data = try? Data(contentsOf: file) else { urlSchemeTask.didFailWithError(HubError.invalid("asset missing")); return }
        let types = ["html":"text/html","css":"text/css","js":"application/javascript","png":"image/png"]
        let response = URLResponse(url: url, mimeType: types[file.pathExtension] ?? "application/octet-stream", expectedContentLength: data.count, textEncodingName: ["html","css","js"].contains(file.pathExtension) ? "utf-8" : nil)
        urlSchemeTask.didReceive(response); urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
    }
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        decisionHandler(url?.scheme == "signhub" && url?.host == "local" ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard frame.isMainFrame, frame.request.url?.scheme == "signhub", frame.request.url?.host == "local", presentedViewController == nil else { completionHandler(false); return }
        let alert = UIAlertController(title: "确认操作", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确认", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.scheme == "signhub", message.frameInfo.request.url?.host == "local", let args = message.body as? [String:Any], let action = args["action"] as? String else { replyHandler(nil,"请求来源无效"); return }
        Task { @MainActor in
            do { replyHandler(try await self.handle(action,args), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }
    func string(_ a: [String:Any], _ k: String) -> String { (a[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    func account(_ id: String) throws -> Account {
        guard let a = accounts.first(where: {$0.id == id}) else { throw HubError.invalid("账号不存在。") }; return a
    }
    func httpsURL(_ value: String) throws -> URL {
        guard let u = URLComponents(string: value), u.scheme?.lowercased() == "https", u.host != nil, u.user == nil, u.password == nil, u.fragment == nil, let url = u.url else {
            throw HubError.invalid("请输入有效的 HTTPS 官方接口地址（不含账号密码）。")
        }
        return url
    }
        var workBuddyLoginActive = false
    func wbJSON(_ request: URLRequest, _ session: URLSession) async throws -> [String:Any] { do { let (data, response) = try await session.data(for: request); guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count < 1_000_000, let doc = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { throw HubError.invalid("WorkBuddy 响应无效") }; return doc } catch { throw HubError.invalid("WorkBuddy 网络请求或响应失败。") } }
    func loginWorkBuddy(_ id: String) async throws {
        let a = try account(id)
        guard a.strategy == "workbuddy", ["workbuddy", "workbuddy_global"].contains(a.provider), !running.contains(id), !workBuddyLoginActive, presentedViewController == nil else { throw HubError.invalid("请先保存 WorkBuddy 账号，并结束当前操作。") }
        workBuddyLoginActive = true
        defer { workBuddyLoginActive = false }
        let base = a.provider == "workbuddy_global" ? "https://www.workbuddy.ai" : "https://www.codebuddy.cn"
        let platform = a.provider == "workbuddy_global" ? "workbuddy-ai" : "workbuddy"
        let config = URLSessionConfiguration.ephemeral; config.httpCookieStorage = nil; config.urlCache = nil; config.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: base + "/v2/plugin/auth/state?platform=" + platform)!); request.httpMethod = "POST"; request.httpBody = Data("{}".utf8); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let start = try await wbJSON(request, session)
        guard workBuddyLoginActive, String(describing: start["code"] ?? "") == "0", let payload = start["data"] as? [String:Any], let state = payload["state"] as? String, !state.isEmpty, state.count < 2048 else { throw HubError.invalid("无法开始 WorkBuddy 授权。") }
        var fallback = URLComponents(string: base + "/login")!; fallback.queryItems = [URLQueryItem(name: "platform", value: platform), URLQueryItem(name: "state", value: state)]
        let address = (payload["authUrl"] as? String) ?? (payload["auth_url"] as? String) ?? (payload["url"] as? String) ?? fallback.url!.absoluteString
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https", parts.host?.lowercased() == URL(string: base)?.host, parts.user == nil, parts.password == nil, parts.fragment == nil, parts.queryItems?.first(where: { $0.name == "state" })?.value == state, let authURL = parts.url else { throw HubError.invalid("授权地址无效。") }
        let safari = SFSafariViewController(url: authURL); safari.delegate = self; present(safari, animated: true)
        defer { if presentedViewController === safari { safari.dismiss(animated: true) } }
        let deadline = Date().addingTimeInterval(180)
        while workBuddyLoginActive && Date() < deadline {
            try await Task.sleep(nanoseconds: 2_000_000_000)
            guard workBuddyLoginActive else { throw HubError.invalid("已取消授权。") }
            var poll = URLComponents(string: base + "/v2/plugin/auth/token")!; poll.queryItems = [URLQueryItem(name: "state", value: state)]
            let result = try await wbJSON(URLRequest(url: poll.url!), session)
            guard workBuddyLoginActive else { throw HubError.invalid("已取消授权。") }
            let code = String(describing: result["code"] ?? "")
            if code == "11217" { continue }
            guard code == "0" else { throw HubError.invalid("WorkBuddy 授权失败，请重新登录。") }
            guard let tokenData = result["data"] as? [String:Any], let token = (tokenData["accessToken"] as? String) ?? (tokenData["access_token"] as? String), !token.isEmpty else { continue }
            guard token.count < 16000, !token.contains("\r"), !token.contains("\n"), let index = accounts.firstIndex(where: { $0.id == id && $0.provider == a.provider && $0.strategy == "workbuddy" }) else { throw HubError.invalid("账号或授权凭证无效。") }
            try vault.set(token, id: id); accounts[index].hasToken = true; try persist()
            return
        }
        throw HubError.invalid(workBuddyLoginActive ? "授权超时，请重试。" : "已取消授权。")
    }
    
    func handle(_ action: String, _ p: [String:Any]) async throws -> Any {
        switch action {
        case "workbuddyLogin": try await loginWorkBuddy(string(p,"id")); return try state()
        case "state": return try state()
        case "save":
            let id = string(p,"id").isEmpty ? UUID().uuidString : string(p,"id")
            let provider = string(p,"provider"), name = string(p,"name"), strategy = string(p,"strategy"), body = string(p,"body"), successPath = string(p,"successPath"), successValue = string(p,"successValue"), pointsPath = string(p,"pointsPath")
            guard providers.contains(where: {$0["id"] == provider}), !name.isEmpty, name.count <= 80, ["manual","workbuddy","custom"].contains(strategy) else { throw HubError.invalid("请选择平台、模式并填写昵称。") }
            if strategy == "workbuddy" && !["workbuddy","workbuddy_global"].contains(provider) { throw HubError.invalid("WorkBuddy 适配器只支持对应平台。") }
            let endpoint = strategy == "workbuddy" ? (provider == "workbuddy_global" ? "https://www.workbuddy.ai" : "https://www.codebuddy.cn") : strategy == "custom" ? string(p,"endpoint") : ""
            if strategy == "custom" {
                _ = try httpsURL(endpoint)
                guard !successPath.isEmpty, !successValue.isEmpty else { throw HubError.invalid("自动接口必须配置明确的成功条件。") }
                guard body.count <= 8192, (try? JSONSerialization.jsonObject(with: Data(body.utf8))) is [String:Any] else { throw HubError.invalid("请求正文必须是 JSON 对象。") }
            }
            if running.contains(id) { throw HubError.invalid("该账号正在执行，稍后再编辑。") }
            let token = string(p,"token")
            guard token.count < 16000, !token.contains("\r"), !token.contains("\n") else { throw HubError.invalid("凭据格式无效。") }
            let old = accounts.first(where: {$0.id == id})
            if old != nil && (old?.endpoint != endpoint || old?.strategy != strategy) { try vault.delete(id) }
            if p["clearToken"] as? Bool == true { try vault.delete(id) }
            if !token.isEmpty {
                guard !endpoint.isEmpty else { throw HubError.invalid("请先提供授权 API 地址。") }
                try vault.set(token,id:id)
            }
            let a = Account(id:id,provider:provider,name:name,endpoint:endpoint,strategy:strategy,body:body,successPath:successPath,successValue:successValue,pointsPath:pointsPath,hasToken:try vault.get(id) != nil)
            if let index = accounts.firstIndex(where: {$0.id == id}) { accounts[index] = a } else { accounts.append(a) }
            try persist(); return try state()
        case "delete":
            let id = string(p,"id")
            guard !running.contains(id) else { throw HubError.invalid("账号正在执行。") }
            _ = try account(id); try vault.delete(id); accounts.removeAll {$0.id == id}; try persist(); return try state()
        case "open":
            guard let raw = providers.first(where: {$0["id"] == string(p,"provider")})?["url"], let url = URL(string:raw) else { throw HubError.invalid("平台不存在。") }
            await UIApplication.shared.open(url); return ["ok":true]
        case "manual":
            let a = try account(string(p,"id"))
            if done(a.id) { throw HubError.invalid("该账号今天已经登记。") }
            guard p["confirmed"] as? Bool == true else { throw HubError.invalid("需确认已在官方平台完成签到。") }
            add(a,status:"manual",points:nil,message:"用户手动确认，未通过接口验证。"); try persist(); return try state()
        case "run":
            let a = try account(string(p,"id")); try await run(a); return try state()
        case "runAll":
            for a in accounts where !a.endpoint.isEmpty && !done(a.id) {
                do { try await run(a) } catch { /* run records network failures; continue with the next account */ }
            }
            return try state()
        case "theme":
            let theme = string(p,"theme"); defaults.set(["light","dark","mint"].contains(theme) ? theme : "dark",forKey:"theme"); return try state()
        case "reminder":
            let time = string(p,"time")
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["daily-signinhub"])
            if !time.isEmpty {
                let parts = time.split(separator:":").compactMap {Int($0)}
                guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { throw HubError.invalid("提醒时间无效。") }
                guard try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) else { throw HubError.invalid("通知权限未开启。") }
                let content = UNMutableNotificationContent(); content.title = "签到中心"; content.body = "打开应用检查今日签到任务。"; content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching:DateComponents(hour:parts[0], minute:parts[1]), repeats:true)
                try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"daily-signinhub", content:content, trigger:trigger))
            }
            defaults.set(time,forKey:"reminder"); return try state()
        default: throw HubError.invalid("未知操作。")
        }
    }
    func done(_ id: String) -> Bool {
        records.contains {$0.accountId == id && $0.day == dateFormatter.string(from:Date()) && ["success","manual"].contains($0.status)}
    }
    func add(_ a: Account, status: String, points: Int?, message: String) {
        records.insert(Record(id:UUID().uuidString,accountId:a.id,provider:a.provider,name:a.name,day:dateFormatter.string(from:Date()),timestamp:Date().timeIntervalSince1970,status:status,points:points,message:message),at:0)
        if records.count > 10000 { records = Array(records.prefix(10000)) }
    }
    func extract(_ original: Any, path: String) -> Any? {
        var cursor: Any? = original
        for key in path.split(separator:".") {
            if let dict = cursor as? [String:Any] { cursor = dict[String(key)] }
            else if let list = cursor as? [Any], let index = Int(key), list.indices.contains(index) { cursor = list[index] }
            else { return nil }
        }
        return cursor
    }
    func match(_ value: Any?, _ expected: String) -> Bool {
        guard let value else { return false }
        if let a = value as? String { return a == expected }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return (n.boolValue ? "true" : "false") == expected }
            return n.stringValue == expected
        }
        return false
    }
    // From upstream WorkBuddy status/claim contract. No desktop UA, device
    // token, spoofed identity or eligibility bypass. Reject unsupported tokens.
    func workBuddyRequest(_ a: Account, path: String) async throws -> [String: Any] {
        guard let token = try vault.get(a.id), !token.isEmpty else { throw HubError.invalid("需要用户持有且允许用于此接口的 Bearer Token。") }
        guard let host = ["workbuddy":"https://www.codebuddy.cn","workbuddy_global":"https://www.workbuddy.ai"][a.provider], a.endpoint == host else { throw HubError.invalid("平台地址不匹配。") }
        var request = URLRequest(url:try httpsURL(host + path))
        request.httpMethod = "POST"; request.httpBody = Data("{}".utf8); request.timeoutInterval = 25
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let config = URLSessionConfiguration.ephemeral; config.httpCookieStorage = nil; config.urlCache = nil; config.timeoutIntervalForResource = 30
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.finishTasksAndInvalidate() }
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count < 1_000_000 else { throw HubError.invalid("平台拒绝或网络错误，请使用官方页面。") }
        guard let doc = try JSONSerialization.jsonObject(with:data) as? [String:Any], match(doc["code"],"0"), let payload = doc["data"] as? [String:Any] else { throw HubError.invalid("平台未授权、无活动或接口不兼容；没有执行绕过。") }
        return payload
    }
    func runWorkBuddy(_ a: Account) async throws {
        let statusPath = "/v2/billing/meter/checkin-activity-status"
        let initial = try await workBuddyRequest(a,path:statusPath)
        if match(initial["today_checked_in"],"true") {
            add(a,status:"success",points:nil,message:"官方接口确认今日已签到，不重复领取。")
            return
        }
        guard match(initial["active"],"true"), match(initial["today_checked_in"],"false") else { throw HubError.invalid("未确认活动开启或签到资格，未发送领取请求。") }
        let claim = try await workBuddyRequest(a,path:"/v2/billing/meter/daily-checkin")
        let final = try await workBuddyRequest(a,path:statusPath)
        guard match(final["today_checked_in"],"true") else { throw HubError.invalid("领取后未确认已签到，请到官方页面检查。") }
        add(a,status:"success",points:claim["credit"] as? Int,message:"领取结果与签到状态均已确认。")
    }
    func run(_ a: Account) async throws {
        if done(a.id) { throw HubError.invalid("今天已登记，不重复提交。") }
        guard !running.contains(a.id), !a.endpoint.isEmpty else { throw HubError.invalid("未配置有授权的自动接口，或正在执行。") }
        running.insert(a.id); defer { running.remove(a.id) }
        do {
            if a.strategy == "workbuddy" {
                try await runWorkBuddy(a)
                try persist()
                return
            }
            let url = try httpsURL(a.endpoint)
            var request = URLRequest(url:url); request.httpMethod = "POST"; request.timeoutInterval = 25
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.setValue("application/json",forHTTPHeaderField:"Accept")
            if let token = try vault.get(a.id) { request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization") }
            request.httpBody = Data(a.body.utf8)
            let conf = URLSessionConfiguration.ephemeral; conf.httpCookieStorage = nil; conf.urlCache = nil; conf.timeoutIntervalForRequest = 25; conf.timeoutIntervalForResource = 30
            let session = URLSession(configuration:conf,delegate:NoRedirect(),delegateQueue:nil)
            defer { session.finishTasksAndInvalidate() }
            let (data,response) = try await session.data(for:request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count < 1_000_000 else { throw HubError.invalid("接口返回非成功 HTTP 状态或超出响应限制。") }
            let object = try JSONSerialization.jsonObject(with:data)
            guard match(extract(object,path:a.successPath),a.successValue) else { throw HubError.invalid("服务返回未满足配置的成功条件，不计为签到成功。") }
            let p = a.pointsPath.isEmpty ? nil : extract(object,path:a.pointsPath) as? Int
            add(a,status:"success",points:p,message:"接口响应满足用户配置的成功条件。"); try persist()
        } catch {
            // Never persist remote error bodies, tokens, or request URLs.
            let msg = (error as? HubError)?.localizedDescription ?? "请求失败或响应格式无效。"
            add(a,status:"fail",points:nil,message:msg); try persist()
            throw HubError.invalid(msg)
        }
    }
}
extension HubController: @MainActor SFSafariViewControllerDelegate { func safariViewControllerDidFinish(_ controller: SFSafariViewController) { workBuddyLoginActive = false } }

