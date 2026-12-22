import ArgumentParser
import ASCKit
import AscelerateCore
import Foundation

// MARK: - Media Types

struct DisplayTypeMedia {
  let folderName: String
  let screenshotDisplayType: ASCEnum.ScreenshotDisplayType?
  let previewType: ASCEnum.PreviewType?
  let screenshots: [MediaFile]
  let previews: [MediaFile]
}

struct LocaleMedia {
  let locale: String
  let displayTypes: [DisplayTypeMedia]
}

struct MediaUploadPlan {
  let locales: [LocaleMedia]
  let warnings: [String]
  var totalScreenshots: Int
  var totalPreviews: Int
}

// MARK: - Folder Scanning

let imageExtensions: Set<String> = ["png", "jpg", "jpeg"]

/// Whether an asset library placement is done: ACTIVE, INACTIVE on old versions, or a PARENT_*
/// state (the spec's); PENDING (a video still processing), ASSET_PROCESSING or FAILED aren't.
func isFinishedPlacement(_ state: String) -> Bool {
  state == "ACTIVE" || state == "INACTIVE" || state.hasPrefix("PARENT_")
}
let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

func scanMediaFolder(at path: String) throws -> MediaUploadPlan {
  let fm = FileManager.default
  let expandedPath = expandPath(path)

  var isDir: ObjCBool = false
  guard fm.fileExists(atPath: expandedPath, isDirectory: &isDir), isDir.boolValue else {
    throw ValidationError("Folder not found at '\(expandedPath)'.")
  }

  var locales: [LocaleMedia] = []
  var warnings: [String] = []
  var totalScreenshots = 0
  var totalPreviews = 0

  let localeContents = try fm.contentsOfDirectory(atPath: expandedPath).sorted()

  for localeName in localeContents {
    let localePath = (expandedPath as NSString).appendingPathComponent(localeName)
    var isLocalDir: ObjCBool = false
    guard fm.fileExists(atPath: localePath, isDirectory: &isLocalDir), isLocalDir.boolValue else {
      continue
    }

    var displayTypes: [DisplayTypeMedia] = []
    let displayTypeContents = try fm.contentsOfDirectory(atPath: localePath).sorted()

    for displayTypeName in displayTypeContents {
      let displayTypePath = (localePath as NSString).appendingPathComponent(displayTypeName)
      var isDTDir: ObjCBool = false
      guard fm.fileExists(atPath: displayTypePath, isDirectory: &isDTDir), isDTDir.boolValue else {
        continue
      }

      let screenshotType = ASCEnum.ScreenshotDisplayType(rawValue: displayTypeName)
      let pvType = AssetLibrary.previewType(of: displayTypeName)

      let slot = AssetLibrary.slots[displayTypeName]
      if screenshotType == nil && slot == nil {
        warnings.append("[\(localeName)] Skipping unknown display type '\(displayTypeName)'.")
        continue
      }

      var screenshots: [MediaFile] = []
      var previews: [MediaFile] = []

      let files = try fm.contentsOfDirectory(atPath: displayTypePath).sorted()
      for fileName in files {
        guard !fileName.hasPrefix(".") else { continue }

        let filePath = (displayTypePath as NSString).appendingPathComponent(fileName)
        let ext = (fileName as NSString).pathExtension.lowercased()

        let fileSize = try MediaFile.size(atPath: filePath)

        if imageExtensions.contains(ext) {
          screenshots.append(
            MediaFile(path: filePath, fileName: fileName, fileSize: fileSize))
        } else if videoExtensions.contains(ext) {
          if pvType != nil || slot?.videoPlacementType != nil {
            previews.append(
              MediaFile(path: filePath, fileName: fileName, fileSize: fileSize))
          } else {
            warnings.append(
              "[\(localeName)/\(displayTypeName)] Skipping '\(fileName)' — no preview support for this display type."
            )
          }
        } else {
          warnings.append(
            "[\(localeName)/\(displayTypeName)] Skipping '\(fileName)' — unsupported file type.")
        }
      }

      if slot?.isSingle == true && screenshots.count + previews.count > 1 {
        throw ValidationError(
          "\(localeName)/\(displayTypeName) holds one image or video per locale, but the folder has \(screenshots.count + previews.count).")
      }
      if !screenshots.isEmpty || !previews.isEmpty {
        totalScreenshots += screenshots.count
        totalPreviews += previews.count
        displayTypes.append(
          DisplayTypeMedia(
            folderName: displayTypeName,
            screenshotDisplayType: screenshotType,
            previewType: pvType,
            screenshots: screenshots,
            previews: previews
          ))
      }
    }

    if !displayTypes.isEmpty {
      locales.append(LocaleMedia(locale: localeName, displayTypes: displayTypes))
    }
  }

  return MediaUploadPlan(
    locales: locales,
    warnings: warnings,
    totalScreenshots: totalScreenshots,
    totalPreviews: totalPreviews
  )
}


/// The App Store version platform a screenshot display type belongs to.
/// Watch and iMessage display types ride along iOS app versions.
func platformForDisplayType(_ rawValue: String) -> Platform {
  if rawValue == "APP_DESKTOP" { return .macOs }
  if rawValue.hasPrefix("APP_APPLE_TV") { return .tvOs }
  if rawValue.hasPrefix("APP_APPLE_VISION") { return .visionOs }
  return .ios
}

/// Filters an upload plan to the display types that belong to the target version's
/// platform — ASC rejects foreign sets with HTTP 409 (e.g. APP_DESKTOP on an iOS
/// version), so mixed exports must route cleanly per platform.
/// Returns the filtered plan and the skipped display-type names.
func filterPlan(_ plan: MediaUploadPlan, platform: Platform?) -> (plan: MediaUploadPlan, skippedTypes: [String]) {
  guard let platform else { return (plan, []) }
  var skipped = Set<String>()
  var locales: [LocaleMedia] = []
  var totalScreenshots = 0
  var totalPreviews = 0
  for localeMedia in plan.locales {
    let kept = localeMedia.displayTypes.filter { dt in
      guard AssetLibrary.slots[dt.folderName]?.isPlatformIndependent == true
        || platformForDisplayType(dt.folderName) == platform
      else {
        skipped.insert(dt.folderName)
        return false
      }
      return true
    }
    guard !kept.isEmpty else { continue }
    totalScreenshots += kept.reduce(0) { $0 + $1.screenshots.count }
    totalPreviews += kept.reduce(0) { $0 + $1.previews.count }
    locales.append(LocaleMedia(locale: localeMedia.locale, displayTypes: kept))
  }
  return (
    MediaUploadPlan(
      locales: locales, warnings: plan.warnings,
      totalScreenshots: totalScreenshots, totalPreviews: totalPreviews),
    skipped.sorted()
  )
}

/// The screenshot and preview set types a media folder manages, by lowercased locale, for `prune`.
/// A display type's folder counts when it's there, whatever it holds (only previews, or nothing
/// yet), as upload and verify leave an empty part alone. Only folders named as a display type of
/// `platform` count: a locale with none (another platform's, a stray folder, asset library slots
/// alone) isn't in the result, and prune leaves it alone.
func localSetTypes(in root: String, platform: Platform?) -> [String: (screenshots: Set<String>, previews: Set<String>)] {
  let fm = FileManager.default
  var types: [String: (screenshots: Set<String>, previews: Set<String>)] = [:]
  for locale in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where !locale.hasPrefix(".") {
    let localePath = (root as NSString).appendingPathComponent(locale)
    for folder in (try? fm.contentsOfDirectory(atPath: localePath)) ?? [] {
      var isDirectory: ObjCBool = false
      guard ASCEnum.ScreenshotDisplayType(rawValue: folder) != nil,
        platform == nil || platformForDisplayType(folder) == platform,
        fm.fileExists(atPath: (localePath as NSString).appendingPathComponent(folder), isDirectory: &isDirectory),
        isDirectory.boolValue
      else { continue }
      types[locale.lowercased(), default: ([], [])].screenshots.insert(folder)
      if let preview = AssetLibrary.previewType(of: folder) {
        types[locale.lowercased(), default: ([], [])].previews.insert(preview.rawValue)
      }
    }
  }
  return types
}

// MARK: - Upload Helpers

/// Live byte progress for an upload, drawn in place after whatever the current line shows and
/// erased when the upload ends, so the caller's "Done." lands where it would have.
final class UploadProgressLine: UploadProgressObserver, @unchecked Sendable {
  private let lock = NSLock()
  private var shownPercent = -1
  private var isActive = true

  init() {
    write("\u{1B}7")  // save the cursor position
  }

  /// The observer for every upload of a run (`UploadProgress.observe`): a live line on a
  /// terminal, none otherwise. Either way the line's text so far is flushed first.
  static let observe: @Sendable (Int64) -> (any UploadProgressObserver)? = { _ in
    fflush(stdout)
    return isTerminal ? UploadProgressLine() : nil
  }

  func progress(sent: Int64, total: Int64) {
    lock.withLock {
      guard isActive, total > 0 else { return }
      let percent = Int(sent * 100 / total)
      guard percent > shownPercent else { return }
      shownPercent = percent
      // Restore the cursor, clear to the end of the line, draw.
      write("\u{1B}8\u{1B}[K\(percent)% (\(formatBytes(Int(sent))) of \(formatBytes(Int(total))))")
    }
  }

  /// Erases the progress, leaving the cursor where the line's text ended.
  func finish() {
    lock.withLock {
      isActive = false
      write("\u{1B}8\u{1B}[K")
    }
  }

  private func write(_ text: String) {
    fputs(text, stdout)
    fflush(stdout)
  }
}

extension MediaFile {
  /// Reads a file's name and size from disk, expanding `~` in the path.
  init(readingFrom file: String) throws {
    let path = expandPath(file)
    try self.init(path: path)
  }
}

/// Per-set file counts for `media upload`.
struct UploadTally {
  var succeeded = 0
  var failed = 0
  /// Files whose first write dry run stopped.
  var notSent = 0
  /// Files `--replace` found uploaded already (`ClassicMedia.SetSync`), left as they are.
  var unchanged = 0

  var total: Int { succeeded + failed + notSent + unchanged }

  /// Runs one file's upload and counts it: done, failed, or not sent under dry run.
  mutating func record(_ upload: () async throws -> Void) async {
    do {
      try await upload()
      print("Done.")
      succeeded += 1
    } catch where ASCDryRunStop.from(error) != nil {
      print("Not sent (dry run).")
      notSent += 1
    } catch {
      print("Failed: \(describeError(error))")
      failed += 1
    }
  }

  mutating func add(_ other: UploadTally) {
    succeeded += other.succeeded
    failed += other.failed
    notSent += other.notSent
    unchanged += other.unchanged
  }

  var summary: String {
    var parts: [String] = []
    if succeeded > 0 || total == 0 { parts.append(green("\(succeeded) succeeded")) }
    if unchanged > 0 { parts.append("\(unchanged) unchanged") }
    if notSent > 0 { parts.append("\(notSent) not sent") }
    if failed > 0 { parts.append(red("\(failed) failed")) }
    return parts.joined(separator: ", ")
  }
}

/// Prints how many existing items a `--replace` removed (or, under dry run, would remove).
func printDeleted(_ count: Int, _ noun: String, libraryAssets: Int = 0) {
  guard count > 0 else { return }
  let kind = noun == "preview" ? "video" : "image"
  let images = libraryAssets > 0 ? " and \(libraryAssets) unused library \(kind)\(libraryAssets == 1 ? "" : "s")" : ""
  print("    \(ClientFactory.isDryRun ? "Would delete" : "Deleted") \(count) existing \(noun)\(count == 1 ? "" : "s")\(images).")
}

