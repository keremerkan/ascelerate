import ArgumentParser
import AscelerateCore
import Foundation

/// The folder `apps media download` saves into, when it already holds files: which of them the
/// download replaces, and which others are there.
struct MediaDownloadFolder {
  let path: String
  /// Files the download saves over, relative to the folder.
  let replaced: [String]
  /// The folder's other files. A merge leaves them, and `media upload --replace` would send them.
  let others: [String]

  /// `planned`: the paths the download saves, relative to the folder.
  init(path: String, planned: [String]) {
    // As the file system matches names: without case, accents composed.
    func key(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }
    let plannedKeys = Set(planned.map(key))
    let found = Self.contents(of: path).files.sorted()
    self.path = path
    replaced = found.filter { plannedKeys.contains(key($0)) }
    // A linked folder counts as one file, and stays when the download goes through it.
    others = found.filter { file in
      !plannedKeys.contains(key(file)) && !plannedKeys.contains { $0.hasPrefix(key(file) + "/") }
    }
  }

  /// Everything in the folder, relative to it: files (links included, not followed; not Finder's
  /// .DS_Store) and folders.
  private static func contents(of path: String) -> (files: [String], folders: [String], finderFiles: [String]) {
    var (files, folders, finderFiles): ([String], [String], [String]) = ([], [], [])
    let enumerator = FileManager.default.enumerator(atPath: path)
    while let name = enumerator?.nextObject() as? String {
      if enumerator?.fileAttributes?[.type] as? FileAttributeType == .typeDirectory {
        folders.append(name)
      } else if (name as NSString).lastPathComponent == ".DS_Store" {
        finderFiles.append(name)
      } else {
        files.append(name)
      }
    }
    return (files, folders, finderFiles)
  }

  /// Why the folder may not be cleaned, if so: a home folder, the current folder or one above
  /// either, or a Git repository holds more than media.
  var cleaningRefusal: String? {
    func resolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
    let folder = resolved(path)
    let prefix = folder == "/" ? "/" : folder + "/"
    let fm = FileManager.default
    for kept in [fm.homeDirectoryForCurrentUser.path, fm.currentDirectoryPath].map(resolved) where kept == folder || kept.hasPrefix(prefix) {
      return "it is or holds \(kept)"
    }
    return others.contains { $0 == ".git" || $0.hasPrefix(".git/") } ? "it is a Git repository" : nil
  }

  /// Deletes the other files, then the folders left empty.
  func removeOthers() throws {
    let fm = FileManager.default
    let root = path as NSString
    for file in others { try fm.removeItem(atPath: root.appendingPathComponent(file)) }
    let left = Self.contents(of: path)
    // The deepest first, so a folder holding only empty ones goes too.
    for folder in left.folders.sorted(by: { $0.count > $1.count })
    where !left.files.contains(where: { $0.hasPrefix(folder + "/") }) {
      for file in left.finderFiles where (file as NSString).deletingLastPathComponent == folder {
        try fm.removeItem(atPath: root.appendingPathComponent(file))
      }
      try fm.removeItem(atPath: root.appendingPathComponent(folder))
    }
  }

  private static let listLimit = 20

  private func printOthers() {
    for file in others.prefix(Self.listLimit) { print("  \(file)") }
    if others.count > Self.listLimit { print("  … and \(others.count - Self.listLimit) more") }
  }

  /// Settles what happens to a folder that already holds files: merge into it, clean it (the other
  /// files are deleted once everything is downloaded), or save into another one. Under --yes it
  /// merges, unless `clean`. Returns nil when the user cancels.
  static func settle(path: String, planned: [String], clean: Bool) throws -> (folder: MediaDownloadFolder, clean: Bool)? {
    var path = expandPath(path)
    while true {
      var isDirectory: ObjCBool = false
      if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue {
        throw ValidationError("'\(path)' is a file; give a folder with --folder.")
      }
      let folder = MediaDownloadFolder(path: path, planned: planned)
      if folder.replaced.isEmpty && folder.others.isEmpty { return (folder, false) }

      print("'\(path)' already holds files: \(folder.replaced.count) that this download replaces, \(folder.others.count) other\(folder.others.count == 1 ? "" : "s").")
      if !folder.others.isEmpty {
        print("Others:")
        folder.printOthers()
      }
      if clean { return try folder.confirmCleaning() ? (folder, true) : nil }
      if autoConfirm {
        print("Merging: the other files stay. (auto)")
        print()
        return (folder, false)
      }

      print()
      print("  [1] Merge: replace those files and leave the others (a later 'media upload --replace' sends them too)")
      print("  [2] Clean folder: also delete the others once everything is downloaded")
      print("  [3] Use another folder")
      print("  [4] Cancel")
      print()
      guard let answer = readAnswer("Select (1-4): ", kind: .choice, options: ["Merge", "Clean folder", "Use another folder", "Cancel"]) else {
        throw ValidationError("'\(path)' already holds files and no answer came (end of input); pass --yes to merge into it, --clean as well to delete its other files, or another --folder.")
      }
      switch answer.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "1": return (folder, false)
        case "2": return try folder.confirmCleaning() ? (folder, true) : nil
        case "3": path = expandPath(try promptText("Folder: "))
        case "4": return nil
        default: throw ValidationError("Invalid selection.")
      }
    }
  }

  private func confirmCleaning() throws -> Bool {
    if let cleaningRefusal { throw ValidationError("'\(path)' can't be cleaned: \(cleaningRefusal).") }
    guard !others.isEmpty else { return true }
    // Every file that will go is named before the question.
    for file in others.dropFirst(Self.listLimit) { print("  \(file)") }
    return confirm("Delete the \(others.count) other file\(others.count == 1 ? "" : "s") listed above once everything is downloaded? This can't be undone. [y/N] ")
  }
}
