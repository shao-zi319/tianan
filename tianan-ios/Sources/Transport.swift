import Foundation

// All mutable request state and URLSession callbacks run on the main queue.
final class Transport: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let origin: URL?
    var reply: ((Int, Int, String) -> Void)?
    private var calls = [Int: Call]()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private struct Call {
        let id: Int
        let task: URLSessionDataTask
        let ai: Bool
        let binary: Bool
        var data = Data()
    }

    override init() {
        let setting = Bundle.main.object(forInfoDictionaryKey: "TiananOrigin") as? String ?? ""
        if let url = URL(string: setting), url.scheme == "https", url.host != nil,
           url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
           url.path.isEmpty || url.path == "/" {
            origin = url
        } else { origin = nil }
        super.init()
    }

    func stop() {
        reply = nil
        calls.removeAll()
        session.invalidateAndCancel()
    }

    func cancel(_ id: Int) {
        if let call = calls.values.first(where: { $0.id == id && $0.ai }) {
            call.task.cancel()
        }
    }

    private func multipart(_ body: String, _ boundary: String) -> Data? {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: Data(body.utf8)),
              let encoded = fields["content"], let image = Data(base64Encoded: encoded),
              image.count <= 2 * 1024 * 1024 else { return nil }
        var data = Data()
        for key in ["parent", "code"] {
            guard let value = fields[key], value.range(of: "^[CP0-9-]{0,32}$", options: .regularExpression) != nil else { return nil }
            data.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8))
        }
        data.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"image\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
        data.append(image)
        data.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return data
    }

    func send(_ message: [String: Any]) {
        guard let id = message["id"] as? Int else { return }
        guard let path = message["path"] as? String, let token = message["key"] as? String,
              let body = message["body"] as? String, let ai = message["ai"] as? Bool,
              !token.contains("\n"), !token.contains("\r") else { reply?(id, 0, ""); return }
        let url: URL
        if ai {
            guard let endpoint = URL(string: path), endpoint.scheme == "https", endpoint.host != nil,
                  endpoint.user == nil, endpoint.password == nil, endpoint.query == nil,
                  endpoint.fragment == nil else { reply?(id, 0, ""); return }
            url = endpoint
        } else {
            guard let origin = origin else { reply?(id, -2, ""); return }
            guard path.range(of: "^(catalog|(banks|account|admin)/[a-z]+(/[a-z]+)?)$", options: .regularExpression) != nil,
                  let endpoint = URL(string: "/api/" + path, relativeTo: origin)?.absoluteURL
            else { reply?(id, 0, ""); return }
            url = endpoint
        }
        let binary = !ai && ["banks/image", "admin/image/read"].contains(path)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: ai ? 60 : 15)
        req.httpMethod = "POST"
        if !ai { req.setValue("1", forHTTPHeaderField: "X-Tianan-Images") }
        if !token.isEmpty { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        req.setValue(binary ? "image/*, application/json" : "application/json", forHTTPHeaderField: "Accept")
        if !ai && path == "admin/image/upload" {
            let boundary = "Tianan-" + UUID().uuidString
            guard let data = multipart(body, boundary) else { reply?(id, 0, ""); return }
            req.httpBody = data
            req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        } else {
            req.httpBody = Data(body.utf8)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let task = session.dataTask(with: req)
        calls[task.taskIdentifier] = Call(id: id, task: task, ai: ai, binary: binary)
        task.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let key = dataTask.taskIdentifier
        guard let call = calls[key] else { return }
        guard call.data.count + data.count <= (call.ai ? 262144 : 8388608) else {
            calls.removeValue(forKey: key)
            dataTask.cancel()
            reply?(call.id, 0, "")
            return
        }
        calls[key]?.data.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let call = calls.removeValue(forKey: task.taskIdentifier) else { return }
        guard error == nil, let response = task.response as? HTTPURLResponse else {
            let code = (error as? URLError)?.code.rawValue ?? 0
            reply?(call.id, (-1206 ... -1200).contains(code) ? -1 : 0, "")
            return
        }
        if call.binary && response.statusCode == 200 {
            let bytes = call.data.base64EncodedString()
            reply?(call.id, 200, "{\"code\":0,\"message\":\"ok\",\"data\":{\"bytes\":\"\(bytes)\"}}")
        } else {
            reply?(call.id, response.statusCode, String(decoding: call.data, as: UTF8.self))
        }
    }
}
