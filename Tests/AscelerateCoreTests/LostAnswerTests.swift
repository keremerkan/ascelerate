import Foundation
import Synchronization
import Testing
@testable import ASCKit
@testable import AscelerateCore

/// Writes whose answer never came, names several resources have, and versions a list left out.
@Suite struct LostAnswerTests {
  private static func profile(_ id: String, _ name: String = "P") -> String {
    #"{"type": "profiles", "id": "\#(id)", "attributes": {"name": "\#(name)", "profileType": "IOS_APP_STORE", "profileState": "ACTIVE"}, "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": "B"}}}, "links": {"self": "x"}}"#
  }

  private static func list(_ items: [String]) -> String {
    #"{"data": [\#(items.joined(separator: ","))], "links": {"self": "x"}, "meta": {"paging": {"total": \#(items.count), "limit": 200}}}"#
  }

  private func reissue(_ server: FakeAppStoreConnect) async throws -> Profiles.Profile {
    let old = try await Profiles.find(name: "P", exact: true, client: server.client)
    return try await Profiles.reissue(old, certificateIDs: ["C"], client: server.client)
  }

  /// A server whose delete of the old profile drops the connection; `lookup` answers for it after.
  private func server(lookup: @escaping @Sendable () throws -> (status: Int, json: String)) -> FakeAppStoreConnect {
    FakeAppStoreConnect { method, path, _ in
      switch (method, path) {
        case ("GET", "/v1/profiles"): return (200, Self.list([Self.profile("old")]))
        case ("DELETE", "/v1/profiles/old"): throw URLError(.networkConnectionLost)
        case ("GET", "/v1/profiles/old"): return try lookup()
        case ("POST", "/v1/profiles"): return (201, #"{"data": \#(Self.profile("new")), "links": {"self": "x"}}"#)
        default: return (404, #"{"errors": []}"#)
      }
    }
  }

  @Test func aProfileDeletedWithoutAnAnswerIsRecreated() async throws {
    let server = server { (404, #"{"errors": []}"#) }
    #expect(try await reissue(server).id == "new")
    #expect(server.requests.contains("POST /v1/profiles"))
  }

  /// An older profile of the same name isn't the new one when the create's answer is lost.
  @Test func aLostCreateNeverAnswersWithAnOlderProfile() async throws {
    let deleted = Mutex(false)
    let server = FakeAppStoreConnect { method, path, _ in
      switch (method, path) {
        case ("GET", "/v1/profiles"):
          return (200, Self.list(deleted.withLock { $0 } ? [Self.profile("twin")] : [Self.profile("old"), Self.profile("twin")]))
        case ("DELETE", "/v1/profiles/old"):
          deleted.withLock { $0 = true }
          return (204, "")
        case ("POST", "/v1/profiles"): throw URLError(.networkConnectionLost)
        default: return (404, #"{"errors": []}"#)
      }
    }
    let old = try #require(try await Profiles.list(client: server.client).first { $0.id == "old" })
    let error = await #expect(throws: Profiles.ReissueError.self) {
      try await Profiles.reissue(old, certificateIDs: ["C"], client: server.client)
    }
    guard case .createFailed? = error else { Issue.record("\(String(describing: error))"); return }
  }

  @Test func aProfileStillThereIsntRecreated() async throws {
    let server = server { (200, #"{"data": \#(Self.profile("old")), "links": {"self": "x"}}"#) }
    let error = await #expect(throws: Profiles.ReissueError.self) { try await reissue(server) }
    guard case .deleteFailed? = error else { Issue.record("\(String(describing: error))"); return }
    #expect(!server.requests.contains("POST /v1/profiles"))
  }

  @Test func aNameSeveralProfilesHaveIsRefusedForWrites() async throws {
    let server = FakeAppStoreConnect { _, _, _ in (200, Self.list([Self.profile("1"), Self.profile("2"), Self.profile("3", "P2")])) }
    let error = await #expect(throws: Profiles.LookupError.self) {
      try await Profiles.find(name: "P", exact: true, client: server.client)
    }
    guard case .ambiguous(_, let profiles)? = error else { Issue.record("\(String(describing: error))"); return }
    #expect(profiles.map(\.id) == ["1", "2"])
    // Reading one still works.
    #expect(try await Profiles.find(name: "P", client: server.client).id == "1")
  }

  @Test func versionsTheListLeftOutAreReadPerItem() async throws {
    let included = ["a1": GameCenter.Version(id: "a1", version: 1, state: "LIVE")]
    var read: [String] = []
    let versions = try await GameCenter.versions(
      included: included, of: [("a", ["a1"]), ("b", ["b1", "b2"]), ("c", [])]
    ) { id in
      read.append(id)
      return [.init(id: "b1", version: 1, state: "LIVE"), .init(id: "b2", version: 2, state: "IN_REVIEW")]
    }
    #expect(read == ["b"])
    #expect(versions.keys.sorted() == ["a1", "b1", "b2"])
  }

  @Test func anM4vIsUploadedAsVideo() {
    #expect(mediaMimeType(for: "clip.M4V") == "video/x-m4v")
  }
}