/// Prints how many library images (or videos) the items `syncClassicSet` deleted left unused, and so were deleted too.
func printDeletedLibraryAssets(_ count: Int, _ noun: String) {
  guard count > 0 else { return }
  let kind = noun == "preview" ? "video" : "image"
  print("    Deleted \(count) unused library \(kind)\(count == 1 ? "" : "s").")
}

/// Numbers the files of a whole `media upload` run: each file's line starts with `[n/total]`.
struct UploadCounter {
  let total: Int
  private var current = 0

  init(total: Int) { self.total = total }

  /// Prints the start of the next file's line, e.g. `    [ 57/203] Screenshot 1/7: 01_hero.png... `.
  mutating func printLine(_ kind: String, _ index: Int, of count: Int, _ fileName: String) {
    current += 1
    let width = String(total).count
    let position = String(repeating: " ", count: max(0, width - String(current).count)) + String(current)
    print("    [\(position)/\(total)] \(kind) \(index + 1)/\(count): \(fileName)... ", terminator: "")
    fflush(stdout)
  }

  /// Counts files that get no line of their own (a set found unchanged).
  mutating func skip(_ count: Int) {
    current += count
  }
}

/// `--replace` on a classic set that exists: keeps the items uploaded already (matched by
/// checksum, `ClassicMedia.SetSync`), deletes the others, uploads only new or changed files and
/// puts the set in the files' order. Returns how many items it deleted. Delete before upload: a
/// set holds ten at most.
func syncClassicSet(
  _ files: [MediaFile], kind: String, noun: String, current: [ClassicMedia.SetSync.Item],
  upload: (MediaFile) async throws -> String, delete: (String) async throws -> Void,
  reorder: ([String]) async throws -> Void, counter: inout UploadCounter, tally: inout UploadTally
) async throws -> Int {
  let sync = ClassicMedia.SetSync(files: try files.map { try md5Hex(filePath: $0.path) }, current: current)
  if sync.isUnchanged {
    counter.skip(files.count)
    tally.unchanged += files.count
    print("    Unchanged: the \(files.count == 1 ? noun : "\(files.count) \(noun)s") as uploaded.")
    return 0
  }
  for id in sync.deletions {
    _ = try await unlessDryRunStopped { try await delete(id) }
  }
  printDeleted(sync.deletions.count, noun)
  var order: [String] = []
  var added: [String] = []
  for (i, file) in files.enumerated() {
    counter.printLine(kind, i, of: files.count, file.fileName)
    if let id = sync.kept[i] {
      print("Unchanged.")
      tally.unchanged += 1
      order.append(id)
      continue
    }
    var newID: String?
    await tally.record { newID = try await upload(file) }
    // Under dry run a new item has no ID yet: a placeholder shows where the order puts it.
    if let id = newID ?? (ClientFactory.isDryRun ? "DRY-RUN-\(noun.uppercased())-\(i + 1)" : nil) {
      order.append(id)
      added.append(id)
    }
  }
  // The set now holds the kept items in their old order, then the new ones as uploaded: put it in
  // the files' order unless that's it already.
  let keptIDs = Set(sync.kept.compactMap(\.self))
  let standing = current.map(\.id).filter(keptIDs.contains) + added
  if order.count > 1 && order != standing {
    if try await unlessDryRunStopped({ try await reorder(order) }) != nil {
      print("    Put in the folder's order.")
    }
  }
  return sync.deletions.count
}

/// Uploads images and videos through the asset library and places them in `slot`, in file
/// order (placements keep their creation order). Images go to the slot's placement type, videos
/// to its video placement type. A single slot's current placements are removed once the new
/// file is uploaded, so a failed upload leaves the slot as it was. Returns the counts and, per
/// file, the placement created (nil: it failed).
func placeAssetLibraryMedia(
  _ files: [MediaFile], slot: AssetLibrary.Slot, localizationID: String, libraryID: String,
  replacing current: [String] = [], counter: inout UploadCounter, client: ASCClient
) async -> (tally: UploadTally, placementIDs: [String?]) {
  var tally = UploadTally()
  var placementIDs: [String?] = []
  for (i, file) in files.enumerated() {
    let isVideo = videoExtensions.contains((file.fileName as NSString).pathExtension.lowercased())
    counter.printLine(isVideo ? slot.videoLabel : slot.fileLabel, i, of: files.count, file.fileName)
    var placed: String?
    await tally.record {
      placed = try await AssetLibrary.uploadAndPlace(
        file, slot: slot, on: .versionLocalization(localizationID), libraryID: libraryID, replacing: current, client: client)
    }
    placementIDs.append(placed)
  }
  return (tally, placementIDs)
}

/// Replaces an ordered library set (an iPhone Duo set's screenshots or previews) with the
/// folder's files: every file is uploaded to the library first, and only once all of them are
/// there are the `current` placements removed and the new ones placed, in file order. A file that
/// doesn't upload leaves the set as it was (the files uploaded so far are deleted again, as
/// unused). `placingFailed` says a placement failed after the old ones were removed: the set is
/// then incomplete and worth placing again; `placementIDs` has one entry per file (nil: not
/// placed) and `assets` the files' uploaded assets, for placing the failed ones again.
func replaceAssetLibrarySet(
  _ files: [MediaFile], slot: AssetLibrary.Slot, type: AssetLibrary.PlacementType,
  current: [(id: String, asset: AssetLibrary.Asset?)], noun: String,
  localizationID: String, libraryID: String, counter: inout UploadCounter, client: ASCClient
) async -> (tally: UploadTally, placementIDs: [String?], assets: [AssetLibrary.Asset], placingFailed: Bool) {
  var tally = UploadTally()
  var uploaded: [AssetLibrary.Asset] = []
  var uploadFailed = false
  for (i, file) in files.enumerated() {
    let isVideo = videoExtensions.contains((file.fileName as NSString).pathExtension.lowercased())
    counter.printLine(isVideo ? slot.videoLabel : slot.fileLabel, i, of: files.count, file.fileName)
    do {
      if isVideo {
        try await AssetLibrary.validateVideo(file, slot: slot)
        uploaded.append(.video(try await unlessDryRunStopped {
          try await AssetLibrary.uploadVideo(file, category: slot.category, libraryID: libraryID, client: client)
        } ?? "DRY-RUN-VIDEO"))
      } else {
        try AssetLibrary.validateSize(of: file, slot: slot)
        uploaded.append(.image(try await unlessDryRunStopped {
          try await AssetLibrary.uploadImage(file, category: slot.category, libraryID: libraryID, client: client)
        } ?? "DRY-RUN-IMAGE"))
      }
      print(ClientFactory.isDryRun ? "Not sent (dry run)." : "Uploaded.")
    } catch {
      print("Failed: \(describeError(error))")
      uploadFailed = true
    }
  }
  // The new files that uploaded but won't be placed, deleted again: "deleted N" or, for the ones
  // that couldn't be, how many stay in the library unplaced.
  func discardUploads() async -> String {
    guard !ClientFactory.isDryRun, !uploaded.isEmpty else { return "" }
    var deleted = 0
    var left = 0
    for asset in uploaded {
      do {
        if try await AssetLibrary.deleteIfUnused(asset, client: client) { deleted += 1 } else { left += 1 }
      } catch {
        left += 1
      }
    }
    return "; deleted \(deleted) new upload\(deleted == 1 ? "" : "s") again" + (left > 0 ? ", \(left) stay in the library unplaced" : "")
  }
  if uploadFailed {
    // Keep the set as it is.
    let cleanup = await discardUploads()
    print("    Kept the current \(current.count) \(noun)\(current.count == 1 ? "" : "s"): not every file uploaded\(cleanup).")
    tally.failed = files.count
    return (tally, [], [], false)
  }
  var removedAssets = 0
  var removed = 0
  do {
    for (id, asset) in current {
      // An asset that didn't come with the listing is read again.
      if try await AssetLibrary.removePlacement(id: id, asset: asset.map { .some($0) }, client: client) { removedAssets += 1 }
      removed += 1
    }
  } catch {
    // Some old placements may be gone and the new files aren't placed: the set is fixed by
    // running --replace again, not by placing the new files behind what's left.
    let cleanup = await discardUploads()
    print("    Failed to remove the current \(noun)s (\(removed) of \(current.count) removed): \(describeError(error))\(cleanup). Run the upload with --replace again.")
    tally.failed = files.count
    return (tally, [], [], false)
  }
  printDeleted(current.count, noun, libraryAssets: removedAssets)
  var placementIDs: [String?] = []
  for asset in uploaded {
    do {
      placementIDs.append(try await AssetLibrary.place(
        asset, on: .versionLocalization(localizationID), type: type, group: slot.group, client: client))
      tally.succeeded += 1
    } catch where ASCDryRunStop.from(error) != nil {
      placementIDs.append(nil)
      tally.notSent += 1
    } catch {
      print("    Failed to place a \(noun): \(describeError(error))")
      placementIDs.append(nil)
      tally.failed += 1
    }
  }
  if tally.succeeded > 0 { print("    Placed \(tally.succeeded) \(noun)\(tally.succeeded == 1 ? "" : "s") in file order.") }
  return (tally, placementIDs, uploaded, tally.failed > 0)
}

/// A library image or video as `media library` lists it.
struct LibraryEntry: Sendable {
  let asset: AssetLibrary.Asset
  let fileName: String?
  let state: String
  let category: String?
  let created: Date?
  /// Pixel size, for images.
  let size: String?
  /// The spec it was accepted under (`appAssetLibraryRefData`).
  let specID: String?
  /// False when the upload never finished (no file arrived).
  let hasFile: Bool
  /// Nil when its placements didn't come back with it.
  let isPlaced: Bool?
  let isUnused: Bool

  init(_ image: Components.Schemas.AppAssetLibraryImage) {
    let common = image.attributes?.common
    asset = .image(image.id)
    fileName = common?.fileName
    state = image.attributes?.stateName ?? ""
    category = common?.category
    created = common?.createdDate
    size = common?.imageAsset.flatMap { asset in asset.width.flatMap { width in asset.height.map { "\(width)×\($0)" } } }
    specID = common?.specId
    hasFile = state != "AWAITING_UPLOAD"
    isPlaced = image.relationships?.placements?.data.map { !$0.isEmpty }
    isUnused = AssetLibrary.isUnused(image)
  }

  init(_ video: Components.Schemas.AppAssetLibraryVideo) {
    let common = video.attributes?.common
    asset = .video(video.id)
    fileName = common?.fileName
    state = video.attributes?.stateName ?? ""
    category = common?.category
    created = common?.createdDate
    size = "video"
    specID = common?.specId
    // videoAsset stays empty even on finished videos (seen live), so go by state.
    hasFile = state != "AWAITING_UPLOAD"
    isPlaced = video.relationships?.placements?.data.map { !$0.isEmpty }
    isUnused = AssetLibrary.isUnused(video)
  }
}

// MARK: - UploadMedia Command

