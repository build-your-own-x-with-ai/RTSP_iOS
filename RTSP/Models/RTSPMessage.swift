import Foundation

struct RTSPRequest {
    let method: String
    let url: String
    let headers: [String: String]
    let cseq: Int

    func formatted() -> String {
        var lines = ["\(method) \(url) RTSP/1.0"]
        lines.append("CSeq: \(cseq)")
        for (key, value) in headers {
            lines.append("\(key): \(value)")
        }
        lines.append("")
        lines.append("")
        return lines.joined(separator: "\r\n")
    }
}

struct RTSPResponse {
    let statusCode: Int
    let statusText: String
    let headers: [String: String]
    let body: String?
    let cseq: Int

    var isSuccess: Bool {
        return statusCode >= 200 && statusCode < 300
    }

    func header(_ key: String) -> String? {
        return headers[key.lowercased()]
    }
}
