import AscelerateCore
import Foundation
import Testing
@testable import ascelerate

/// Local media: which file a stuck item is, and what a download does to a folder that has files.
@Suite struct MediaFolderTests {
  @Test func aFileIsMatchedByNameFirst() {
    let set = ["home.png", "settings.png", "about.png"]
    #expect(matchingFile(forItemAt: 1, in: set, files: ["about.png", "home.png", "Settings.png"]) == 2)
    // The names `media download` saves.
    #expect(matchingFile(forItemAt: 2, in: set, files: ["01_home.png", "02_settings.png", "03_about.png"]) == 2)
    // A folder with another number of files still matches by name.
    #expect(matchingFile(forItemAt: 0, in: set, files: ["about.png", "home.png"]) == 1)
  }

  @Test func positionCountsOnlyWhenTheSetAndFolderHaveAsManyFiles() {
    let set = ["home.png", "settings.png"]
    #expect(matchingFile(forItemAt: 1, in: set, files: ["1.png", "2.png"]) == 1)
    #expect(matchingFile(forItemAt: 1, in: set, files: ["1.png", "2.png", "3.png"]) == nil)
    #expect(matchingFile(forItemAt: 1, in: set, files: ["1.png"]) == nil)
    // The file at that position is another item's.
    #expect(matchingFile(forItemAt: 1, in: set, files: ["about.png", "home.png"]) == nil)
    // Two items of one name are told apart by position.
    #expect(matchingFile(forItemAt: 1, in: ["a.png", "a.png"], files: ["01_a.png", "02_a.png"]) == 1)
    #expect(matchingFile(forItemAt: 5, in: set, files: ["1.png", "2.png"]) == nil)
  }

  private func folder(with files: [String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "ascelerate-tests-\(UUID().uuidString)")
    for file in files {
      let url = root.appending(path: file)
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("x".utf8).write(to: url)
    }
    return root
  }

  @Test func cleaningDeletesOnlyTheOtherFiles() throws {
    let root = try folder(with: [
      "en-US/APP_IPHONE_67/01_home.png", "en-US/APP_IPHONE_67/old.png", "de-DE/APP_IPHONE_67/01_home.png", "de-DE/.DS_Store", "notes.txt",
    ])
    let outside = try folder(with: ["kept.txt"])
    defer { for url in [root, outside] { try? FileManager.default.removeItem(at: url) } }
    try FileManager.default.createSymbolicLink(at: root.appending(path: "link"), withDestinationURL: outside)

    let target = MediaDownloadFolder(path: root.path(percentEncoded: false), planned: ["en-us/APP_IPHONE_67/01_home.png", "tr/APP_IPHONE_67/01_new.png"])
    #expect(target.replaced == ["en-US/APP_IPHONE_67/01_home.png"])
    #expect(target.others == ["de-DE/APP_IPHONE_67/01_home.png", "en-US/APP_IPHONE_67/old.png", "link", "notes.txt"])
    #expect(target.cleaningRefusal == nil)

    try target.removeOthers()
    #expect(try FileManager.default.subpathsOfDirectory(atPath: root.path(percentEncoded: false)).sorted()
      == ["en-US", "en-US/APP_IPHONE_67", "en-US/APP_IPHONE_67/01_home.png"])
    // A link goes, what it leads to stays.
    #expect(FileManager.default.fileExists(atPath: outside.appending(path: "kept.txt").path(percentEncoded: false)))
  }

  @Test func foldersThatHoldMoreThanMediaArentCleaned() throws {
    let repository = try folder(with: [".git/config", "a.png"])
    defer { try? FileManager.default.removeItem(at: repository) }
    #expect(MediaDownloadFolder(path: repository.path(percentEncoded: false), planned: []).cleaningRefusal != nil)
    // The current folder.
    let empty = MediaDownloadFolder(path: FileManager.default.currentDirectoryPath + "/no-such-folder/..", planned: [])
    #expect(empty.cleaningRefusal != nil)
  }

  @Test func aLinksSizeIsItsFiles() throws {
    let root = try folder(with: [])
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "video.m4v"), link = root.appending(path: "link.m4v")
    try Data(count: 5000).write(to: file)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(try MediaFile(path: link.path(percentEncoded: false)).fileSize == 5000)
  }
}