extension AppsCommand {
  struct MediaCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "media",
      abstract: "Manage screenshots and app preview videos.",
      subcommands: [Upload.self, Download.self, Verify.self, Prune.self, Remove.self, Library.self]
    )

    // MARK: - Upload

    struct Upload: AsyncParsableCommand {
      static let configuration = CommandConfiguration(
        abstract: "Upload screenshots and app preview videos from a folder.",
        discussion: """
          The folder holds one folder per locale (en-US, tr, ...), each with one folder
          per display type named after App Store Connect's display types (APP_IPHONE_67,
          APP_IPAD_PRO_3GEN_129, ...). Images become screenshots and videos app
          previews, uploaded in file name order.

          These folders go through the app's asset library instead:
            APP_IPHONE_DUO            iPhone Duo screenshots
            PRODUCT_PAGE_HEADER       one product page header image per locale
            APP_STORE_SEARCH_RESULTS  one App Store search results image per locale
          A header or search results image replaces the current one, with or without
          --replace.
          """
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Argument(help: "Path to the media folder or zip file.",
                completion: .file(extensions: ["zip", "tar", "tgz", "tar.gz"]))
      var folder: String?

      @Option(name: .long, help: "Version string (e.g. 2.1.0). Defaults to the version that can be edited (asked when several platforms have one), else the latest.")
      var version: String?

      @OptionGroup var platformOption: PlatformOption

      @Flag(name: .long, help: "Make matching sets hold the folder's files: files already uploaded stay (matched by checksum), others are deleted, only new or changed files are uploaded, and each set is put in the folder's order. iPhone Duo, header and search results images are replaced whole.")
      var replace = false

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        let folderPath = try resolveFolder(folder, prompt: "Select media folder")
        let rawPlan = try scanMediaFolder(at: folderPath)

        if rawPlan.locales.isEmpty {
          print("No media files found in '\(expandPath(folderPath))'.")
          return
        }

        // Print warnings
        for warning in rawPlan.warnings {
          print("Warning: \(warning)")
        }
        if !rawPlan.warnings.isEmpty { print() }

        let ascClient = try ClientFactory.makeClient()
        let app = try await findApp(bundleID: bundleID, client: ascClient)
        let appVersion = try await findVersion(appID: app.id, versionString: version, platform: try platformOption.parsed(), client: ascClient)

        let versionString = appVersion.attributes?.versionString ?? "unknown"
        let versionState = appVersion.attributes?.appVersionState.map { formatState($0) } ?? "unknown"
        let versionPlatform = appVersion.attributes?.platform.flatMap(Platform.init(rawValue:))

        // Drop display types that belong to another platform (mixed exports)
        let (platformPlan, skippedTypes) = filterPlan(rawPlan, platform: versionPlatform)
        for skippedType in skippedTypes {
          let owner = formatState(platformForDisplayType(skippedType).rawValue)
          print(yellow("⚠ Skipping \(skippedType) — \(owner) display type, not applicable to this \(versionPlatform.map { formatState($0.rawValue) } ?? "?") version."))
        }
        if !skippedTypes.isEmpty { print() }

        guard !platformPlan.locales.isEmpty else {
          throw ValidationError(
            "No media in '\(expandPath(folderPath))' matches this \(versionPlatform.map { formatState($0.rawValue) } ?? "?") version's platform.")
        }

        // Fetch all localizations for this version
        let locsResponse = try await ascClient.appStoreVersionsAppStoreVersionLocalizationsGetToManyRelated(
          path: .init(id: appVersion.id), query: .init(limit: 200)
        ).ok.body.json
        // Keyed lowercased so a local `pt-br/` folder still matches ASC's `pt-BR`.
        let locByLocale = Dictionary(
          locsResponse.data.compactMap { loc in
            loc.attributes?.locale.map { ($0.lowercased(), loc) }
          },
          uniquingKeysWith: { first, _ in first }
        )
        // A folder for a language the version doesn't have is skipped (a media folder often holds
        // more languages than a version has): said before anything is asked, left out of the
        // checks and counts, and named again at the end. A skip isn't a failure.
        let skippedLocales = platformPlan.locales.map(\.locale).filter { locByLocale[$0.lowercased()] == nil }
        let keptLocales = platformPlan.locales.filter { locByLocale[$0.locale.lowercased()] != nil }
        let plan = MediaUploadPlan(
          locales: keptLocales, warnings: platformPlan.warnings,
          totalScreenshots: keptLocales.reduce(0) { $0 + $1.displayTypes.reduce(0) { $0 + $1.screenshots.count } },
          totalPreviews: keptLocales.reduce(0) { $0 + $1.displayTypes.reduce(0) { $0 + $1.previews.count } })
        let skippedNote = skippedLocales.isEmpty ? nil : "Skipped, not on this version: \(skippedLocales.joined(separator: ", "))"
        guard !plan.locales.isEmpty else {
          if let skippedNote { print(skippedNote) }
          print("Nothing to upload: none of the folder's languages are on version \(versionString).")
          return
        }

        // Every asset library file (iPhone Duo, header, search results) is checked against its
        // slot before anything is asked or sent: a file that doesn't fit would otherwise fail only
        // after the run had changed the set.
        var unfit: [String] = []
        // Each slot's live image specs (alpha allowed or not), read once.
        var liveImageSpecs: [String: [AssetLibrary.ImageSpec]] = [:]
        for localeMedia in plan.locales {
          for dt in localeMedia.displayTypes {
            guard let slot = AssetLibrary.slots[dt.folderName] else { continue }
            for file in dt.screenshots + dt.previews {
              do {
                if videoExtensions.contains((file.fileName as NSString).pathExtension.lowercased()), slot.videoPlacementType != nil {
                  try await AssetLibrary.validateVideo(file, slot: slot)
                } else {
                  try AssetLibrary.validateSize(of: file, slot: slot)
                  if liveImageSpecs[dt.folderName] == nil {
                    liveImageSpecs[dt.folderName] = try await AssetLibrary.placementSpecs(
                      type: slot.placementType.rawValue, group: slot.group, client: ascClient).images
                  }
                  try AssetLibrary.validateAlpha(of: file, liveSpecs: liveImageSpecs[dt.folderName] ?? [])
                }
              } catch {
                unfit.append("  \(localeMedia.locale)/\(dt.folderName)/\(file.fileName): \(describeError(error))")
              }
            }
          }
        }
        guard unfit.isEmpty else {
          throw ValidationError(
            "\(unfit.count) file\(unfit.count == 1 ? " doesn't" : "s don't") fit their asset library slot, so nothing was uploaded:\n"
              + unfit.prefix(20).joined(separator: "\n") + (unfit.count > 20 ? "\n  … and \(unfit.count - 20) more" : ""))
        }

        // Print confirmation summary
        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Version: \(versionString)")
        print("State:   \(versionState)")
        if replace { print("Mode:    Replace existing media") }
        print()

        for localeMedia in plan.locales {
          print()
          print("[\(localeName(localeMedia.locale))]")
          for dt in localeMedia.displayTypes {
            var parts: [String] = []
            if !dt.screenshots.isEmpty {
              let noun = AssetLibrary.slots[dt.folderName]?.isSingle == true ? "image" : "screenshot"
              parts.append("\(dt.screenshots.count) \(noun)\(dt.screenshots.count == 1 ? "" : "s")")
            }
            if !dt.previews.isEmpty {
              let noun = AssetLibrary.slots[dt.folderName]?.isSingle == true ? "video" : "preview"
              parts.append("\(dt.previews.count) \(noun)\(dt.previews.count == 1 ? "" : "s")")
            }
            print("  \(dt.folderName): \(parts.joined(separator: ", "))")
          }
        }
        print()

        if let skippedNote {
          print(yellow(skippedNote))
          print()
        }
        let localeCount = plan.locales.count
        guard confirm(
          "Upload \(plan.totalScreenshots) screenshot\(plan.totalScreenshots == 1 ? "" : "s") and \(plan.totalPreviews) preview\(plan.totalPreviews == 1 ? "" : "s") for \(localeCount) locale\(localeCount == 1 ? "" : "s")? [y/N] ")
        else {
          cancelled()
          return
        }
        print()


        struct UploadResult {
          let locale: String
          let displayType: String
          var tally: UploadTally
        }
        // iPhone Duo sets that ended with failed files: after the run, only those files go again
        // (an asset already in the library is placed again, not uploaded), then the set is put in
        // file order.
        struct DuoRedo {
          let resultIndex: Int
          let locale: String
          let files: [MediaFile]
          let localizationID: String
          let slot: AssetLibrary.Slot
          let type: AssetLibrary.PlacementType
          /// Per file: this run's placement, nil where it failed.
          let placementIDs: [String?]
          /// Per file, when known: its asset in the library (a replace uploads every file first).
          let assets: [AssetLibrary.Asset]
          var failedBefore: Int { placementIDs.filter { $0 == nil }.count }
        }

        var results: [UploadResult] = []
        var duoRedos: [DuoRedo] = []
        var assetLibraryID: String?
        var counter = UploadCounter(total: plan.totalScreenshots + plan.totalPreviews)

        for localeMedia in plan.locales {
          guard let localization = locByLocale[localeMedia.locale.lowercased()] else {
            print("[\(localeName(localeMedia.locale))] Skipped — locale not found on this version.")
            continue
          }

          print()
          print("[\(localeName(localeMedia.locale))]")

          // Fetch existing screenshot and preview sets for this localization.
          // A failure here must not abort the run — mark this locale failed and continue.
          // Set IDs by raw display/preview type.
          var screenshotSetsByType: [String: String] = [:]
          var previewSetsByType: [String: String] = [:]
          do {
            for set in try await LocalizationMedia.screenshotSets(on: .versionLocalization(localization.id), client: ascClient) {
              if let rawType = set.attributes?.screenshotDisplayType {
                screenshotSetsByType[rawType] = set.id
              }
            }

            for set in try await LocalizationMedia.previewSets(on: .versionLocalization(localization.id), client: ascClient) {
              if let rawType = set.attributes?.previewType {
                previewSetsByType[rawType] = set.id
              }
            }
          } catch {
            print("  Failed to fetch existing media sets: \(describeError(error))")
            for dt in localeMedia.displayTypes {
              results.append(UploadResult(
                locale: localeMedia.locale, displayType: dt.folderName,
                tally: UploadTally(failed: dt.screenshots.count + dt.previews.count)))
            }
            continue
          }

          for dt in localeMedia.displayTypes {
            print("  \(dt.folderName):")
            var tally = UploadTally()

            // Set-level failures (create/replace rejected, e.g. HTTP 409) must not
            // abort the run — the catch below records them and moves to the next set.
            // Under dry run, stopped writes count as done so the later ones are previewed too.
            do {

              // Folders without a screenshot set (iPhone Duo, product page header, search results)
              // go through the asset library: upload each file, then place it on the localization.
              if dt.screenshotDisplayType == nil, let slot = AssetLibrary.slots[dt.folderName],
                !dt.screenshots.isEmpty || !dt.previews.isEmpty {
                if assetLibraryID == nil {
                  assetLibraryID = try await AssetLibrary.libraryID(appID: app.id, client: ascClient)
                }
                if slot.isSingle {
                  // One image or video, which always replaces the current one (either kind).
                  let current = try await AssetLibrary.placements(
                    localizationID: localization.id, slot: slot, client: ascClient
                  ).map(\.id)
                  if !current.isEmpty {
                    print("    \(ClientFactory.isDryRun ? "Would replace" : "Replacing") the current one.")
                  }
                  tally = await placeAssetLibraryMedia(
                    dt.screenshots + dt.previews, slot: slot, localizationID: localization.id, libraryID: assetLibraryID!,
                    replacing: current, counter: &counter, client: ascClient
                  ).tally
                } else {
                  // Screenshots and previews are separate ordered sets, each replaced only with
                  // --replace and only when the folder has files for it.
                  let sets: [(files: [MediaFile], type: AssetLibrary.PlacementType?, noun: String)] = [
                    (dt.screenshots, slot.placementType, "screenshot"), (dt.previews, slot.videoPlacementType, "preview"),
                  ]
                  for set in sets where !set.files.isEmpty {
                    guard let type = set.type else { continue }
                    if replace {
                      let current = try await AssetLibrary.placementsWithMedia(
                        on: .versionLocalization(localization.id), type: type, group: slot.group, client: ascClient)
                      if !current.isEmpty {
                        // The old ones go only once every new file is in the library.
                        let replaced = await replaceAssetLibrarySet(
                          set.files, slot: slot, type: type,
                          current: current.map { ($0.placement.id, AssetLibrary.asset(of: $0)) }, noun: set.noun,
                          localizationID: localization.id, libraryID: assetLibraryID!, counter: &counter, client: ascClient)
                        tally.add(replaced.tally)
                        if replaced.placingFailed && !ClientFactory.isDryRun {
                          duoRedos.append(DuoRedo(
                            resultIndex: results.count, locale: localeMedia.locale, files: set.files,
                            localizationID: localization.id, slot: slot, type: type, placementIDs: replaced.placementIDs,
                            assets: replaced.assets))
                        }
                        continue
                      }
                    }
                    let placed = await placeAssetLibraryMedia(
                      set.files, slot: slot, localizationID: localization.id, libraryID: assetLibraryID!,
                      counter: &counter, client: ascClient)
                    tally.add(placed.tally)
                    if placed.tally.failed > 0 && !ClientFactory.isDryRun {
                      duoRedos.append(DuoRedo(
                        resultIndex: results.count, locale: localeMedia.locale, files: set.files,
                        localizationID: localization.id, slot: slot, type: type, placementIDs: placed.placementIDs,
                        assets: []))
                    }
                  }
                }
              }

              // Handle screenshots
              if !dt.screenshots.isEmpty, let displayType = dt.screenshotDisplayType {
                let screenshotSetID: String
                // With --replace an existing set is synced to the folder (`syncClassicSet`), not
                // uploaded to.
                var isSynced = false
                if let existingSetID = screenshotSetsByType[displayType.rawValue] {
                  screenshotSetID = existingSetID

                  if replace {
                    isSynced = true
                    // The set's library images, read before its items go, are deleted after them
                    // when nothing else uses them: those of the deleted items (not under dry run,
                    // where nothing is deleted).
                    let assets = ClientFactory.isDryRun ? [] : try await AssetLibrary.classicSetAssets(
                      localizationID: localization.id, displayType: displayType.rawValue, type: .appScreenshot, client: ascClient)
                    let current = try await LocalizationMedia.screenshots(setID: screenshotSetID, client: ascClient)
                    let deleted: Int
                    do {
                      deleted = try await syncClassicSet(
                        dt.screenshots, kind: "Screenshot", noun: "screenshot", current: current.map(ClassicMedia.SetSync.item),
                        upload: { try await ClassicMedia.uploadScreenshot($0, setID: screenshotSetID, client: ascClient) },
                        delete: { try await ClassicMedia.deleteScreenshot($0, client: ascClient) },
                        reorder: { try await ClassicMedia.reorderScreenshots(setID: screenshotSetID, ids: $0, client: ascClient) },
                        counter: &counter, tally: &tally)
                    } catch {
                      // Items removed before the failure leave their images: cleaned up all the same.
                      await cleanUpLibrary(assets, "screenshot", client: ascClient)
                      throw error
                    }
                    if deleted > 0 { await cleanUpLibrary(assets, "screenshot", client: ascClient) }
                  }
                } else {
                  screenshotSetID = try await unlessDryRunStopped {
                    try await ClassicMedia.createScreenshotSet(
                      displayType, owner: .versionLocalization(localization.id), client: ascClient)
                  } ?? "DRY-RUN-SET"
                }

                for (i, file) in dt.screenshots.enumerated() where !isSynced {
                  counter.printLine("Screenshot", i, of: dt.screenshots.count, file.fileName)
                  await tally.record {
                    _ = try await ClassicMedia.uploadScreenshot(file, setID: screenshotSetID, client: ascClient)
                  }
                }
              }

              // Handle previews
              if !dt.previews.isEmpty, let pvType = dt.previewType {
                let previewSetID: String
                // With --replace an existing set is synced to the folder (`syncClassicSet`), not
                // uploaded to.
                var isSynced = false
                if let existingSetID = previewSetsByType[pvType.rawValue] {
                  previewSetID = existingSetID

                  if replace {
                    isSynced = true
                    // Same cleanup as for screenshots: the deleted previews' library videos.
                    let assets = ClientFactory.isDryRun ? [] : try await AssetLibrary.classicSetAssets(
                      localizationID: localization.id, displayType: dt.folderName, type: .appPreview, client: ascClient)
                    let current = try await LocalizationMedia.previews(setID: previewSetID, client: ascClient)
                    let deleted: Int
                    do {
                      deleted = try await syncClassicSet(
                        dt.previews, kind: "Preview  ", noun: "preview", current: current.map(ClassicMedia.SetSync.item),
                        upload: { try await ClassicMedia.uploadPreview($0, setID: previewSetID, client: ascClient) },
                        delete: { try await ClassicMedia.deletePreview($0, client: ascClient) },
                        reorder: { try await ClassicMedia.reorderPreviews(setID: previewSetID, ids: $0, client: ascClient) },
                        counter: &counter, tally: &tally)
                    } catch {
                      // Items removed before the failure leave their images: cleaned up all the same.
                      await cleanUpLibrary(assets, "preview", client: ascClient)
                      throw error
                    }
                    if deleted > 0 { await cleanUpLibrary(assets, "preview", client: ascClient) }
                  }
                } else {
                  previewSetID = try await unlessDryRunStopped {
                    try await ClassicMedia.createPreviewSet(
                      pvType, owner: .versionLocalization(localization.id), client: ascClient)
                  } ?? "DRY-RUN-SET"
                }

                for (i, file) in dt.previews.enumerated() where !isSynced {
                  counter.printLine("Preview  ", i, of: dt.previews.count, file.fileName)
                  await tally.record {
                    _ = try await ClassicMedia.uploadPreview(file, setID: previewSetID, client: ascClient)
                  }
                }
              }

            } catch {
              // One rejected set must not sink the rest — count this set's
              // unattempted files as failed and continue with the next set.
              print("    Failed: \(describeError(error))")
              // At least one: a set whose files all went up can still fail to be put in order.
              tally.failed = max(1, (dt.screenshots.count + dt.previews.count) - tally.succeeded - tally.notSent - tally.unchanged)
            }

            if tally.total > 0 {
              results.append(UploadResult(locale: localeMedia.locale, displayType: dt.folderName, tally: tally))
            }
          }
        }

        // A Duo file that failed even after retries leaves a gap, and placements keep their
        // creation order, so the rest of the set sits out of order. Such files go once more: an
        // asset that uploaded is placed again, the others uploaded again; then the set is put in
        // file order with one ordering request (the type's placements from before this run stay
        // ahead of this run's).
        if !duoRedos.isEmpty {
          print()
          print("Trying the failed files of \(duoRedos.count) iPhone Duo set\(duoRedos.count == 1 ? "" : "s") again, then putting each in file order.")
          var redoCounter = UploadCounter(total: duoRedos.reduce(0) { $0 + $1.failedBefore })
          for redo in duoRedos {
            print()
            print("[\(localeName(redo.locale))]")
            print("  \(results[redo.resultIndex].displayType):")
            var ids = redo.placementIDs
            var fixed = 0
            let failedIndexes = ids.indices.filter { ids[$0] == nil }
            for (n, index) in failedIndexes.enumerated() {
              let file = redo.files[index]
              let isVideo = videoExtensions.contains((file.fileName as NSString).pathExtension.lowercased())
              redoCounter.printLine(isVideo ? redo.slot.videoLabel : redo.slot.fileLabel, n, of: failedIndexes.count, file.fileName)
              do {
                if index < redo.assets.count {
                  ids[index] = try await AssetLibrary.place(
                    redo.assets[index], on: .versionLocalization(redo.localizationID), type: redo.type, group: redo.slot.group,
                    client: ascClient)
                } else {
                  ids[index] = try await AssetLibrary.uploadAndPlace(
                    file, slot: redo.slot, on: .versionLocalization(redo.localizationID), libraryID: assetLibraryID!, client: ascClient)
                }
                print("Done.")
                fixed += 1
              } catch {
                print("Failed: \(describeError(error))")
              }
            }
            results[redo.resultIndex].tally.succeeded += fixed
            results[redo.resultIndex].tally.failed -= fixed
            // File order: the type's placements from before this run first, as they are, then this run's.
            do {
              let mine = ids.compactMap { $0 }
              let earlier = try await AssetLibrary.placements(
                localizationID: redo.localizationID, type: redo.type, group: redo.slot.group, client: ascClient
              ).map(\.id).filter { !mine.contains($0) }
              try await AssetLibrary.reorder(
                placementIDs: earlier + mine, group: redo.slot.group, on: .versionLocalization(redo.localizationID),
                client: ascClient)
              print("    Put in file order.")
            } catch {
              print("    Couldn't put the set in file order: \(describeError(error)). Run 'apps media verify' with the folder to reorder it.")
              results[redo.resultIndex].tally.failed += 1
            }
          }
        }

        // Results table
        let total = results.reduce(into: UploadTally()) { $0.add($1.tally) }

        print()
        if total.failed == 0 {
          let unchanged = total.unchanged > 0 ? " \(total.unchanged) unchanged, as uploaded." : ""
          if total.notSent == 0 && total.succeeded == 0 && total.unchanged > 0 {
            print("Nothing to upload: all \(total.unchanged) files are uploaded already, in order.")
          } else if total.notSent > 0 {
            print("Dry run complete. \(total.notSent) file\(total.notSent == 1 ? "" : "s") would be uploaded; no writes were sent.\(unchanged)")
          } else {
            print("Done. \(total.succeeded) file\(total.succeeded == 1 ? "" : "s") uploaded successfully.\(unchanged)")
          }
          if let skippedNote { print(skippedNote) }
        } else {
          var rows: [[String]] = []
          var lastLocale = ""
          for r in results {
            let localeLabel = r.locale == lastLocale ? "" : localeName(r.locale)
            lastLocale = r.locale
            rows.append([localeLabel, r.displayType, r.tally.summary])
          }
          // Totals row
          rows.append(["", "", ""])
          rows.append([bold("Total"), "", total.summary])

          Table.print(headers: ["Locale", "Display Type", "Result"], rows: rows)
          if let skippedNote { print(skippedNote) }

          // A partial upload must not look like success to scripts/workflows.
          throw ExitCode.failure
        }
      }
    }

    // MARK: - Download

    struct Download: AsyncParsableCommand {
      static let configuration = CommandConfiguration(
        abstract: "Download screenshots and app preview videos to a folder."
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Option(name: .long, help: "Output folder path. Defaults to <bundle-id>-media.")
      var folder: String?

      @Option(name: .long, help: "Comma-separated locales to download (e.g. en-US,tr). Defaults to all.")
      var locale: String?

      @Option(name: .long, help: "Version string (e.g. 2.1.0). Defaults to the version that can be edited (asked when several platforms have one), else the latest.")
      var version: String?

      @OptionGroup var platformOption: PlatformOption

      @Flag(name: .long, help: "Delete the folder's other files once everything is downloaded (listed and confirmed first).")
      var clean = false

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts. A folder that already holds files is merged into, unless --clean.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        let client = try ClientFactory.makeClient()
        let app = try await findApp(bundleID: bundleID, client: client)
        let appVersion = try await findVersion(
          appID: app.id, versionString: version, platform: try platformOption.parsed(), client: client)

        let versionString = appVersion.attributes?.versionString ?? "unknown"
        let versionState = appVersion.attributes?.appVersionState.map { formatState($0) } ?? "unknown"
        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Version: \(versionString)")
        print("State:   \(versionState)")
        print()

        let fm = FileManager.default

        var screenshotCount = 0
        var previewCount = 0
        var failureCount = 0

        let wanted = self.locale.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }) }
        let plan = try await MediaDownload.plan(versionID: appVersion.id, locales: wanted, client: client)
        if let missing = wanted?.subtracting(plan.map { $0.locale.lowercased() }), !missing.isEmpty {
          throw ValidationError("Locale not on this version: \(missing.sorted().joined(separator: ", ")).")
        }
        let planned = plan.flatMap { locale, sets in sets.flatMap { set in set.files.map { "\(locale)/\(set.folder)/\($0.fileName)" } } }
        // With nothing to download, a folder isn't touched or asked about.
        var target: (folder: MediaDownloadFolder, clean: Bool)?
        if !planned.isEmpty {
          target = try MediaDownloadFolder.settle(path: folder ?? "\(bundleID)-media", planned: planned, clean: clean)
          guard target != nil else {
            cancelled()
            return
          }
        }
        let outputFolder = target?.folder.path ?? ""
        for (locale, sets) in plan {
          for set in sets {
            if set.skippedVideos > 0 {
              print("[\(localeName(locale))] \(set.folder): skipped a video (App Store Connect gives no download URL for library videos).")
            }
            guard !set.files.isEmpty else { continue }
            let setFolder = "\(outputFolder)/\(locale)/\(set.folder)"
            try fm.createDirectory(atPath: setFolder, withIntermediateDirectories: true)
            print("[\(localeName(locale))] \(set.folder):")
            for (i, file) in set.files.enumerated() {
              let label = set.kind == .previews ? "Preview   " : "Screenshot "
              print("  \(label)\(i + 1)/\(set.files.count): \(file.fileName)... ", terminator: "")
              fflush(stdout)
              do {
                try await MediaDownload.download(file, to: URL(fileURLWithPath: "\(setFolder)/\(file.fileName)"))
                print("Done.")
                if set.kind == .previews { previewCount += 1 } else { screenshotCount += 1 }
              } catch {
                print("Failed: \(describeError(error))")
                failureCount += 1
              }
            }
          }
        }

        // Final summary
        print()
        let total = screenshotCount + previewCount
        if total == 0 && failureCount > 0 {
          print("Every one of the \(failureCount) file\(failureCount == 1 ? "" : "s") failed to download.")
          throw ExitCode.failure
        } else if total == 0 {
          print("No media found for this version.")
        } else if failureCount == 0 {
          if let target, target.clean, !target.folder.others.isEmpty {
            try target.folder.removeOthers()
            print("Deleted \(target.folder.others.count) other file\(target.folder.others.count == 1 ? "" : "s").")
          }
          print(
            "Downloaded \(screenshotCount) screenshot\(screenshotCount == 1 ? "" : "s") and \(previewCount) preview\(previewCount == 1 ? "" : "s") to \(outputFolder)"
          )
        } else {
          print(
            "Done. \(total) succeeded, \(failureCount) failed. Output: \(outputFolder)")
          if target?.clean == true { print("The folder's other files were not deleted: not everything was downloaded.") }
          throw ExitCode.failure
        }
      }
    }

    // MARK: - Verify

    struct Verify: AsyncParsableCommand {
      static let configuration = CommandConfiguration(
        abstract: "Check processing status of all screenshots and previews, optionally retry stuck items."
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Option(name: .long, help: "Version string (e.g. 2.1.0). Defaults to the version that can be edited (asked when several platforms have one), else the latest.")
      var version: String?

      @OptionGroup var platformOption: PlatformOption

      @Argument(help: "Path to the media folder or zip file for retrying stuck uploads.",
                completion: .file(extensions: ["zip", "tar", "tgz", "tar.gz"]))
      var folder: String?

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        let ascClient = try ClientFactory.makeClient()
        let app = try await findApp(bundleID: bundleID, client: ascClient)
        let appVersion = try await findVersion(
          appID: app.id, versionString: version, platform: try platformOption.parsed(), client: ascClient)

        let versionString = appVersion.attributes?.versionString ?? "unknown"
        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Version: \(versionString)")
        // The version's state too, as upload shows it: findVersion can fall back to the live version.
        print("State:   \(appVersion.attributes?.appVersionState.map { formatState($0) } ?? "unknown")")
        print()

        // Fetch all media status
        let items = try await fetchAllMediaStatus(versionID: appVersion.id, client: ascClient)

        if items.isEmpty {
          print("No media found for this version.")
          return
        }

        // Print status and get counts
        let (total, stuck) = printMediaStatus(items)
        // A zip or tar is unpacked first, as for upload and prune (the help promised it).
        let plan = try folder.map { try scanMediaFolder(at: resolveFolder($0, prompt: "Select media folder")) }

        // Placements keep their creation order and can't be retried one by one, so check them
        // against the folder: a set holding the folder's files in another order is put in file
        // order with one request; one with other files needs `media upload --replace`.
        if let plan {
          let differing = placementSetsDifferingFromFolder(items, plan: plan)
          let misordered = differing.filter { $0.order != nil }
          let mismatched = differing.filter { $0.order == nil }
          if !differing.isEmpty { print() }
          for set in misordered { print(yellow("⚠ \(set.label): placed in another order than the folder's files.")) }
          for set in mismatched { print(yellow("⚠ \(set.label): files differ from the folder.")) }
          if !misordered.isEmpty,
            confirm("Put \(misordered.count == 1 ? "it" : "these \(misordered.count)") in file order? [y/N] ")
          {
            for set in misordered {
              guard let order = set.order else { continue }
              let done: Void? = try await unlessDryRunStopped {
                try await AssetLibrary.reorder(
                  placementIDs: order.placementIDs, group: order.group, on: .versionLocalization(order.localizationID),
                  client: ascClient)
              }
              if done != nil { print(green("Reordered") + " \(set.label).") }
            }
          }
          if !mismatched.isEmpty {
            print("Run `media upload` with --replace to place them again from the folder.")
          }
        }

        if stuck == 0 {
          print()
          print("All \(total) media item\(total == 1 ? "" : "s") complete.")
          return
        }

        print()
        print("\(total - stuck) of \(total) complete, \(stuck) not complete.")
        // Asset library items (iPhone Duo, header, search results) can't be retried one by one:
        // most are still processing (videos read Pending for a while), and the rest are replaced
        // with media upload.
        let pendingPlacements = items.filter { !$0.isComplete && $0.isPlacement }.count
        if pendingPlacements > 0 {
          print("\(pendingPlacements) asset library item\(pendingPlacements == 1 ? " is" : "s are") still processing; check again later, or replace \(pendingPlacements == 1 ? "it" : "them") with `media upload` if \(pendingPlacements == 1 ? "it stays" : "they stay") stuck.")
        }
        // Exit 0 only when everything is complete, so a script can gate on it.
        guard stuck > pendingPlacements else { throw ExitCode.failure }

        // Without a media folder, just show status
        guard let plan else {
          print("Pass the media folder (ascelerate apps media verify <bundle-id> <folder>) to retry stuck uploads.")
          throw ExitCode.failure
        }

        // Build local file index from the folder
        let fileIndex = buildLocalFileIndex(from: plan)

        // Match stuck items to local files
        let stuckItems = items.filter { !$0.isComplete && !$0.isPlacement }
        var matchedRetries: [(MediaItemStatus, String)] = []  // (item, localFilePath)
        var unmatchedCount = 0

        let namesBySet = Dictionary(grouping: items.filter { !$0.isPlacement }, by: \.setID)
          .mapValues { $0.sorted { $0.position < $1.position }.map(\.fileName) }
        for item in stuckItems {
          let files = fileIndex["\(item.locale.lowercased())/\(item.displayTypeName)/\(item.isScreenshot ? "screenshot" : "preview")"] ?? []
          if let index = matchingFile(forItemAt: item.position - 1, in: namesBySet[item.setID] ?? [], files: files.map(\.fileName)) {
            matchedRetries.append((item, files[index].path))
          } else {
            print("[\(localeName(item.locale))] \(item.displayTypeName) #\(item.position) (\(item.fileName)): no local file is clearly this one.")
            unmatchedCount += 1
          }
        }

        if matchedRetries.isEmpty {
          print("No matching local files found for stuck items.")
          throw ExitCode.failure
        }

        if unmatchedCount > 0 {
          print("\(unmatchedCount) stuck item\(unmatchedCount == 1 ? "" : "s") have no matching local file and will be skipped.")
        }

        print()
        guard confirm("Retry \(matchedRetries.count) stuck item\(matchedRetries.count == 1 ? "" : "s")? [y/N] ") else {
          cancelled()
          return
        }
        print()

        var successCount = 0
        var failureCount = 0
        var notSent = 0

        // Track each set's current ID order across retries — when a set has more
        // than one stuck item, later reorders must reference the replacement IDs
        // from earlier retries, not the deleted originals in the initial snapshot.
        // An item deleted and not uploaded again leaves its place empty (nil), so its ID isn't sent.
        var orderBySet: [String: [String?]] = [:]
        func setPlace(of item: MediaItemStatus, to id: String?) {
          var order = orderBySet[item.setID] ?? item.allIDsInSet
          order[item.position - 1] = id
          orderBySet[item.setID] = order
        }
        func reorderedIDs(for item: MediaItemStatus, replacingWith newID: String) -> [String] {
          setPlace(of: item, to: newID)
          return (orderBySet[item.setID] ?? []).compactMap(\.self)
        }

        for (item, localPath) in matchedRetries {
          print("[\(localeName(item.locale))] \(item.displayTypeName) #\(item.position): ", terminator: "")
          fflush(stdout)

          do {
            // Delete the stuck item
            print("Deleting... ", terminator: "")
            fflush(stdout)
            if item.isScreenshot {
              try await ClassicMedia.deleteScreenshot(item.mediaID, client: ascClient)
            } else {
              try await ClassicMedia.deletePreview(item.mediaID, client: ascClient)
            }
            setPlace(of: item, to: nil)

            // Upload replacement
            print("Uploading... ", terminator: "")
            fflush(stdout)

            let file = try MediaFile(readingFrom: localPath)
            if item.isScreenshot {
              let newID = try await ClassicMedia.uploadScreenshot(file, setID: item.setID, client: ascClient)

              // Reorder to restore original position
              print("Reordering... ", terminator: "")
              fflush(stdout)
              try await ClassicMedia.reorderScreenshots(
                setID: item.setID, ids: reorderedIDs(for: item, replacingWith: newID), client: ascClient)
            } else {
              let newID = try await ClassicMedia.uploadPreview(file, setID: item.setID, client: ascClient)

              // Reorder to restore original position
              print("Reordering... ", terminator: "")
              fflush(stdout)
              try await ClassicMedia.reorderPreviews(
                setID: item.setID, ids: reorderedIDs(for: item, replacingWith: newID), client: ascClient)
            }

            print("Done.")
            successCount += 1
          } catch where ASCDryRunStop.from(error) != nil {
            print("not sent (dry run)")
            notSent += 1
          } catch {
            print("Failed: \(describeError(error))")
            failureCount += 1
          }
        }
        if notSent > 0 && failureCount == 0 {
          print()
          print("Dry run complete. \(notSent) stuck item\(notSent == 1 ? "" : "s") would be retried; no writes were sent.")
          return
        }

        // Re-verify
        print()
        print("Re-verifying...")
        print()

        let updatedItems = try await fetchAllMediaStatus(versionID: appVersion.id, client: ascClient)
        let (newTotal, newStuck) = printMediaStatus(updatedItems)

        print()
        if newStuck == 0 {
          print("All \(newTotal) media item\(newTotal == 1 ? "" : "s") complete.")
        } else {
          print("\(newTotal - newStuck) of \(newTotal) complete, \(newStuck) still stuck.")
        }

        if failureCount > 0 {
          print("\(successCount) retried successfully, \(failureCount) failed.")
        }
        if failureCount > 0 || newStuck > 0 { throw ExitCode.failure }
      }
    }

    // MARK: - Remove

    struct Remove: AsyncParsableCommand {
      static let configuration = CommandConfiguration(
        abstract: "Remove asset library images and videos (header, search results, iPhone Duo) from a version.",
        discussion: """
          Removes one kind of asset library item from the version's localizations:
          PRODUCT_PAGE_HEADER or APP_STORE_SEARCH_RESULTS (image or video), or
          APP_IPHONE_DUO screenshots (--previews: its app previews). A removed image or
          video is also deleted from the app's asset library when nothing uses it any
          more: no placement on any version (old ones included), custom product page or
          event, and never reviewed.
          """
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Argument(help: "What to remove: PRODUCT_PAGE_HEADER, APP_STORE_SEARCH_RESULTS or APP_IPHONE_DUO.",
                completion: .list(AssetLibrary.slots.keys.sorted()))
      var kind: String

      @Option(name: .long, help: "Comma-separated locales (e.g. en-US,tr). Defaults to all of the version's locales.")
      var locale: String?

      @Flag(name: .long, help: "Remove the iPhone Duo app previews instead of its screenshots (APP_IPHONE_DUO only).")
      var previews = false

      @Option(name: .long, help: "Version string (e.g. 2.1.0). Defaults to the version that can be edited (asked when several platforms have one), else the latest.")
      var version: String?

      @OptionGroup var platformOption: PlatformOption

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        guard let slot = AssetLibrary.slots[kind.uppercased()] else {
          throw ValidationError("Unknown kind '\(kind)'. Valid values: \(AssetLibrary.slots.keys.sorted().joined(separator: ", "))")
        }
        // A header or search results video shares its image's placement type; Duo previews don't.
        let placementType = previews ? slot.videoPlacementType : slot.placementType
        guard let placementType, !previews || placementType != slot.placementType else {
          throw ValidationError("--previews only applies to APP_IPHONE_DUO.")
        }
        let what = previews ? "\(kind.uppercased()) preview" : kind.uppercased()
        let client = try ClientFactory.makeClient()
        let app = try await findApp(bundleID: bundleID, client: client)
        let appVersion = try await findVersion(
          appID: app.id, versionString: version, platform: try platformOption.parsed(), client: client)

        let wanted = locale.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }) }
        let localizations = try await client.appStoreVersionsAppStoreVersionLocalizationsGetToManyRelated(
          path: .init(id: appVersion.id), query: .init(limit: 200)
        ).ok.body.json.data
          .compactMap { loc in loc.attributes?.locale.map { (locale: $0, id: loc.id) } }
          .sorted { $0.locale < $1.locale }
        if let wanted {
          let missing = wanted.subtracting(localizations.map { $0.locale.lowercased() })
          if !missing.isEmpty {
            throw ValidationError("Locale not on this version: \(missing.sorted().joined(separator: ", ")).")
          }
        }

        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Version: \(appVersion.attributes?.versionString ?? "unknown")")
        // The version's state too, as upload shows it: findVersion can fall back to the live version.
        print("State:   \(appVersion.attributes?.appVersionState.map { formatState($0) } ?? "unknown")")
        print()

        // Listed with their images or videos, so removing one doesn't read it again.
        var targets: [(locale: String, placementIDs: [String], assets: [AssetLibrary.Asset?])] = []
        for loc in localizations where wanted?.contains(loc.locale.lowercased()) ?? true {
          let placed = try await AssetLibrary.placementsWithMedia(
            on: .versionLocalization(loc.id), type: placementType, group: slot.group, client: client)
          if !placed.isEmpty { targets.append((loc.locale, placed.map(\.placement.id), placed.map(AssetLibrary.asset(of:)))) }
        }
        guard !targets.isEmpty else {
          print("No \(what)s on this version\(wanted == nil ? "" : " for those locales").")
          return
        }
        for target in targets {
          print("[\(localeName(target.locale))] \(target.placementIDs.count) item\(target.placementIDs.count == 1 ? "" : "s")")
        }
        let total = targets.reduce(0) { $0 + $1.placementIDs.count }
        print()
        guard confirm("Remove \(total) \(what)\(total == 1 ? "" : "s") from \(targets.count) locale\(targets.count == 1 ? "" : "s")? [y/N] ") else {
          cancelled()
          return
        }
        print()

        var removed = 0
        var deletedImages = 0
        var failures = 0
        for target in targets {
          print("[\(localeName(target.locale))] ", terminator: "")
          fflush(stdout)
          var localeRemoved = 0
          do {
            for (placementID, asset) in zip(target.placementIDs, target.assets) {
              // A placement listed without its asset (capped includes) has it read again.
              if try await AssetLibrary.removePlacement(id: placementID, asset: asset.map { .some($0) }, client: client) { deletedImages += 1 }
              localeRemoved += 1
            }
            print(ClientFactory.isDryRun ? "Not sent (dry run)." : "Removed \(localeRemoved).")
          } catch {
            print("Failed: \(describeError(error))")
            failures += target.placementIDs.count - localeRemoved
          }
          removed += localeRemoved
        }

        print()
        if ClientFactory.isDryRun {
          print("Dry run complete. \(removed) item\(removed == 1 ? "" : "s") would be removed; no writes were sent.")
        } else {
          success("Removed", "\(removed) item\(removed == 1 ? "" : "s"); deleted \(deletedImages) unused from the asset library.")
        }
        if failures > 0 {
          throw ExitCode.failure
        }
      }
    }

    // MARK: - Library

    struct Library: AsyncParsableCommand {
      static let unfinished = "UNFINISHED_UPLOADS"

      static let configuration = CommandConfiguration(
        abstract: "Show the app's asset library images and delete the ones nothing uses.",
        discussion: """
          Versions share asset library images, and old versions keep theirs, so most
          images stay placed somewhere. An image is unused when it has no placement on
          any version (old ones included), custom product page or event, which happens
          when a placement is removed (e.g. by uploads from before ascelerate cleaned up). With
          --delete-unused, the unused images that never went through App Review are
          listed and, after confirmation, deleted. Images that were ever reviewed are
          never deleted.

          --only narrows the list to images that fit the given kinds, judged by the asset
          library spec each was uploaded for: PRODUCT_PAGE_HEADER, APP_STORE_SEARCH_RESULTS,
          APP_IPHONE_DUO, screenshot display types such as APP_IPHONE_67 and
          APP_IPAD_PRO_3GEN_129 (sizes from App Store Connect's asset library specs), or
          UNFINISHED_UPLOADS for images whose file never arrived. Images less than an
          hour old are always kept, since an upload in progress may be placing them.
          """
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Option(name: .long, help: "Only images that fit these kinds (comma-separated): PRODUCT_PAGE_HEADER, APP_STORE_SEARCH_RESULTS, APP_IPHONE_DUO, UNFINISHED_UPLOADS or a screenshot display type (APP_IPHONE_67, ...).")
      var only: String?

      @Flag(name: .long, help: "Delete the unused, never-reviewed images after listing them.")
      var deleteUnused = false

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        let onlyKinds = try only.map { list in
          try list.split(separator: ",").map { name in
            let kind = name.trimmingCharacters(in: .whitespaces).uppercased()
            guard AssetLibrary.slots[kind] != nil || AssetLibrary.displayTypeGroups[kind] != nil || kind == Self.unfinished else {
              let valid = AssetLibrary.slots.keys.sorted() + [Self.unfinished] + AssetLibrary.displayTypeGroups.keys.sorted()
              throw ValidationError("Unknown kind '\(kind)'. Valid values: \(valid.joined(separator: ", "))")
            }
            return kind
          }
        }
        let client = try ClientFactory.makeClient()
        // What each --only kind accepts: the spec IDs of its placement types and groups.
        var onlyMatchers: [@Sendable (LibraryEntry) -> Bool]?
        if let onlyKinds {
          let specIDs = onlyKinds.contains { $0 != Self.unfinished } ? try await AssetLibrary.specIDs(client: client) : [:]
          onlyMatchers = onlyKinds.map { kind in
            if kind == Self.unfinished {
              // Never finished uploading: still awaiting its file.
              return { !$0.hasFile }
            }
            let accepted = (AssetLibrary.placementTargets(ofKind: kind) ?? []).reduce(into: Set<String>()) {
              $0.formUnion(specIDs["\($1.type)|\($1.group)"] ?? [])
            }
            return { $0.specID.map(accepted.contains) ?? false }
          }
        }
        let app = try await findApp(bundleID: bundleID, client: client)
        let libraryID = try await AssetLibrary.libraryID(appID: app.id, client: client)
        let images = try await AssetLibrary.images(libraryID: libraryID, client: client)
        let videos = try await AssetLibrary.videos(libraryID: libraryID, client: client)
        let entries = images.map(LibraryEntry.init) + videos.map(LibraryEntry.init)

        // An asset whose placements didn't come back counts as placed.
        let placed = entries.filter { $0.isPlaced != false }
        let unplaced = entries.filter { $0.isPlaced == false }
        // An upload in progress reserves its files before placing them, so recent ones can look
        // unused for a moment; leave anything younger than an hour alone.
        let cutoff = Date().addingTimeInterval(-3600)
        let unplacedUnused = unplaced.filter(\.isUnused)
        let allUnused = unplacedUnused.filter { ($0.created ?? .distantFuture) < cutoff }
        let unused = allUnused
          .filter { entry in onlyMatchers.map { $0.contains { $0(entry) } } ?? true }
          .sorted { ($0.created ?? .distantPast) < ($1.created ?? .distantPast) }

        func files(_ count: Int) -> String { "\(count) file\(count == 1 ? "" : "s")" }
        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Library: \(images.count) image\(images.count == 1 ? "" : "s"), \(videos.count) video\(videos.count == 1 ? "" : "s") (\(placed.count) placed, \(unplaced.count) unplaced)")
        let reviewed = unplaced.count - unplacedUnused.count
        if reviewed > 0 {
          print("         \(files(reviewed)) unplaced but reviewed, kept.")
        }
        let recent = unplacedUnused.count - allUnused.count
        if recent > 0 {
          print("         \(files(recent)) unplaced but less than an hour old, kept (an upload may be placing \(recent == 1 ? "it" : "them")).")
        }
        if let only, allUnused.count > unused.count {
          print("         \(files(allUnused.count - unused.count)) unused, left out by --only \(only.uppercased()).")
        }
        guard !unused.isEmpty else {
          print()
          print("No unused files\(only == nil ? "" : " of those kinds").")
          return
        }
        print()
        print("Unused (no placement, never reviewed):")
        Table.print(
          headers: ["File", "Size", "State", "Category", "Created"],
          rows: unused.map { entry in
            [
              entry.fileName ?? "—", entry.size ?? "—", formatState(entry.state),
              entry.category.map { formatState($0) } ?? "—", entry.created.map(formatDate) ?? "—",
            ]
          })

        guard deleteUnused else {
          print()
          print("Run with --delete-unused to delete them.")
          return
        }
        print()
        guard confirm("Delete \(unused.count) unused file\(unused.count == 1 ? "" : "s")? [y/N] ") else {
          cancelled()
          return
        }

        // Each image is checked again right before its delete, eight at a time. On a terminal a
        // counter shows progress (not under dry run, whose stopped requests show it and would
        // interleave with it); failures are listed as they happen.
        let showsCounter = isTerminal && !ClientFactory.isDryRun
        var deleted = 0
        var failures = 0
        var finished = 0
        var rateLimited = false
        var remaining = unused.makeIterator()
        await withTaskGroup(of: (name: String, outcome: Result<Bool?, any Error>).self) { group in
          func addNext() {
            guard !rateLimited, let entry = remaining.next() else { return }
            group.addTask {
              let name = entry.fileName ?? entry.asset.id
              do {
                return (name, .success(try await unlessDryRunStopped {
                  try await AssetLibrary.deleteIfUnused(entry.asset, client: client)
                }))
              } catch {
                return (name, .failure(error))
              }
            }
          }
          for _ in 0..<8 { addNext() }
          for await (name, outcome) in group {
            finished += 1
            switch outcome {
              case .success(let wasDeleted): if wasDeleted == true { deleted += 1 }
              case .failure(let error):
                failures += 1
                if showsCounter { print("\r\u{1B}[K", terminator: "") }
                // A 429 gets here only when waiting for the hourly limit was capped: stop
                // starting new deletes instead of failing the rest one by one.
                if ASCError.from(error)?.statusCode == 429 {
                  if !rateLimited { print("Hourly API limit reached; stopping.") }
                  rateLimited = true
                } else {
                  print("\(name): \(describeError(error))")
                }
            }
            if showsCounter {
              print("\r\u{1B}[KDeleting... \(finished)/\(unused.count)", terminator: "")
              fflush(stdout)
            }
            addNext()
          }
        }
        if showsCounter { print("\r\u{1B}[K", terminator: "") }
        print()
        if ClientFactory.isDryRun {
          print("Dry run complete. \(unused.count) file\(unused.count == 1 ? "" : "s") would be deleted; no writes were sent.")
        } else {
          success("Deleted", "\(deleted) unused file\(deleted == 1 ? "" : "s") from the asset library.")
        }
        if rateLimited {
          let left = unused.count - deleted
          print("\(left) file\(left == 1 ? " was" : "s were") not deleted because of App Store Connect's hourly API limit; run the command again later.")
        }
        if failures > 0 {
          throw ExitCode.failure
        }
      }
    }

    // MARK: - Prune

    struct Prune: AsyncParsableCommand {
      static let configuration = CommandConfiguration(
        abstract: "Delete server screenshot/preview sets that have no matching local folder.",
        discussion: """
          Compares the version's screenshot and app preview sets against a local media
          folder and deletes the sets with no corresponding locale/display-type folder —
          e.g. stale sets for screen sizes you no longer ship (`--replace` on upload
          never touches those). Locales without a local display type folder for the
          version's platform are left untouched.
          """
      )

      @Argument(help: "The bundle identifier of the app.",
                completion: appAliasCompletion)
      var bundleID: String

      @Argument(help: "Path to the media folder (same structure as upload).")
      var folder: String?

      @Option(name: .long, help: "Version string (e.g. 2.1.0). Defaults to the version that can be edited (asked when several platforms have one), else the latest.")
      var version: String?

      @OptionGroup var platformOption: PlatformOption

      @Flag(name: .shortAndLong, help: "Skip confirmation prompts.")
      var yes = false

      func run() async throws {
        if yes { autoConfirm = true }
        let folderPath = try resolveFolder(folder, prompt: "Select media folder")
        let rawPlan = try scanMediaFolder(at: folderPath)

        guard !rawPlan.locales.isEmpty else {
          throw ValidationError(
            "No media files found in '\(expandPath(folderPath))' — refusing to prune against an empty folder.")
        }

        let ascClient = try ClientFactory.makeClient()
        let app = try await findApp(bundleID: bundleID, client: ascClient)
        let appVersion = try await findVersion(
          appID: app.id, versionString: version, platform: try platformOption.parsed(), client: ascClient)
        let versionString = appVersion.attributes?.versionString ?? "unknown"
        let versionPlatform = appVersion.attributes?.platform.flatMap(Platform.init(rawValue:))

        let (plan, _) = filterPlan(rawPlan, platform: versionPlatform)
        guard !plan.locales.isEmpty else {
          throw ValidationError(
            "No media in '\(expandPath(folderPath))' matches this \(versionPlatform.map { formatState($0.rawValue) } ?? "?") version's platform.")
        }

        let local = localSetTypes(in: expandPath(folderPath), platform: versionPlatform)

        struct OrphanSet {
          let locale: String
          let typeName: String
          let kind: String
          let setID: String
          let isScreenshot: Bool
          let assetCount: Int
          /// The localization, for the set's library assets (cleaned up as `--replace` does).
          let localizationID: String
        }
        var orphans: [OrphanSet] = []
        var skippedLocales: [String] = []

        let locsResponse = try await ascClient.appStoreVersionsAppStoreVersionLocalizationsGetToManyRelated(
          path: .init(id: appVersion.id), query: .init(limit: 200)
        ).ok.body.json
        for loc in locsResponse.data {
          guard let locale = loc.attributes?.locale else { continue }
          let key = locale.lowercased()
          // A locale without a display type folder of this platform isn't managed by this folder:
          // leave it alone.
          guard let localTypes = local[key] else {
            skippedLocales.append(locale)
            continue
          }

          for set in try await LocalizationMedia.screenshotSets(on: .versionLocalization(loc.id), client: ascClient) {
            // Display types the classic API can't create (APP_IPHONE_DUO, placed through the asset
            // library) are not managed by a media folder — never offer to delete them.
            guard let raw = set.attributes?.screenshotDisplayType,
                  ASCEnum.ScreenshotDisplayType(rawValue: raw) != nil else { continue }
            if !localTypes.screenshots.contains(raw) {
              let assets = try await LocalizationMedia.screenshots(setID: set.id, client: ascClient)
              orphans.append(OrphanSet(
                locale: locale, typeName: raw, kind: "Screenshots",
                setID: set.id, isScreenshot: true, assetCount: assets.count, localizationID: loc.id))
            }
          }

          for set in try await LocalizationMedia.previewSets(on: .versionLocalization(loc.id), client: ascClient) {
            guard let raw = set.attributes?.previewType, ASCEnum.PreviewType(rawValue: raw) != nil else { continue }
            if !localTypes.previews.contains(raw) {
              let assets = try await LocalizationMedia.previews(setID: set.id, client: ascClient)
              orphans.append(OrphanSet(
                locale: locale, typeName: raw, kind: "Previews",
                setID: set.id, isScreenshot: false, assetCount: assets.count, localizationID: loc.id))
            }
          }
        }

        if !skippedLocales.isEmpty {
          print("Skipping locale\(skippedLocales.count == 1 ? "" : "s") with no local display type folder for this platform: \(skippedLocales.sorted().joined(separator: ", "))")
          print()
        }

        guard !orphans.isEmpty else {
          print("Nothing to prune — every server set has a matching local folder.")
          return
        }

        let totalAssets = orphans.reduce(0) { $0 + $1.assetCount }
        print("App:     \(app.attributes?.name ?? bundleID)")
        print("Version: \(versionString) (\(versionPlatform.map { formatState($0.rawValue) } ?? "—"))")
        // The version's state too, as upload shows it: findVersion can fall back to the live version.
        print("State:   \(appVersion.attributes?.appVersionState.map { formatState($0) } ?? "unknown")")
        print()
        print("Server sets with no matching local folder:")
        print()
        Table.print(
          headers: ["Locale", "Display Type", "Kind", "Assets"],
          rows: orphans.map { [localeName($0.locale), $0.typeName, $0.kind, "\($0.assetCount)"] })
        print()
        print(yellow("⚠ Deleting a set permanently removes it and its assets from this version."))
        // Said before the answer (Kerem, 2026-11-26): the files go from the library too.
        print("  Their images and videos are also deleted from the app's asset library when nothing else uses them and they never went through App Review.")
        print()
        guard confirm(
          "Delete \(orphans.count) set\(orphans.count == 1 ? "" : "s") (\(totalAssets) asset\(totalAssets == 1 ? "" : "s")) and their unused library files? [y/N] ")
        else {
          cancelled()
          return
        }
        print()

        var deleted = 0
        var failed = 0
        var notSent = 0
        for orphan in orphans {
          do {
            // The set's library images or videos, read before it goes and deleted after it when
            // nothing else uses them, as `--replace` does (not under dry run).
            let assets = ClientFactory.isDryRun ? [] : try await AssetLibrary.classicSetAssets(
              localizationID: orphan.localizationID, displayType: orphan.isScreenshot ? orphan.typeName : "APP_\(orphan.typeName)",
              type: orphan.isScreenshot ? .appScreenshot : .appPreview, client: ascClient)
            if orphan.isScreenshot {
              try await ClassicMedia.deleteScreenshotSet(orphan.setID, client: ascClient)
            } else {
              try await ClassicMedia.deletePreviewSet(orphan.setID, client: ascClient)
            }
            print("  OK   [\(orphan.locale)] \(orphan.typeName) (\(orphan.kind.lowercased()))")
            await cleanUpLibrary(assets, orphan.isScreenshot ? "screenshot" : "preview", client: ascClient)
            deleted += 1
          } catch where ASCDryRunStop.from(error) != nil {
            print("  DRY  [\(orphan.locale)] \(orphan.typeName) — not sent (dry run)")
            notSent += 1
          } catch {
            print("  FAIL [\(orphan.locale)] \(orphan.typeName) — \(describeError(error))")
            failed += 1
          }
        }

        print()
        if notSent > 0 {
          print("Dry run complete. \(notSent) set\(notSent == 1 ? "" : "s") would be deleted.")
          return
        }
        success("Pruned", "\(deleted) set\(deleted == 1 ? "" : "s").")
        if failed > 0 {
          print("\(failed) set\(failed == 1 ? "" : "s") failed to delete.")
          throw ExitCode.failure
        }
      }
    }
  }
}

