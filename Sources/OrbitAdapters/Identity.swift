import Foundation
import OrbitCore

/// 仅用本地声明标识配置，不把未验证的 JWT 当成登录成功证明。
package enum Identity {
    package static func email(_ jwt: String?) -> String? {
        guard let jwt else { return nil }
        let parts = jwt.components(separatedBy: ".")
        guard parts.count == 3 else { return nil }
        var text = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let bytes = Data(base64Encoded: text),
            let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]
        else { return nil }
        return object["email"] as? String
    }
    package static func agy(_ raw: Data) throws -> String {
        let prefix = "go-keyring-base64:"
        var data = raw
        if let value = String(data: raw, encoding: .utf8), value.hasPrefix(prefix),
            let inner = Data(base64Encoded: String(value.dropFirst(prefix.count)))
        {
            data = inner
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let email = (object["id_token_email"] as? String) ?? email(object["id_token"] as? String),
            Account.validEmail(email),
            let token = object["token"] as? [String: Any], let refresh = token["refresh_token"] as? String,
            !refresh.isEmpty
        else { throw HubError("无法识别反重力登录。请先用官方客户端登录个人账号。") }
        return email.lowercased()
    }
}
