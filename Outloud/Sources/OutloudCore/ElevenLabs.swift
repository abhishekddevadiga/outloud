import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ElevenLabs batch speech-to-text: POST /v1/speech-to-text (multipart/form-data).
public enum ElevenLabs {
    static let service = "ElevenLabs"
    public static let host = URL(string: "https://api.elevenlabs.io")!

    static func request(clip: AudioClip, modelID: String, language: String, apiKey: String, boundary: String = newBoundary()) -> URLRequest {
        var request = URLRequest(url: host.appendingPathComponent("v1/speech-to-text"))
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        var fields = [
            ("model_id", modelID),
            ("timestamps_granularity", "none"),
            ("diarize", "false"),
            // Otherwise "(laughter)" and the like would be typed into the user's document.
            ("tag_audio_events", "false"),
            // Keep the "um"s: the raw version has to be raw. The cleanup step removes them.
            ("no_verbatim", "false"),
        ]
        if !language.isEmpty { fields.append(("language_code", language)) }
        request.setMultipartBody(clip: clip, boundary: boundary, fields: fields)
        return request
    }

    static func parse(_ data: Data, status: Int) throws -> String {
        guard (200..<300).contains(status) else {
            // 401 also covers keys that lack a permission, so only blame the key itself when told to.
            if status == 401, String(decoding: data, as: UTF8.self).contains("invalid_api_key") {
                throw ServiceError.badKey(service: service)
            }
            throw ServiceError.http(service: service, status: status, message: errorMessage(data))
        }
        struct Response: Decodable { let text: String }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw ServiceError.badResponse(service: service, message: "unexpected response")
        }
        return response.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Errors arrive as {"detail": {"message": …}}, {"detail": "…"} or {"detail": [{"msg": …}]}.
    private static func errorMessage(_ data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let detail = json["detail"] as? [String: Any] { return detail["message"] as? String ?? "" }
        if let detail = json["detail"] as? [[String: Any]] { return detail.first?["msg"] as? String ?? "" }
        return json["detail"] as? String ?? ""
    }
}
