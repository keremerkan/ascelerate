import Foundation
import Testing
@testable import ASCKit
@testable import AscelerateCore

/// The checks that decide what is uploaded, and the numbers and lists that go with it.
@Suite struct UploadRulesTests {
  @Test func anImageIsTakenInItsSizeAndTypeOnly() {
    let spec = AssetLibrary.ImageSpec.size(1290, 2796, ["png", "jpg"])
    #expect(spec.accepts(width: 1290, height: 2796, fileExtension: "png"))
    #expect(!spec.accepts(width: 2796, height: 1290, fileExtension: "png"))
    #expect(!spec.accepts(width: 1290, height: 2796, fileExtension: "gif"))
    let wide = AssetLibrary.ImageSpec(widths: 1000...4000, heights: 500...2000, aspect: (2, 1), extensions: ["png"])
    #expect(wide.accepts(width: 2000, height: 1000, fileExtension: "png"))
    #expect(!wide.accepts(width: 2000, height: 1001, fileExtension: "png"))
    #expect(!wide.accepts(width: 5000, height: 2500, fileExtension: "png"))
  }

  @Test func aVideoIsTakenByLengthFrameRateAndAudio() {
    let spec = AssetLibrary.VideoSpec.size(886, 1920, seconds: 15...30, frameRates: [30...30], requiresAudio: true)
    func accepts(_ seconds: Double = 20, fps: Double = 30, audio: Bool = true, type: String = "mp4") -> Bool {
      spec.accepts(width: 886, height: 1920, seconds: seconds, fps: fps, hasAudio: audio, fileExtension: type)
    }
    #expect(accepts())
    #expect(accepts(30.9) && !accepts(31) && !accepts(14.9))
    #expect(accepts(fps: 29.97) && !accepts(fps: 60))
    #expect(!accepts(audio: false))
    #expect(!accepts(type: "avi"))
  }

  @Test func theBuildNumberIsTheOneAfterTheHighestUploaded() {
    #expect(Builds.numberNeeded(uploaded: nil, project: "1") == nil)
    #expect(Builds.numberNeeded(uploaded: "9", project: "10") == nil)
    #expect(Builds.numberNeeded(uploaded: "9", project: "9") == "10")
    #expect(Builds.numberNeeded(uploaded: "10", project: "9") == "11")
    #expect(Builds.numberNeeded(uploaded: "1.0.8", project: nil) == "1.0.9")
  }

  @Test func reviewsAreReadPastOnePage() async throws {
    let server = FakeAppStoreConnect { _, _, count in
      let items = (0..<50).map { #"{"type": "customerReviews", "id": "\#(count * 50 + $0)", "links": {"self": "x"}}"# }.joined(separator: ",")
      return (200, #"{"data": [\#(items)], "links": {"self": "x", "next": "https://api.example.com/v1/apps/A/customerReviews?cursor=\#(count)"}, "meta": {"paging": {"total": 500, "limit": 50}}}"#)
    }
    let reviews = try await CustomerReviews.list(appID: "A", limit: 120, client: server.client)
    #expect(reviews.map(\.id) == (0..<120).map(String.init))
    #expect(server.requests.count == 3)
  }
}
