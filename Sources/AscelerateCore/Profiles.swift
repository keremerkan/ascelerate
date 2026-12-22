import ASCKit
import Foundation

/// Provisioning profiles (`profiles`): an App ID with the certificates that may sign it and, for
/// development and ad hoc profiles, the devices it installs on. A profile can't be edited: a new
/// certificate or device, or a capability change on its App ID, takes a new profile (reissuing
/// is delete and create with the same name). Revoking a certificate in it or changing the App
/// ID's capabilities makes it INVALID; the API doesn't list expired ones.
public enum Profiles {
  public struct Profile: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// `ASCEnum.ProfileCreateRequestProfileType` raw value (`IOS_APP_DEVELOPMENT`, `MAC_APP_STORE`, ...).
    public let type: String?
    /// `ACTIVE` or `INVALID`.
    public let state: String?
    /// `IOS`, `MAC_OS`, ...
    public let platform: String?
    public let uuid: String?
    public let createdDate: Date?
    public let expirationDate: Date?
    /// The profile itself (a .mobileprovision or .provisionprofile file).
    public let content: Data?
    /// The bundle ID's resource ID.
    public let bundleIDResourceID: String?
    /// The bundle ID, when the list was read with it (a reissued profile keeps it).
    public var bundleIdentifier: String?
    /// The devices' resource IDs, when the list was read with them (development and ad hoc only).
    public var deviceIDs: [String]?

