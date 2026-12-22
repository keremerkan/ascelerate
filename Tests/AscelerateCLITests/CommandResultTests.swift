import ArgumentParser
@testable import AscelerateCore
import Foundation
import Testing
@testable import ascelerate

/// What commands report and ask about.
@Suite struct CommandResultTests {
  @Test func aCommandFailsOnlyWhenAnItemFailed() throws {
    try finishItems("deleted", succeeded: 2, failed: 0, notSent: 0)
    // Items a dry run didn't send aren't failures.
    try finishItems("deleted", succeeded: 0, failed: 0, notSent: 3)
    #expect(throws: ExitCode.self) { try finishItems("deleted", succeeded: 1, failed: 1, notSent: 0) }
    #expect(throws: ExitCode.self) { try finishItems("deleted", succeeded: 0, failed: 1, notSent: 2) }
  }

  @Test func reviewItemKindsKeepTheirJSONNames() {
    typealias Status = AppsCommand.ReviewCommand.Status
    let kinds = [
      "appStoreVersion": "APP_STORE_VERSION", "inAppPurchaseVersion": "IN_APP_PURCHASE", "subscriptionVersion": "SUBSCRIPTION",
      "subscriptionGroupVersion": "SUBSCRIPTION_GROUP", "appEvent": "APP_EVENT",
      "appStoreVersionExperimentV2": "APP_STORE_VERSION_EXPERIMENT", "gameCenterAchievementVersion": "GAME_CENTER_ACHIEVEMENT",
    ]
    for (kind, name) in kinds { #expect(Status.kind(kind) == name) }
  }

  @Test func everyStartConditionIsListed() {
    let release = XcodeCloud.NamePatterns(isAny: false, patterns: [.init(pattern: "release/", isPrefix: true)])
    let edit = XcodeCloud.WorkflowEdit(
      name: "W", description: "", isEnabled: true, isLockedForEditing: false, clean: false, xcodeVersionID: nil, macOSVersionID: nil,
      branch: .init(source: release, autoCancel: true), tag: .init(autoCancel: false), pullRequest: nil, hasSchedule: true,
      scheduleText: "weekly", manualBranch: .any, manualTag: nil, manualPullRequest: nil, actions: [])
    #expect(XcodeCloudCommand.WorkflowOptions.startConditions(edit) == [
      "Branch changes: release/* (auto-cancel)", "Tag changes: any", "Schedule: weekly", "By hand, branches: any",
    ])
  }

  @Test func oneSimulatorsFailureDoesntStopTheOthers() async throws {
    struct Broken: Error {}
    let devices = try ["A", "B", "C"].map { name in
      let device = try JSONDecoder().decode(ScreenshotConfig.Device.self, from: Data(#"{"simulator": "\#(name)"}"#.utf8))
      return (device, SimulatorManager.SimDevice(udid: name, name: name, state: "Shutdown", isAvailable: true))
    }
    let outcomes = await ScreenshotRunner.concurrently(devices) { device, _ in
      if device.simulator == "B" { throw Broken() }
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(outcomes.filter { $0.2 == nil }.map(\.0.simulator).sorted() == ["A", "C"])
    #expect(outcomes.filter { $0.2 is Broken }.map(\.0.simulator) == ["B"])
  }

  @Test func aNewGameCenterVersionIsNamedInTheQuestion() throws {
    func achievement(_ state: String) throws -> GameCenter.Achievement {
      try JSONDecoder().decode(GameCenter.Achievement.self, from: Data(#"""
        {"id": "1", "vendorIdentifier": "a", "points": 5, "showBeforeEarned": true, "repeatable": false, "archived": false,
         "versions": [{"id": "v", "version": 2, "state": "\#(state)"}]}
        """#.utf8))
    }
    let live = try GameCenterCommand.VersionToEdit(try achievement("LIVE"))
    #expect(live.next == 3)
    #expect(live.note == " in a new version 3 (version 2 is Live)")
    let draft = try GameCenterCommand.VersionToEdit(try achievement("PREPARE_FOR_SUBMISSION"))
    #expect(draft.next == nil && draft.note.isEmpty)
    #expect(throws: ValidationError.self) { try GameCenterCommand.VersionToEdit(try achievement("IN_REVIEW")) }
  }
}