// MARK: - VerifyMedia Helpers

private struct MediaItemStatus {
  let locale: String
  let displayTypeName: String
  let position: Int        // 1-based
  let fileName: String
  let state: String
  let isComplete: Bool
  let isScreenshot: Bool
  /// An asset library placement (iPhone Duo, header, search results), which the classic retry
  /// can't redo.
  var isPlacement = false
  /// A placement's localization and placement group, for reordering it.
  var localizationID = ""
  var placementGroup = ""
  let setID: String
  let mediaID: String
  let allIDsInSet: [String]
}

private func fetchAllMediaStatus(versionID: String, client: ASCClient) async throws -> [MediaItemStatus] {
  let locsResponse = try await client.appStoreVersionsAppStoreVersionLocalizationsGetToManyRelated(
    path: .init(id: versionID), query: .init(limit: 200)
  ).ok.body.json

  @Sendable func item(locale: String, displayTypeName: String, position: Int, fileName: String?, state: String?,
            isScreenshot: Bool, setID: String, mediaID: String, allIDs: [String]) -> MediaItemStatus {
    MediaItemStatus(
      locale: locale,
      displayTypeName: displayTypeName,
      position: position,
      fileName: fileName ?? "unknown",
      state: state.map { formatState($0) } ?? "unknown",
      isComplete: state == "COMPLETE",
      isScreenshot: isScreenshot,
      setID: setID,
      mediaID: mediaID,
      allIDsInSet: allIDs
    )
  }

  // Languages four at a time, in their order. Per language: one listing of every placement, one
  // of the screenshot sets and one of the preview sets with their media included; the library
  // folders' placements are read with their files only where the listing has some.
  let perLocale = try await boundedConcurrentMap(locsResponse.data, maxConcurrent: 4) { loc -> [MediaItemStatus] in
    guard let locale = loc.attributes?.locale else { return [] }
    var items: [MediaItemStatus] = []
    let everyPlacement = try await AssetLibrary.allPlacementsWithMedia(on: .versionLocalization(loc.id), client: client)
    let allPlacements = everyPlacement.map(\.placement)

    // Asset library placements. A finished placement reads ACTIVE (INACTIVE on old versions,
    // and the spec lists PARENT_* states); a video still processing reads PENDING (seen live,
    // not in the spec), and the spec also lists ASSET_PROCESSING and FAILED. Anything that isn't
    // finished counts as stuck.
    // A single slot's image or video shares one placement type; Duo previews have their own.
    let placementSets = AssetLibrary.slots.sorted(by: { $0.key < $1.key }).flatMap { name, slot in
      [(name, slot.placementType, slot.group, true)]
        + (slot.videoPlacementType.map { $0 == slot.placementType ? [] : [(name, $0, slot.group, false)] } ?? [])
    }
    for (displayTypeName, type, group, isScreenshot) in placementSets {
      // The placements come with their images or videos, for their file names; the group is read
      // again only when one came without its asset.
      var placed = everyPlacement.filter { $0.placement.attributes?.placementType == type.rawValue && $0.placement.attributes?.placementGroup == group }
      if placed.contains(where: { $0.image == nil && $0.video == nil }) {
        placed = try await AssetLibrary.placementsWithMedia(on: .versionLocalization(loc.id), type: type, group: group, client: client)
      }
      let placements = placed.map(\.placement)
      let fileNames = placed.map { $0.image?.attributes?.common.fileName ?? $0.video?.attributes?.common.fileName }
      for (i, placement) in placements.enumerated() {
        let state = placement.attributes?.state
        items.append(MediaItemStatus(
          locale: locale, displayTypeName: displayTypeName, position: i + 1,
          fileName: fileNames[i] ?? "unknown", state: state.map { formatState($0) } ?? "unknown",
          isComplete: state.map(isFinishedPlacement) ?? false,
          isScreenshot: isScreenshot, isPlacement: true, localizationID: loc.id, placementGroup: group,
          setID: "placements/\(loc.id)/\(type.rawValue)", mediaID: placement.id, allIDsInSet: placements.map(\.id)))
      }
    }

    // Screenshot sets
    for (set, screenshots) in try await LocalizationMedia.screenshotSetsWithScreenshots(localizationID: loc.id, client: client) {
      // Placement groups are listed from their placements above; once those are active, the
      // classic API lists the same screenshots in a set of its own (seen live 2026-10-07).
      guard let displayType = set.attributes?.screenshotDisplayType,
        AssetLibrary.slots[displayType] == nil
      else { continue }
      let allIDs = screenshots.map(\.id)
      // A classic screenshot is also an asset library placement, which can stay PENDING after
      // the screenshot reads COMPLETE (seen live 2026-10-09: 17 hours, and App Review refused
      // the version with ASSET_IN_POST_PROCESSING). The placements follow the set's order.
      var placementStates: [String?] = []
      if let group = AssetLibrary.displayTypeGroups[displayType] {
        let placements = allPlacements.filter {
          $0.attributes?.placementType == AssetLibrary.PlacementType.appScreenshot.rawValue && $0.attributes?.placementGroup == group
        }
        if placements.count == screenshots.count { placementStates = placements.map { $0.attributes?.state } }
      }
      for (i, screenshot) in screenshots.enumerated() {
        var entry = item(
          locale: locale, displayTypeName: displayType, position: i + 1,
          fileName: screenshot.attributes?.fileName, state: screenshot.attributes?.assetDeliveryState?.state,
          isScreenshot: true, setID: set.id, mediaID: screenshot.id, allIDs: allIDs)
        if entry.isComplete, i < placementStates.count, let placementState = placementStates[i],
          !isFinishedPlacement(placementState) {
          entry = MediaItemStatus(
            locale: entry.locale, displayTypeName: entry.displayTypeName, position: entry.position, fileName: entry.fileName,
            state: "\(formatState(placementState)) in the asset library", isComplete: false, isScreenshot: true,
            setID: entry.setID, mediaID: entry.mediaID, allIDsInSet: entry.allIDsInSet)
        }
        items.append(entry)
      }
    }

    // Preview sets
    for (set, previews) in try await LocalizationMedia.previewSetsWithPreviews(localizationID: loc.id, client: client) {
      // Library folders' previews (iPhone Duo) are listed from their placements above.
      guard let pvType = set.attributes?.previewType, AssetLibrary.slots["APP_\(pvType)"] == nil else { continue }
      let allIDs = previews.map(\.id)
      for (i, preview) in previews.enumerated() {
        items.append(item(
          locale: locale, displayTypeName: "APP_\(pvType)", position: i + 1,
          fileName: preview.attributes?.fileName, state: preview.attributes?.assetDeliveryState?.state,
          isScreenshot: false, setID: set.id, mediaID: preview.id, allIDs: allIDs))
      }
    }
    return items
  }

  return perLocale.flatMap { $0 }
}

