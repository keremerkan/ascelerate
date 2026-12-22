import AscelerateCore
import Foundation
import Testing
@testable import ascelerate

/// What keeps a command from destroying more than it was asked to.
@Suite struct DestructiveCommandTests {
  /// A new empty folder for one test.
  func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "ascelerate-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  @Test func pruneManagesOnlyLocalesWithThePlatformsDisplayTypes() throws {
    let root = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    for path in [
      "en-US/APP_DESKTOP", "tr/APP_IPHONE_67", "tr/APP_DESKTOP", "de-DE/raw", "fr-FR/PRODUCT_PAGE_HEADER", "ja/APP_IPHONE_DUO",
    ] {
      try FileManager.default.createDirectory(at: root.appending(path: path), withIntermediateDirectories: true)
    }
    // A file named as a display type isn't a folder of it.
    try FileManager.default.createDirectory(at: root.appending(path: "it"), withIntermediateDirectories: true)
    try Data().write(to: root.appending(path: "it/APP_IPHONE_67"))

    let ios = localSetTypes(in: root.path(percentEncoded: false), platform: .ios)
    #expect(ios.keys.sorted() == ["tr"])
    #expect(ios["tr"]?.screenshots == ["APP_IPHONE_67"])
    #expect(ios["tr"]?.previews == ["IPHONE_67"])

    let mac = localSetTypes(in: root.path(percentEncoded: false), platform: .macOs)
    #expect(mac.keys.sorted() == ["en-us", "tr"])
    #expect(mac["tr"]?.screenshots == ["APP_DESKTOP"])
  }

  @Test func aKeyIsReplacedOnlyByTheNewOne() throws {
    typealias Create = CertsCommand.Create
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let old = folder.appending(path: "dist.pem").path(percentEncoded: false)
    let new = folder.appending(path: "new.pem").path(percentEncoded: false)
    try Data("old".utf8).write(to: URL(filePath: old))
    // Writing never replaces a file.
    #expect(throws: (any Error).self) { try Create.writePrivate(Data("new".utf8), to: old) }
    #expect(try String(contentsOfFile: old, encoding: .utf8) == "old")

    try Create.writePrivate(Data("new".utf8), to: new)
    #expect(Create.replaceKey(at: old, with: new) == old)
    #expect(try String(contentsOfFile: old, encoding: .utf8) == "new")
    #expect(!FileManager.default.fileExists(atPath: new))
    #expect(try FileManager.default.attributesOfItem(atPath: old)[.posixPermissions] as? Int == 0o600)

    // A key that can't be moved stays where it is.
    try Create.writePrivate(Data("newer".utf8), to: new)
    let missing = folder.appending(path: "missing/dist.pem").path(percentEncoded: false)
    #expect(Create.replaceKey(at: missing, with: new) == new)
    #expect(FileManager.default.fileExists(atPath: new))
  }
}
