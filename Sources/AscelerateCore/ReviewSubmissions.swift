import ASCKit
import Foundation

/// An app's App Review submissions (`reviewSubmissions`): what went to App Review, its state, who
/// submitted and last changed it, and each item's review state. App Review's messages (rejection
/// reasons, replies) are only in App Store Connect; the API has no endpoint for them.
public enum ReviewSubmissions {
  /// Who submitted or last changed a submission.
  public struct Actor: Codable, Hashable, Sendable {
    /// `USER`, `API_KEY` or `APPLE`.
    public let type: String
    /// A user's first and last name.
    public let name: String?
    public let email: String?
    public let apiKeyID: String?
  }

  public struct Item: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    /// `READY_FOR_REVIEW`, `ACCEPTED`, `APPROVED`, `REJECTED` or `REMOVED`.
    public let state: String?
    /// What the item is, as its relationship is named: `appStoreVersion`, `inAppPurchaseVersion`,
    /// `subscriptionVersion`, `subscriptionGroupVersion`, `appEvent`, `appCustomProductPageVersion`,
    /// `appStoreVersionExperimentV2`, `appAssetLibraryImage`, `gameCenterAchievementVersion`…
    public let kind: String
    /// The app version string, or the product's or event's name, where the API gives one.
    public let name: String?
    /// An app version's platform (raw value).
    public let platform: String?
    /// An app version's build: version and build number ("2026.17 (20137)").
    public let build: String?
    /// An app version item's version ID (its appStoreVersion relationship); nil for other kinds.
    public var appStoreVersionID: String? = nil
    /// A product's version number and its state (in-app purchases, subscriptions, groups).
    public var productVersion: Int? = nil
    public var productVersionState: String? = nil
  }

  public struct Submission: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    /// Raw platform of the submission (`IOS`, `MAC_OS`…).
    public let platform: String?
    /// `READY_FOR_REVIEW` (a draft), `WAITING_FOR_REVIEW`, `IN_REVIEW`, `UNRESOLVED_ISSUES`,
    /// `CANCELING`, `COMPLETING` or `COMPLETE`.
    public let state: String?
    public let submittedDate: Date?
    public let submittedBy: Actor?
    public let lastUpdatedBy: Actor?
    public let items: [Item]
  }

  /// The app's submissions, newest first, with their items resolved (App Store Connect keeps the
  /// last ten completed ones from the past 180 days, plus any in progress). One request for the
  /// list, then one per submission for its items, and one per app version item for its build:
  /// for every submission by default; with `completedBuilds: false`, only for submissions not yet
  /// complete (a completed submission's version item then has `build` nil), which saves a request
  /// per completed version.
  public static func list(appID: String, completedBuilds: Bool = true, client: ASCClient) async throws -> [Submission] {
    let response = try await client.appsReviewSubmissionsGetToManyRelated(
      path: .init(id: appID),
      query: .init(limit: 50, include: [.submittedByActor, .lastUpdatedByActor])
    ).ok.body.json
    var actors: [String: Actor] = [:]
    for case .actors(let actor) in response.included ?? [] {
      actors[actor.id] = Actor(actor)
    }
    let actorsByID = actors
    let submissions = try await boundedConcurrentMap(response.data, maxConcurrent: 4) { submission in
      Submission(
        id: submission.id, platform: submission.attributes?.platform, state: submission.attributes?.state,
        submittedDate: submission.attributes?.submittedDate,
        submittedBy: submission.relationships?.submittedByActor?.data.flatMap { actorsByID[$0.id] },
        lastUpdatedBy: submission.relationships?.lastUpdatedByActor?.data.flatMap { actorsByID[$0.id] },
        items: try await items(
          submissionID: submission.id, builds: completedBuilds || submission.attributes?.state != "COMPLETE", client: client))
    }
    return submissions.sorted { ($0.submittedDate ?? .distantFuture) > ($1.submittedDate ?? .distantFuture) }
  }

  /// A submission's items, resolved to what they are. Product names cost one request per product
  /// item, an app version's build one per version, a custom product page's name one per page.
  /// `builds: false` leaves app version items' `build` nil, saving a request per version.
  public static func items(submissionID: String, builds: Bool = true, client: ASCClient) async throws -> [Item] {
    // 50 a page: each item includes what it is, and the included resources stop at 50.
    let pages = try await ASCPaging.allPages(next: { $0.links.next }) {
      try await client.reviewSubmissionsItemsGetToManyRelated(
      path: .init(id: submissionID),
      // An item's relationship is only filled in when its kind is included (naming it in
      // fields[reviewSubmissionItems] isn't enough), so every kind is.
      query: .init(
        fieldsAppStoreVersions: [.versionString, .platform], fieldsAppEvents: [.referenceName],
        fieldsInAppPurchaseVersions: [.version], fieldsSubscriptionVersions: [.version],
        fieldsSubscriptionGroupVersions: [.version],
        limit: 50,
        include: [
          .appStoreVersion, .appEvent, .inAppPurchaseVersion, .subscriptionVersion, .subscriptionGroupVersion,
          // Not the deprecated appStoreVersionExperiment too: the API refuses both at once.
          .appCustomProductPageVersion, .appStoreVersionExperimentV2,
          .appAssetLibraryImage, .appAssetLibraryVideo, .backgroundAssetVersion, .gameCenterAchievementVersion,
          .gameCenterActivityVersion, .gameCenterChallengeVersion, .gameCenterLeaderboardSetVersion,
          .gameCenterLeaderboardVersion, .retentionMessageVersion,
        ])
    ).ok.body.json
    }
    let response = (data: pages.flatMap(\.data), included: pages.flatMap { $0.included ?? [] } as [Components.Schemas.ReviewSubmissionItemsResponse.IncludedPayloadPayload]?)
    var versions: [String: Components.Schemas.AppStoreVersion] = [:]
    var events: [String: String] = [:]
    var experiments: [String: String] = [:]
    for included in response.included ?? [] {
      switch included {
        case .appStoreVersions(let version): versions[version.id] = version
        case .appEvents(let event): events[event.id] = event.attributes?.referenceName
        case .appStoreVersionExperiments(let experiment): experiments[experiment.id] = experiment.attributes?.name
        default: break
      }
    }
    // Product names: the existing per-product lookups (which read the items again), only when
    // there are product items.
    let hasProducts = response.data.contains { item in
      let relationships = item.relationships
      return relationships?.inAppPurchaseVersion?.data != nil || relationships?.subscriptionVersion?.data != nil
        || relationships?.subscriptionGroupVersion?.data != nil
    }
    let products = hasProducts ? try await ProductVersions.reviewItems(submissionID: submissionID, client: client) : [:]
    let (versionsByID, eventNames, experimentNames) = (versions, events, experiments)
    return try await boundedConcurrentMap(response.data, maxConcurrent: 4) { item in
      let relationships = item.relationships
      let state = item.attributes?.state
      if let id = relationships?.appStoreVersion?.data?.id {
        let version = versionsByID[id]
        let build = builds ? try await attachedBuild(versionID: id, client: client) : nil
        return Item(
          id: item.id, state: state, kind: "appStoreVersion", name: version?.attributes?.versionString,
          platform: version?.attributes?.platform,
          build: build.flatMap { build in
            build.attributes?.version.map { "\(version?.attributes?.versionString ?? "") (\($0))" }
          },
          appStoreVersionID: id)
      }
      if let id = relationships?.appEvent?.data?.id {
        return Item(id: item.id, state: state, kind: "appEvent", name: eventNames[id], platform: nil, build: nil)
      }
      if let id = relationships?.appStoreVersionExperimentV2?.data?.id {
        return Item(
          id: item.id, state: state, kind: "appStoreVersionExperimentV2", name: experimentNames[id], platform: nil,
          build: nil)
      }
      if let id = relationships?.appCustomProductPageVersion?.data?.id {
        // The included version doesn't name its page: one more request, with the page included.
        let response = try await client.appCustomProductPageVersionsGetInstance(
          path: .init(id: id), query: .init(include: [.appCustomProductPage])
        ).ok.body.json
        let name = response.included?.lazy.compactMap { included -> String? in
          if case .appCustomProductPages(let page) = included { return page.attributes?.name }
          return nil
        }.first
        return Item(
          id: item.id, state: state, kind: "appCustomProductPageVersion", name: name, platform: nil, build: nil)
      }
      if let product = products[item.id] {
        let kinds = ["IN_APP_PURCHASE": "inAppPurchaseVersion", "SUBSCRIPTION": "subscriptionVersion",
                     "SUBSCRIPTION_GROUP": "subscriptionGroupVersion"]
        return Item(
          id: item.id, state: state, kind: kinds[product.kind] ?? product.kind, name: product.name, platform: nil,
          build: nil, productVersion: product.version, productVersionState: product.versionState)
      }
      return Item(id: item.id, state: state, kind: kind(of: relationships), name: nil, platform: nil, build: nil)
    }
  }

  /// The relationship an item refers through, for the kinds shown without a name.
  private static func kind(of relationships: Components.Schemas.ReviewSubmissionItem.RelationshipsPayload?) -> String {
    guard let relationships else { return "unknown" }
    let kinds: [(String, Bool)] = [
      ("appCustomProductPageVersion", relationships.appCustomProductPageVersion?.data != nil),
      ("appStoreVersionExperimentV2", relationships.appStoreVersionExperimentV2?.data != nil),
      ("appStoreVersionExperiment", relationships.appStoreVersionExperiment?.data != nil),
      ("appAssetLibraryImage", relationships.appAssetLibraryImage?.data != nil),
      ("appAssetLibraryVideo", relationships.appAssetLibraryVideo?.data != nil),
      ("backgroundAssetVersion", relationships.backgroundAssetVersion?.data != nil),
      ("gameCenterAchievementVersion", relationships.gameCenterAchievementVersion?.data != nil),
      ("gameCenterActivityVersion", relationships.gameCenterActivityVersion?.data != nil),
      ("gameCenterChallengeVersion", relationships.gameCenterChallengeVersion?.data != nil),
      ("gameCenterLeaderboardSetVersion", relationships.gameCenterLeaderboardSetVersion?.data != nil),
      ("gameCenterLeaderboardVersion", relationships.gameCenterLeaderboardVersion?.data != nil),
      ("retentionMessageVersion", relationships.retentionMessageVersion?.data != nil),
    ]
    return kinds.first(where: \.1)?.0 ?? "unknown"
  }

  /// Sends a draft submission (`READY_FOR_REVIEW`) to App Review. Returns the state it answers with.
  @discardableResult
  public static func submit(id: String, client: ASCClient) async throws -> String? {
    try await client.reviewSubmissionsUpdateInstance(
      path: .init(id: id), body: .json(.init(data: .init(attributes: .init(submitted: true), id: id, _type: "reviewSubmissions")))
    ).ok.body.json.data.attributes?.state
  }

  /// Takes a submission back from App Review (waiting or in review); it goes through `CANCELING`.
  /// Returns the state it answers with.
  @discardableResult
  public static func cancel(id: String, client: ASCClient) async throws -> String? {
    try await client.reviewSubmissionsUpdateInstance(
      path: .init(id: id), body: .json(.init(data: .init(attributes: .init(canceled: true), id: id, _type: "reviewSubmissions")))
    ).ok.body.json.data.attributes?.state
  }

  /// A new, empty draft submission for the app on `platform`. Returns its ID.
  public static func create(appID: String, platform: String, client: ASCClient) async throws -> String {
    try await client.reviewSubmissionsCreateInstance(body: .json(.init(data: .init(
      attributes: .init(platform: platform),
      relationships: .init(app: .init(data: .init(id: appID, _type: "apps"))),
      _type: "reviewSubmissions"
    )))).created.body.json.data.id
  }

  /// Takes an item out of a draft submission. A draft's item is deleted: `PATCH removed: true`
  /// answers 409 "Cannot remove item because of state of reviewSubmission" there (seen live
  /// 2026-10-21). An event taken out goes back to Draft.
  public static func removeItem(id: String, client: ASCClient) async throws {
    _ = try await client.reviewSubmissionItemsDeleteInstance(path: .init(id: id)).noContent
  }

  /// What Add for Review puts in a draft submission.
  public enum DraftItem: Sendable {
    /// An App Store version, with its attached build. App Store Connect checks it when it's added:
    /// a 409 lists what's missing in its associated errors.
    case appStoreVersion(String)
    case appEvent(String)
    case customProductPageVersion(String)
    case experiment(String)
    /// An asset library image or video, reviewed on its own (App Store Connect's Add for Review
    /// on an asset).
    case libraryImage(String)
    case libraryVideo(String)
    /// An in-app purchase's, subscription's or subscription group's pending version
    /// (`ProductVersions.pendingIAP` and its siblings), reviewed with the next app version.
    case inAppPurchaseVersion(String)
    case subscriptionVersion(String)
    case subscriptionGroupVersion(String)
    /// A Game Center achievement's, leaderboard's or leaderboard set's version.
    case gameCenterAchievementVersion(String)
    case gameCenterLeaderboardVersion(String)
    case gameCenterLeaderboardSetVersion(String)
    case gameCenterActivityVersion(String)
    case gameCenterChallengeVersion(String)
    /// A retention message's version (`RetentionMessages`).
    case retentionMessageVersion(String)
  }

  /// Adds an item to the app's open draft submission for `platform` (`READY_FOR_REVIEW`, or
  /// `UNRESOLVED_ISSUES` after a rejection), or to `draftID` when the caller found it, creating a
  /// draft when there's none, as App Store Connect's Add for Review does. It goes to App Review when
  /// the draft is submitted. Returns the draft's ID (a placeholder when dry run stopped creating it,
  /// so the item's request is still previewed).
  @discardableResult
  public static func add(
    _ item: DraftItem, appID: String, platform: String, draftID: String? = nil, client: ASCClient
  ) async throws -> String {
    typealias Query = Operations.AppsReviewSubmissionsGetToManyRelated.Input.Query
    var found = draftID
    if found == nil {
      found = try await client.appsReviewSubmissionsGetToManyRelated(
        path: .init(id: appID),
        query: .init(
          filterPlatform: Query.FilterPlatformPayloadPayload(rawValue: platform).map { [$0] },
          filterState: [.readyForReview, .unresolvedIssues], limit: 10)
      ).ok.body.json.data.first?.id
    }
    let foundBeforeCreating = found
    if found == nil {
      found = try await unlessDryRunStopped { try await create(appID: appID, platform: platform, client: client) } ?? "DRY-RUN-SUBMISSION"
    }
    let draftID = found ?? ""
    // A draft found (not made here) may hold the version already: one left by an earlier try whose
    // products were refused, or by a quit half-way. Adding it again would be refused.
    if case .appStoreVersion(let versionID) = item, draftID == foundBeforeCreating {
      // The version relationship only carries its ID when included.
      let items = try await client.reviewSubmissionsItemsGetToManyRelated(
        path: .init(id: draftID), query: .init(fieldsAppStoreVersions: [.versionString], include: [.appStoreVersion])
      ).ok.body.json.data
      if items.contains(where: { $0.relationships?.appStoreVersion?.data?.id == versionID }) { return draftID }
    }
    _ = try await unlessDryRunStopped { try await addItem(item, to: draftID, client: client) }
    return draftID
  }

  /// Puts one item in a submission (the POST alone: no lookup, and a dry run's stop is thrown).
  public static func addItem(_ item: DraftItem, to submissionID: String, client: ASCClient) async throws {
    var relationships = Components.Schemas.ReviewSubmissionItemCreateRequest.DataPayload.RelationshipsPayload(
      reviewSubmission: .init(data: .init(id: submissionID, _type: "reviewSubmissions")))
    switch item {
      case .appStoreVersion(let id):
        relationships.appStoreVersion = .init(data: .init(id: id, _type: "appStoreVersions"))
      case .appEvent(let id):
        relationships.appEvent = .init(data: .init(id: id, _type: "appEvents"))
      case .customProductPageVersion(let id):
        relationships.appCustomProductPageVersion = .init(data: .init(id: id, _type: "appCustomProductPageVersions"))
      case .experiment(let id):
        relationships.appStoreVersionExperimentV2 = .init(data: .init(id: id, _type: "appStoreVersionExperiments"))
      case .libraryImage(let id):
        relationships.appAssetLibraryImage = .init(data: .init(id: id, _type: "appAssetLibraryImages"))
      case .libraryVideo(let id):
        relationships.appAssetLibraryVideo = .init(data: .init(id: id, _type: "appAssetLibraryVideos"))
      case .inAppPurchaseVersion(let id):
        relationships.inAppPurchaseVersion = .init(data: .init(id: id, _type: "inAppPurchaseVersions"))
      case .subscriptionVersion(let id):
        relationships.subscriptionVersion = .init(data: .init(id: id, _type: "subscriptionVersions"))
      case .subscriptionGroupVersion(let id):
        relationships.subscriptionGroupVersion = .init(data: .init(id: id, _type: "subscriptionGroupVersions"))
      case .gameCenterAchievementVersion(let id):
        relationships.gameCenterAchievementVersion = .init(data: .init(id: id, _type: "gameCenterAchievementVersions"))
      case .gameCenterLeaderboardVersion(let id):
        relationships.gameCenterLeaderboardVersion = .init(data: .init(id: id, _type: "gameCenterLeaderboardVersions"))
      case .gameCenterLeaderboardSetVersion(let id):
        relationships.gameCenterLeaderboardSetVersion = .init(data: .init(id: id, _type: "gameCenterLeaderboardSetVersions"))
      case .gameCenterActivityVersion(let id):
        relationships.gameCenterActivityVersion = .init(data: .init(id: id, _type: "gameCenterActivityVersions"))
      case .gameCenterChallengeVersion(let id):
        relationships.gameCenterChallengeVersion = .init(data: .init(id: id, _type: "gameCenterChallengeVersions"))
      case .retentionMessageVersion(let id):
        relationships.retentionMessageVersion = .init(data: .init(id: id, _type: "retentionMessageVersions"))
    }
    _ = try await client.reviewSubmissionItemsCreateInstance(body: .json(.init(data: .init(
      relationships: relationships, _type: "reviewSubmissionItems")))).created
  }

  /// Marks a rejected item's issues as resolved, after fixing them (and replying to App Review in
  /// App Store Connect).
  public static func resolveItem(id: String, client: ASCClient) async throws {
    _ = try await client.reviewSubmissionItemsUpdateInstance(
      path: .init(id: id), body: .json(.init(data: .init(attributes: .init(resolved: true), id: id, _type: "reviewSubmissionItems")))
    ).ok
  }
}

extension ReviewSubmissions.Actor {
  /// Some actors come without `actorType` (a nomination's: only a user's name or an `apiKeyId`,
  /// seen live 2026-10-21), so a missing type is inferred from those.
  init(_ actor: Components.Schemas.Actor) {
    let attributes = actor.attributes
    let name = [attributes?.userFirstName, attributes?.userLastName].compactMap(\.self).joined(separator: " ")
    let type = attributes?.actorType ?? (attributes?.apiKeyId != nil ? "API_KEY" : name.isEmpty ? "" : "USER")
    self.init(
      type: type, name: name.isEmpty ? nil : name, email: attributes?.userEmail, apiKeyID: attributes?.apiKeyId)
  }
}

extension ASCError {
  /// Whether App Store Connect refused the one item a request was about (400, 404, 409, 422), so
  /// the rest of a list can still be tried; any other failure is the key, the rate limit or the
  /// server.
  public var isAboutTheItem: Bool { [400, 404, 409, 422].contains(statusCode) }
}
