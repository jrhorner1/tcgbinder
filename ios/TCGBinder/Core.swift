// TCG Binder's Rust core (crates/ffi), opened in this process: the same JSON API the
// desktop and web apps use (docs/web-api.md), answered without a network.

import Foundation
import TCGBinderCore

/// An API answer that wasn't a success: its status and the server's message.
struct APIError: LocalizedError {
  let status: Int
  let message: String
  var errorDescription: String? { message }
}

/// The open core. Requests run on a background queue, several at once; opening and
/// closing wait for them.
final class Core: @unchecked Sendable {
  private var handle: OpaquePointer?
  private var openError: String?
  private let queue = DispatchQueue(label: "tcgbinder.core", qos: .userInitiated, attributes: .concurrent)

  /// The app's local folder (settings, log, caches; the data folder unless another was
  /// chosen). The same folder the earlier iPhone app used, so its data carries over.
  static var localFolder: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.jrhorner1.tcgbinder", isDirectory: true)
  }

  /// Where exports are saved: Documents, which the Files app shows.
  static var exportFolder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

  /// Opens the core (closing it first if open). Returns why it failed, or nil.
  func open() async -> String? {
    await withCheckedContinuation { done in
      queue.async(flags: .barrier) {
        if let h = self.handle { tcgb_close(h); self.handle = nil }
        var error: UnsafeMutablePointer<CChar>?
        let h = Core.localFolder.path.withCString { local in
          Core.exportFolder.path.withCString { exports in tcgb_open(local, exports, &error) }
        }
        self.handle = h
        self.openError = error.map { String(cString: $0) }
        if let e = error { tcgb_string_free(e) }
        done.resume(returning: self.openError)
      }
    }
  }

  /// Sends one request and returns the answer's body; an error status throws.
  func request(_ method: String, _ path: String, body: Data? = nil) async throws -> Data {
    try await withCheckedThrowingContinuation { done in
      queue.async {
        guard let h = self.handle else {
          done.resume(throwing: APIError(status: 0, message: self.openError ?? "TCG Binder isn't open."))
          return
        }
        let r: TCGBResponse
        if let body, !body.isEmpty {
          r = body.withUnsafeBytes { raw in tcgb_request(h, method, path, raw.bindMemory(to: UInt8.self).baseAddress, body.count) }
        } else {
          r = tcgb_request(h, method, path, nil, 0)
        }
        let data = r.body.map { Data(bytes: $0, count: r.body_len) } ?? Data()
        let status = Int(r.status)
        tcgb_response_free(r)
        if status >= 400 {
          let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? String(decoding: data, as: UTF8.self)
          done.resume(throwing: APIError(status: status, message: message))
        } else {
          done.resume(returning: data)
        }
      }
    }
  }

  /// GETs `path` and decodes the answer.
  func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T {
    try decode(T.self, try await request("GET", path))
  }

  /// Sends `body` as JSON and decodes the answer.
  @discardableResult
  func send<T: Decodable>(_ method: String, _ path: String, _ body: some Encodable, as: T.Type = AnyJSON.self) async throws -> T {
    let data = try await request(method, path, body: try JSONEncoder().encode(body))
    return try decode(T.self, data)
  }

  /// Decodes an answer; a mismatch names the field (a model out of step with the API).
  private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
    do { return try JSONDecoder().decode(T.self, from: data) } catch let e as DecodingError {
      let detail: String
      switch e {
      case .keyNotFound(let k, let c): detail = "no \(k.stringValue) at \(c.codingPath.map(\.stringValue).joined(separator: "."))"
      case .typeMismatch(let t, let c), .valueNotFound(let t, let c): detail = "\(c.codingPath.map(\.stringValue).joined(separator: ".")) isn't \(t)"
      case .dataCorrupted(let c): detail = c.debugDescription
      @unknown default: detail = "\(e)"
      }
      throw APIError(status: 0, message: "Couldn't read the answer (\(T.self): \(detail)).")
    }
  }
}

/// An answer whose contents aren't needed.
struct AnyJSON: Decodable {}

/// Escapes a query value.
func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#?"))) ?? s }