    public var isActive: Bool { state == "ACTIVE" }
    /// Development and ad hoc profiles list the devices they install on.
    public var needsDevices: Bool { type.map(Profiles.needsDevices) ?? false }
  }

  /// A profile's certificates and devices.
  public struct Contents: Sendable {
    public let certificates: [Certificates.Certificate]
    public let devices: [Devices.Device]
  }

  public enum LookupError: LocalizedError {
    case notFound(String)
    /// Several profiles have exactly this name.
    case ambiguous(String, [Profile])
    case unknown(kind: String, value: String)

    public var errorDescription: String? {
      switch self {
        case .notFound(let name):
          "No provisioning profile found matching '\(name)'.\nInfo: Expired profiles are not visible to the API — delete them from the Apple Developer website first, then recreate."
        case .ambiguous(let name, let profiles):
          "\(profiles.count) profiles are named '\(name)': \(profiles.map { "\($0.type.map { formatState($0) } ?? "?") (\($0.state.map { formatState($0) } ?? "?"), \($0.id))" }.joined(separator: ", "))."
        case .unknown(let kind, let value): "Unknown \(kind) '\(value)'."
      }
    }
  }

  /// Why reissuing a profile stopped: before anything changed, or after the old one was deleted
  /// (then the profile is gone until it's created again).
  public enum ReissueError: LocalizedError {
    case unknownType(String)
    case noBundleID
    case devicesUnreadable(any Error)
    case deleteFailed(any Error)
    /// The old profile was deleted, but the new one couldn't be created. Also when the delete's
    /// answer was lost and whether the profile is gone can't be read.
    case createFailed(any Error, deviceUDIDs: [String])

    public var errorDescription: String? {
      switch self {
        case .unknownType(let type): "unknown profile type '\(type)'"
        case .noBundleID: "could not resolve its bundle ID"
        case .devicesUnreadable(let error): "could not fetch its devices: \(error.localizedDescription)"
        case .deleteFailed(let error): "delete failed: \(error.localizedDescription)"
        case .createFailed(let error, _): "recreate failed: \(error.localizedDescription)"
      }
    }
  }

  // MARK: Certificate families

  /// Groups certificate types that serve the same profiles: Apple replaced the platform types
  /// (IOS_DISTRIBUTION, MAC_APP_DISTRIBUTION) with universal ones (DISTRIBUTION), but older
  /// certificates keep theirs. A Mac Installer Distribution certificate signs installer packages
  /// and is in no profile (the developer portal doesn't offer it for one), so it's a family of its
  /// own that no profile type asks for.
  public static func certificateFamily(_ certificateType: String) -> String {
    switch ASCEnum.CertificateType(rawValue: certificateType) {
      case .distribution, .iosDistribution, .macAppDistribution: "Distribution"
      case .macInstallerDistribution: "Mac Installer Distribution"
      case .development, .iosDevelopment, .macAppDevelopment: "Development"
      case .developerIdApplication, .developerIdApplicationG2: "Developer ID Application"
      case .developerIdKext, .developerIdKextG2: "Developer ID Kext"
      default: certificateType
    }
  }

  /// The certificate family a profile type is made with.
  public static func certificateFamily(forProfileType profileType: String) -> String {
    if profileType.contains("DIRECT") { return "Developer ID Application" }
    if profileType.contains("STORE") || profileType.contains("ADHOC") || profileType.contains("INHOUSE") { return "Distribution" }
    return "Development"
  }

  /// What a recreated profile of a type takes from the devices and certificates given: the
  /// enabled devices that fit its platform (nil for a type without devices), and the certificates
  /// that fit it and haven't expired. A development or ad hoc profile with no device left, or any
  /// profile with no certificate left, can't be made: check that before deleting the old one.
  public static func reissueContents(
    profileType: String, devices: [Devices.Device], certificates: [Certificates.Certificate], now: Date = .now
  ) -> (devices: [Devices.Device]?, certificates: [Certificates.Certificate]) {
    let fittingDevices = needsDevices(profileType)
      ? devices.filter { ($0.status ?? "ENABLED") == "ENABLED" && fits($0, profileType: profileType) } : nil
    let fittingCertificates = certificates.filter {
      certificateFits($0.type ?? "", profileType: profileType) && ($0.expirationDate.map { $0 > now } ?? true)
    }
    return (fittingDevices, fittingCertificates)
  }

  public static func needsDevices(_ profileType: String) -> Bool {
    profileType.contains("DEVELOPMENT") || profileType.contains("ADHOC")
  }

  /// Whether a device can be in a profile of this type: only Macs in Mac and Mac Catalyst
  /// profiles, Apple TVs in tvOS ones, and every other device in iOS ones, Macs included (Apple
  /// silicon Macs run iPhone and iPad apps; Apple takes Intel Macs too). Devices have no tvOS
  /// platform, so Apple TVs are told apart by their class.
  public static func fits(_ device: Devices.Device, profileType: String) -> Bool {
    let isMac = device.deviceClass == "MAC" || device.platform == "MAC_OS"
    let isTV = device.deviceClass == "APPLE_TV"
    if profileType.hasPrefix("MAC_") { return isMac }
    if profileType.hasPrefix("TVOS_") { return isTV }
    return !isTV
  }

  /// Whether a certificate can go in a profile of a type, as the developer portal offers them: its
  /// family is the one the profile type is made with, and an older platform certificate only in
  /// its own platform's profiles (iOS Development and iOS Distribution not in a Mac or Mac Catalyst
  /// profile, Mac Development and Mac App Distribution only in one).
  public static func certificateFits(_ certificateType: String, profileType: String) -> Bool {
    guard certificateFamily(certificateType) == certificateFamily(forProfileType: profileType) else { return false }
    let isMacProfile = profileType.hasPrefix("MAC_")
    switch ASCEnum.CertificateType(rawValue: certificateType) {
      case .iosDevelopment, .iosDistribution: return !isMacProfile
      case .macAppDevelopment, .macAppDistribution: return isMacProfile
      default: return true
    }
  }

  /// The ones of `certificates` that can go in a profile of a type (`certificateFits`).
  public static func certificates(
    _ certificates: [Certificates.Certificate], fitting profileType: String
  ) -> [Certificates.Certificate] {
    certificates.filter { $0.type.map { certificateFits($0, profileType: profileType) } ?? false }
  }

  // MARK: Reading

  /// The team's profiles with their bundle IDs, optionally by name, types or states, and with
  /// their devices.
  public static func list(
    name: String? = nil, types: [String]? = nil, states: [String]? = nil, withDevices: Bool = false, client: ASCClient
  ) async throws -> [Profile] {
    typealias Query = Operations.ProfilesGetCollection.Input.Query
    let typeFilter = try types?.map { raw in
      guard let value = Query.FilterProfileTypePayloadPayload(rawValue: raw) else { throw LookupError.unknown(kind: "type", value: raw) }
      return value
    }
    let stateFilter = try states?.map { raw in
      guard let value = Query.FilterProfileStatePayloadPayload(rawValue: raw) else { throw LookupError.unknown(kind: "state", value: raw) }
      return value
    }
    let pages = try await withTransientRetry {
      try await ASCPaging.allPages(next: { $0.links.next }) {
        try await client.profilesGetCollection(query: .init(
          filterName: name.map { [$0] }, filterProfileType: typeFilter, filterProfileState: stateFilter,
          limit: 200, include: withDevices ? [.bundleId, .devices] : [.bundleId], limitDevices: withDevices ? 50 : nil
        )).ok.body.json
      }
    }
    var identifiers: [String: String] = [:]
    for case .bundleIds(let bundleID) in pages.flatMap({ $0.included ?? [] }) {
      identifiers[bundleID.id] = bundleID.attributes?.identifier
    }
    var profiles = pages.flatMap(\.data).map { profile in
      Profile(profile, bundleIdentifier: (profile.relationships?.bundleId?.data?.id).flatMap { identifiers[$0] })
    }
    guard withDevices else { return profiles }
    // The included linkages stop at 50: a profile with more is read on its own.
    let linkages = Dictionary(pages.flatMap(\.data).map { ($0.id, $0.relationships?.devices) }, uniquingKeysWith: { first, _ in first })
    for index in profiles.indices where profiles[index].needsDevices {
      let linkage = linkages[profiles[index].id] ?? nil
      let ids = linkage?.data?.map(\.id) ?? []
      if ids.count >= 50 || (linkage?.meta?.paging.total ?? 0) > ids.count {
        profiles[index].deviceIDs = try await devices(profileID: profiles[index].id, client: client).map(\.id)
      } else {
        profiles[index].deviceIDs = ids
      }
    }
    return profiles
  }

  /// A profile by exact name (or the only partial match): Apple's name filter can match partially.
  /// With `exact`, only a profile of exactly that name (what a delete should act on); otherwise
  /// also the only one whose name contains it (Apple's name filter matches parts). Several
  /// profiles of exactly that name are refused with `exact`; else the first counts.
  public static func find(name: String, exact: Bool = false, client: ASCClient) async throws -> Profile {
    let profiles = try await client.profilesGetCollection(query: .init(filterName: [name], limit: 200)).ok.body.json.data
    let named = profiles.filter { $0.attributes?.name == name }.map { Profile($0, bundleIdentifier: nil) }
    if exact, named.count > 1 { throw LookupError.ambiguous(name, named) }
    if let profile = named.first { return profile }
    if !exact, profiles.count == 1 {
      return Profile(profiles[0], bundleIdentifier: nil)
    }
    throw LookupError.notFound(name)
  }

  /// A profile's bundle ID.
  public static func bundleID(profileID: String, client: ASCClient) async throws -> BundleIDs.BundleID {
    BundleIDs.BundleID(try await client.profilesBundleIdGetToOneRelated(path: .init(id: profileID)).ok.body.json.data, capabilityTypes: nil)
  }

  /// A profile's certificates.
  public static func certificates(profileID: String, client: ASCClient) async throws -> [Certificates.Certificate] {
    try await client.profilesCertificatesGetToManyRelated(path: .init(id: profileID), query: .init(limit: 200)).ok.body.json.data
      .map(Certificates.Certificate.init)
  }

  /// A profile's devices, every page of them (the list's included linkages stop at 50).
  public static func devices(profileID: String, client: ASCClient) async throws -> [Devices.Device] {
    try await ASCPaging.allPages(next: { $0.links.next }) {
      try await client.profilesDevicesGetToManyRelated(path: .init(id: profileID), query: .init(limit: 200)).ok.body.json
    }.flatMap(\.data).map(Devices.Device.init)
  }

  // MARK: Writing

  /// Creates a profile; devices are sent only when there are any.
  public static func create(
    name: String, type: String, bundleIDResourceID: String, certificateIDs: [String], deviceIDs: [String] = [],
    client: ASCClient
  ) async throws -> Profile {
    typealias Relationships = Components.Schemas.ProfileCreateRequest.DataPayload.RelationshipsPayload
    let request = Components.Schemas.ProfileCreateRequest(data: .init(
      attributes: .init(name: name, profileType: type),
      relationships: Relationships(
        bundleId: .init(data: .init(id: bundleIDResourceID, _type: "bundleIds")),
        certificates: .init(data: certificateIDs.map { .init(id: $0, _type: "certificates") }),
        devices: deviceIDs.isEmpty ? nil : .init(data: deviceIDs.map { .init(id: $0, _type: "devices") })
      ),
      _type: "profiles"
    ))
    return Profile(
      try await client.profilesCreateInstance(body: .json(request)).created.body.json.data, bundleIdentifier: nil,
      bundleIDResourceID: bundleIDResourceID)
  }

  /// Whether the profile is still there.
  private static func exists(id: String, client: ASCClient) async throws -> Bool {
    do {
      _ = try await withTransientRetry { try await client.profilesGetInstance(path: .init(id: id)).ok }
      return true
    } catch where ASCError.isNotFound(error) {
      return false
    }
  }

  public static func delete(id: String, client: ASCClient) async throws {
    _ = try await client.profilesDeleteInstance(path: .init(id: id)).noContent
  }

  /// Makes a profile again with these certificates: deletes it and creates it with the same
  /// name, type and bundle ID, and its devices (read before the delete) unless `deviceIDs` is
  /// given, plus `addingDeviceIDs`.
  public static func reissue(
    _ profile: Profile, certificateIDs: [String], deviceIDs: [String]? = nil, addingDeviceIDs: [String] = [],
    client: ASCClient
  ) async throws(ReissueError) -> Profile {
    guard let type = profile.type, ASCEnum.ProfileCreateRequestProfileType(rawValue: type) != nil else {
      throw .unknownType(profile.type ?? "")
    }
    guard let bundleIDResourceID = profile.bundleIDResourceID else { throw .noBundleID }
    var devices: [String] = []
    var udids: [String] = []
    if needsDevices(type) {
      if let deviceIDs {
        devices = deviceIDs
      } else {
        do {
          let read = try await self.devices(profileID: profile.id, client: client)
          devices = read.map(\.id)
          udids = read.map(\.udid)
        } catch {
          throw .devicesUnreadable(error)
        }
      }
      devices += addingDeviceIDs.filter { !devices.contains($0) }
    }
    // The profiles of this name and type there are already, to tell a new one from them if the
    // create's answer is lost. Unread, that's only a lost answer that can't be settled.
    let earlier = try? await Set(list(name: profile.name, types: [type], client: client).map(\.id))
    do {
      try await delete(id: profile.id, client: client)
    } catch where isTransientError(error) {
      // The delete may have gone through before the connection failed.
      do {
        if try await exists(id: profile.id, client: client) { throw ReissueError.deleteFailed(error) }
      } catch let failure as ReissueError {
        throw failure
      } catch {
        throw .createFailed(error, deviceUDIDs: udids)
      }
    } catch {
      throw .deleteFailed(error)
    }
    func createNew() async throws -> Profile {
      var new = try await create(
        name: profile.name, type: type, bundleIDResourceID: bundleIDResourceID, certificateIDs: certificateIDs,
        deviceIDs: devices, client: client)
      new.bundleIdentifier = profile.bundleIdentifier
      return new
    }
    do {
      return try await createNew()
    } catch where isTransientError(error) {
      // The create may have gone through before the connection failed: a profile of exactly that
      // name and type that wasn't there before is the new one (Apple's name filter also matches
      // longer names). Otherwise try the create once more. A lookup that fails says nothing about
      // whether the create went through, so it's reported rather than followed by a blind create.
      guard let earlier else { throw .createFailed(error, deviceUDIDs: udids) }
      let made: Profile?
      do {
        made = try await list(name: profile.name, types: [type], client: client)
          .first { $0.name == profile.name && $0.id != profile.id && !earlier.contains($0.id) }
      } catch {
        throw .createFailed(error, deviceUDIDs: udids)
      }
      if var found = made {
        found.bundleIdentifier = profile.bundleIdentifier
        return found
      }
      do {
        return try await createNew()
      } catch {
        throw .createFailed(error, deviceUDIDs: udids)
      }
    } catch {
      throw .createFailed(error, deviceUDIDs: udids)
    }
  }
}

extension Profiles.Profile {
  /// `bundleIDResourceID` is the one to take when Apple's answer doesn't name the bundle ID.
  init(_ profile: Components.Schemas.Profile, bundleIdentifier: String?, bundleIDResourceID: String? = nil) {
    let attributes = profile.attributes
    self.init(
      id: profile.id, name: attributes?.name ?? "", type: attributes?.profileType, state: attributes?.profileState,
      platform: attributes?.platform, uuid: attributes?.uuid, createdDate: attributes?.createdDate,
      expirationDate: attributes?.expirationDate, content: attributes?.profileContent.flatMap { Data(base64Encoded: $0) },
      bundleIDResourceID: profile.relationships?.bundleId?.data?.id ?? bundleIDResourceID,
      bundleIdentifier: bundleIdentifier, deviceIDs: nil)
  }
}
