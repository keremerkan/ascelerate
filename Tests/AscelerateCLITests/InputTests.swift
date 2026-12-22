import Foundation
import Testing
@testable import ascelerate

/// What the CLI reads before any request: flags, dates and environment values.
@Suite(.serialized) struct InputTests {
  @Test func theDryRunFlagIsTakenOutWhereverItStands() {
    let before = dryRunFlag
    defer { dryRunFlag = before }
    dryRunFlag = false
    #expect(extractDryRunFlag(["apps", "list"]) == ["apps", "list"])
    #expect(!dryRunFlag)
    // After "--" it's an argument's text, not the flag.
    #expect(extractDryRunFlag(["reviews", "respond", "--", "--dry-run"]) == ["reviews", "respond", "--", "--dry-run"])
    #expect(!dryRunFlag)
    #expect(extractDryRunFlag(["--dry-run", "iap", "delete", "--dry-run", "--", "x"]) == ["iap", "delete", "--", "x"])
    #expect(dryRunFlag)
  }

  @Test func aDayIsACalendarDayInOneFormat() throws {
    #expect(try day("2027-02-01") == "2027-02-01")
    for text in ["2027-2-1", "2027-02-30", "01.02.2027", "", "2027-02-01T00:00:00Z"] {
      #expect(throws: (any Error).self) { try day(text) }
    }
  }

  @Test func theRateLimitWaitIsANumberOfSeconds() {
    #expect(ClientFactory.seconds("300") == 300)
    #expect(ClientFactory.seconds(" 0 ") == 0)
    for text in ["5m", "-1", "nan", ""] { #expect(ClientFactory.seconds(text) == nil) }
    // Fits an Int, which Apple Ads' cap is.
    #expect(ClientFactory.seconds("1e30") == 86_400)
  }

  @Test func versionsCompareByNumber() {
    #expect(isVersionOlder("0.9.0", than: "0.10.0"))
    #expect(!isVersionOlder("0.10.0", than: "0.9.0"))
    #expect(!isVersionOlder("0.38.0", than: "0.38.0"))
  }
}