/// Prints media status grouped by locale and display type.
/// Returns (total, stuck) counts.
@discardableResult
private func printMediaStatus(_ items: [MediaItemStatus]) -> (total: Int, stuck: Int) {
  // Group by locale, then by displayType+setID
  struct SetKey: Hashable {
    let locale: String
    let displayTypeName: String
    let setID: String
    let isScreenshot: Bool

    /// Preview sets share their display type's name; label them apart.
    var label: String { isScreenshot ? displayTypeName : "\(displayTypeName) (previews)" }
  }

  var grouped: [SetKey: [MediaItemStatus]] = [:]
  for item in items {
    let key = SetKey(locale: item.locale, displayTypeName: item.displayTypeName, setID: item.setID, isScreenshot: item.isScreenshot)
    grouped[key, default: []].append(item)
  }

  // Sort by locale, then display type
  let sortedKeys = grouped.keys.sorted {
    if $0.locale != $1.locale { return $0.locale < $1.locale }
    return $0.label < $1.label
  }

  var total = 0
  var stuck = 0

  for key in sortedKeys {
    let setItems = grouped[key]!
    total += setItems.count
    let setStuck = setItems.filter { !$0.isComplete }.count
    stuck += setStuck

    if setStuck == 0 {
      print("[\(localeName(key.locale))] \(key.label): \(setItems.count)/\(setItems.count) complete")
    } else {
      print("[\(localeName(key.locale))] \(key.label):")
      for item in setItems {
        let marker = item.isComplete ? "complete" : item.state
        print("  #\(item.position)  \(item.fileName)    \(marker)")
      }
    }
  }

  return (total, stuck)
}

