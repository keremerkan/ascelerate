@testable import ASCKit
import Foundation
import Testing
@testable import AscelerateCore

/// Waiting for a build: a look that fails for a passing reason doesn't end the wait.
@Suite struct ProcessingPollTests {
  private struct TimedOut: Error {}

  /// Polls through `answers` (the last one repeats), and counts the looks.
  private func poll(
    _ answers: [Result<String?, any Error>], lasting seconds: Double = 60
  ) async -> (result: Result<String, any Error>, looks: Int) {
    var looks = 0
    do {
      let found = try await Builds.poll(
        every: .milliseconds(5), until: Date().addingTimeInterval(seconds), timeout: TimedOut()
      ) {
        looks += 1
        return try answers[min(looks, answers.count) - 1].get()
      }
      return (.success(found), looks)
    } catch {
      return (.failure(error), looks)
    }
  }

  private func serverError(_ status: Int) -> ASCError {
    ASCError(statusCode: status, errors: [], rateLimit: nil)
  }

  @Test func passingFailuresAreFollowedByAnotherLook() async throws {
    let (result, looks) = await poll([
      .failure(URLError(.networkConnectionLost)), .success(nil), .failure(serverError(503)), .failure(URLError(.timedOut)),
      .success("build"),
    ])
    #expect(try result.get() == "build")
    #expect(looks == 5)
  }

  @Test func onlyPassingFailuresAreReported() async throws {
    var answers: [Result<String?, any Error>] = [
      .failure(URLError(.timedOut)), .success(nil), .failure(serverError(500)), .failure(serverError(403)),
    ]
    var reported: [any Error] = []
    await #expect(throws: ASCError.self) {
      try await Builds.poll(
        every: .milliseconds(5), until: Date().addingTimeInterval(60), timeout: TimedOut(), failed: { reported.append($0) }
      ) { try answers.removeFirst().get() }
    }
    #expect(reported.count == 2)
    #expect(reported.first is URLError)
    #expect(ASCError.from(try #require(reported.last))?.statusCode == 500)
  }

  @Test(arguments: [401, 403, 404, 409, 429])
  func otherAnswersEndItAtOnce(status: Int) async {
    let (result, looks) = await poll([.success(nil), .failure(serverError(status)), .success("build")])
    #expect(throws: ASCError.self) { try result.get() }
    #expect(looks == 2)
  }

  @Test func aRejectedBuildEndsItAtOnce() async {
    let (result, looks) = await poll([.failure(Builds.ProcessingError.rejected(number: "1", reasons: [])), .success("build")])
    #expect(throws: Builds.ProcessingError.self) { try result.get() }
    #expect(looks == 1)
  }

  @Test func theDeadlineThrowsTheLastLooksFailure() async {
    let (result, looks) = await poll([.success(nil), .failure(URLError(.notConnectedToInternet))], lasting: 0.2)
    #expect(throws: URLError.self) { try result.get() }
    #expect(looks > 1)
  }

  @Test func theDeadlineIsATimeoutWhenTheLastLookWorked() async {
    let (result, _) = await poll([.failure(URLError(.timedOut)), .success(nil)], lasting: 0.2)
    #expect(throws: TimedOut.self) { try result.get() }
  }

  @Test func cancellingEndsItDuringFailures() async {
    let task = Task {
      try await Builds.poll(every: .seconds(60), until: Date().addingTimeInterval(600), timeout: TimedOut()) { () -> String? in
        throw URLError(.timedOut)
      }
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}
