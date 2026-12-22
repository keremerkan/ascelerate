import Foundation
import HTTPTypes
import OpenAPIRuntime
@testable import ASCKit

/// Answers requests from a script instead of App Store Connect, and records them.
final class FakeAppStoreConnect: ClientTransport, @unchecked Sendable {
  typealias Answer = @Sendable (_ method: String, _ path: String, _ count: Int) throws -> (status: Int, json: String)

  private let lock = NSLock()
  private var sent: [String] = []
  private let answer: Answer

  /// `answer`: the method, the path without its query, and how often this pair was sent before.
  init(_ answer: @escaping Answer) { self.answer = answer }

  /// Every request as "METHOD /path".
  var requests: [String] { lock.withLock { sent } }

  var client: ASCClient {
    Client(serverURL: URL(string: "https://api.example.com")!, transport: self, middlewares: [ErrorMiddleware()])
  }

  func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
    let path = String((request.path ?? "").prefix { $0 != "?" })
    let line = "\(request.method.rawValue) \(path)"
    let count = lock.withLock {
      defer { sent.append(line) }
      return sent.count { $0 == line }
    }
    let (status, json) = try answer(request.method.rawValue, path, count)
    var response = HTTPResponse(status: .init(code: status))
    response.headerFields[.contentType] = "application/json"
    return (response, status == 204 ? nil : HTTPBody(json))
  }
}