/// A placement set (iPhone Duo screenshots or previews, a header or search results slot) that
/// differs from the folder's files for its locale and display type. When it holds exactly the
/// folder's files in another order, `order` puts them in file order.
private struct DifferingPlacementSet {
  let label: String
  var order: (placementIDs: [String], group: String, localizationID: String)?
}

private func placementSetsDifferingFromFolder(_ items: [MediaItemStatus], plan: MediaUploadPlan) -> [DifferingPlacementSet] {
  var sets: [DifferingPlacementSet] = []
  for localeMedia in plan.locales {
    for dt in localeMedia.displayTypes {
      guard let slot = AssetLibrary.slots[dt.folderName] else { continue }
      let label = "[\(localeName(localeMedia.locale))] \(dt.folderName)"
      func placed(screenshots: Bool?) -> [MediaItemStatus] {
        items.filter {
          $0.isPlacement && $0.locale.lowercased() == localeMedia.locale.lowercased() && $0.displayTypeName == dt.folderName
            && (screenshots == nil || $0.isScreenshot == screenshots)
        }.sorted { $0.position < $1.position }
      }
      // A single slot holds the folder's one file, image or video.
      if slot.isSingle {
        if placed(screenshots: nil).map(\.fileName) != (dt.screenshots + dt.previews).map(\.fileName) {
          sets.append(.init(label: label))
        }
        continue
      }
      // A set compares screenshots and previews on their own (an empty local part isn't compared,
      // as upload leaves it alone).
      for (isScreenshot, files) in [(true, dt.screenshots), (false, dt.previews)] where !files.isEmpty {
        let current = placed(screenshots: isScreenshot)
        let names = files.map(\.fileName)
        guard current.map(\.fileName) != names else { continue }
        var set = DifferingPlacementSet(label: label + (dt.previews.isEmpty || dt.screenshots.isEmpty ? "" : isScreenshot ? " screenshots" : " previews"))
        // Reorderable when the set holds each of the folder's files once.
        let byName = Dictionary(current.map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        if current.count == names.count, Set(names).count == names.count, byName.count == names.count,
          let first = current.first, names.allSatisfy({ byName[$0] != nil })
        {
          set.order = (names.compactMap { byName[$0]?.mediaID }, first.placementGroup, first.localizationID)
        }
        sets.append(set)
      }
    }
  }
  return sets
}

/// Builds a lookup from "locale/displayType/screenshot|preview" to the set's local files, in order.
private func buildLocalFileIndex(from plan: MediaUploadPlan) -> [String: [MediaFile]] {
  var index: [String: [MediaFile]] = [:]
  for localeMedia in plan.locales {
    for dt in localeMedia.displayTypes {
      // Locale lowercased so a local `pt-br/` folder still matches ASC's `pt-BR`.
      let key = "\(localeMedia.locale.lowercased())/\(dt.folderName)"
      index["\(key)/screenshot"] = dt.screenshots
      index["\(key)/preview"] = dt.previews
    }
  }
  return index
}

/// Which local file is the set's item at `position` (from 0), or nil when it isn't clear. By name
/// first: the item's own, or the one `media download` saves it under (`02_name.png`). By position
/// only when the set and the folder hold the same number of files, and the file there isn't
/// another item of the set by name.
func matchingFile(forItemAt position: Int, in set: [String], files: [String]) -> Int? {
  guard set.indices.contains(position) else { return nil }
  func named(_ name: String) -> [Int] {
    let exact = files.indices.filter { files[$0].lowercased() == name.lowercased() }
    guard exact.isEmpty else { return exact }
    return files.indices.filter { files[$0].replacing(/^\d+_/, with: "").lowercased() == name.lowercased() }
  }
  let matches = named(set[position])
  if matches.count == 1 { return matches[0] }
  // Several items or files of one name are told apart by position, as nothing else can.
  guard files.count == set.count else { return nil }
  if !matches.isEmpty { return matches.contains(position) ? position : nil }
  let isAnother = set.indices.contains { $0 != position && named(set[$0]).contains(position) }
  return isAnother ? nil : position
}

/// Deletes the library assets of the items a sync removed, when nothing else uses them. A failure
/// here leaves the set as uploaded (it isn't counted as the set failing) and says how to clean up.
func cleanUpLibrary(_ assets: [AssetLibrary.Asset], _ noun: String, client: ASCClient) async {
  guard !assets.isEmpty else { return }
  do {
    printDeletedLibraryAssets(try await AssetLibrary.deleteIfUnused(assets, client: client), noun)
  } catch {
    print("    " + AssetLibrary.cleanUpFailureNote("the unused library \(noun == "preview" ? "videos" : "images") weren't", error))
  }
}
