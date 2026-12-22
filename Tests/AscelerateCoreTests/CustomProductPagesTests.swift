import Testing
@testable import AscelerateCore

/// Which version of a custom product page is the current one, whatever order Apple lists them in.
@Suite struct CustomProductPagesTests {
  private func current(_ versions: [(number: String?, state: String)]) -> String? {
    CustomProductPages.current(versions.enumerated().map { index, version in
      CustomProductPages.Version(id: "\(index)", version: version.number, state: version.state, deepLink: nil)
    })?.id
  }

  @Test(arguments: ["WAITING_FOR_REVIEW", "IN_REVIEW", "REJECTED"])
  func aNewerVersionComesBeforeTheApprovedOne(state: String) {
    #expect(current([("1", "APPROVED"), ("2", state)]) == "1")
    #expect(current([("2", state), ("1", "APPROVED")]) == "0")
  }

  @Test func numbersCompareAsNumbers() {
    #expect(current([("9", "APPROVED"), ("10", "IN_REVIEW")]) == "1")
  }

  @Test func theOneBeingPreparedComesFirst() {
    #expect(current([("3", "APPROVED"), ("2", "PREPARE_FOR_SUBMISSION")]) == "1")
  }

  @Test func replacedVersionsAreLeftOut() {
    #expect(current([("2", "REPLACED_WITH_NEW_VERSION"), ("1", "APPROVED")]) == "1")
    #expect(current([("1", "REPLACED_WITH_NEW_VERSION")]) == "0")
    #expect(current([]) == nil)
  }

  @Test func withoutNumbersTheFirstIsTaken() {
    #expect(current([(nil, "APPROVED"), (nil, "IN_REVIEW")]) == "0")
  }
}
