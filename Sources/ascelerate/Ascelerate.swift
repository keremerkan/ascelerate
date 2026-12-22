import ArgumentParser
import ASCKit
import AscelerateCore
import Foundation

@main
struct Ascelerate: AsyncParsableCommand {
  static let appVersion = "0.39.0"

  static let configuration = CommandConfiguration(
    commandName: "ascelerate",
    abstract: "A Swift CLI for App Store Connect.",
    discussion: """
      Global option: --dry-run (anywhere on the command line, or ASCELERATE_DRY_RUN=1) sends \
      reads as usual but prints every write instead of sending it.
      """,
    subcommands: [AppsCommand.self, AppEventsCommand.self, BuildsCommand.self, CustomerReviewsCommand.self, ExperimentsCommand.self, GameCenterCommand.self, NominationsCommand.self, ProductPagesCommand.self, ScreenshotCommand.self, TestFlightCommand.self, WebhooksCommand.self, XcodeCloudCommand.self],
    groupedSubcommands: [
      CommandGroup(name: "Monetization", subcommands: [IAPCommand.self, SubCommand.self, SandboxTestersCommand.self]),
      CommandGroup(name: "Reporting", subcommands: [ReportsCommand.self, DiagnosticsCommand.self]),
      CommandGroup(name: "Advertising", subcommands: [AdsCommand.self]),
      CommandGroup(name: "Provisioning", subcommands: [BundleIDsCommand.self, CertsCommand.self, DevicesCommand.self, ProfilesCommand.self]),
      CommandGroup(name: "Team", subcommands: [UsersCommand.self]),
      CommandGroup(name: "Utilities", subcommands: [AliasCommand.self, RunWorkflowCommand.self, RateLimitCommand.self, VersionCommand.self]),
      CommandGroup(name: "Setup", subcommands: [ConfigureCommand.self, SettingsCommand.self, InstallCompletionsCommand.self, InstallSkillCommand.self, UpdateCommand.self]),
    ]
  )

  func run() async throws {
    print("ascelerate \(Self.appVersion)")
    let prompted = await checkForUpdatesInteractively()
    if prompted { print() }
    print(Self.boldHelpHeaders(Self.helpMessage()))
  }

  static func main() async {
    recordInheritedSignals()
    APICredentials.removeFromEnvironment()
    // Asset uploads send one chunk at a time unless ASCELERATE_PARALLEL_CHUNKS asks for more, and
    // each shows its progress on a terminal.
    let parallelChunks = ProcessInfo.processInfo.environment["ASCELERATE_PARALLEL_CHUNKS"].flatMap(Int.init) ?? 1
    await UploadOptions.$parallelChunks.withValue(max(1, parallelChunks)) {
      await UploadProgress.$observe.withValue(UploadProgressLine.observe) { await runCommandLine() }
    }
  }

  private static func runCommandLine() async {
    // Ignore SIGPIPE so a downstream reader that closes the pipe early (e.g. `ascelerate ... | head`)
    // can't terminate us mid-operation — which for write commands could leave changes half-applied.
    // Writes to the broken stdout then fail silently instead of killing the process.
    signal(SIGPIPE, SIG_IGN)
    // Line-buffer stdout so piped output (CI logs, other tools reading it) shows each line as it's
    // printed instead of in blocks.
    setvbuf(stdout, nil, _IOLBF, 0)

    // An environment setting that can't be read stops everything, before any request.
    do {
      try ClientFactory.checkDryRunEnvironment()
      try ClientFactory.checkRateLimitEnvironment()
    } catch {
      Ascelerate.exit(withError: error)
    }

    // Catch --version before ArgumentParser rejects it as unknown flag
    let args = extractDryRunFlag(Array(CommandLine.arguments.dropFirst()))
    if args == ["--version"] || args == ["-v"] {
      print(appVersion)
      return
    }

    do {
      var command = try parseAsRoot(args)
      if var asyncCommand = command as? AsyncParsableCommand {
        try await asyncCommand.run()
      } else {
        try command.run()
      }
    } catch {
      // Bold section headers in help output
      let message = fullMessage(for: error)
      if exitCode(for: error) == .success, !message.isEmpty {
        print(boldHelpHeaders(message))
        return
      }
      if let formatted = formatError(error) {
        try? FileHandle.standardError.write(contentsOf: Data((formatted + "\n").utf8))
        exit(withError: ExitCode.failure)
      }
      exit(withError: error)
    }
  }

  struct VersionCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
      commandName: "version",
      abstract: "Print the version number."
    )

    @Flag(name: .long, help: "Also report whether shell completions and the AI skill are current, as JSON.")
    var json = false

    func run() throws {
      guard json else {
        print(Ascelerate.appVersion)
        return
      }
      try printJSON(["version": Ascelerate.appVersion, "completions": completionsStatus(), "skill": skillStatus()])
    }
  }

  static func boldHelpHeaders(_ text: String) -> String {
    guard isatty(STDOUT_FILENO) != 0 else { return text }
    return text.replacingOccurrences(
      of: #"(?m)^([A-Z][A-Z &]+(?:SUBCOMMANDS)?:)"#,
      with: "\u{1B}[1m$1\u{1B}[0m",
      options: .regularExpression
    )
  }

  private static func formatError(_ error: Error) -> String? {
    if let stop = ASCDryRunStop.from(error) {
      return yellow(stop.description)
    }
    if let ascError = ASCError.from(error) {
      return ascError.statusCode == 429
        ? formatRateLimit(ascError.rateLimit)
        : formatRequestFailure(ascError)
    }
    let wrapped = ascUnderlyingError(error)
    let underlying = wrapped ?? error
    if let urlError = underlying as? URLError {
      return formatURLError(urlError)
    }
    // Apple's answer that didn't decode came through the runtime; a local file's is the file's.
    if wrapped is DecodingError {
      return "\(stderrRed("Error:")) Unexpected response from App Store Connect API: \(underlying)"
    }
    if let decoding = error as? DecodingError {
      return "\(stderrRed("Error:")) A file couldn't be read: \(describeDecodingError(decoding))"
    }
    // Any other failure the runtime wrapped: report the cause, not the wrapper's request dump.
    if let wrapped {
      return "\(stderrRed("Error:")) \(wrapped.localizedDescription)"
    }
    return nil
  }

  private static func formatRateLimit(_ rate: (limit: Int, remaining: Int)?) -> String {
    var msg = "\(stderrRed("Error:")) App Store Connect API rate limit exceeded (HTTP 429)."
    if let rate {
      msg += "\n  Hourly limit: \(rate.limit) requests"
      msg += "\n  Remaining:    \(rate.remaining) requests"
    }
    if let cap = ClientFactory.maxRateLimitWait {
      msg += "\n  Stopped waiting for it: ASCELERATE_MAX_RATE_LIMIT_WAIT allows \(cap.formatted(.number.grouping(.never))) seconds in total."
    } else {
      msg += "\n  Wait a few minutes before retrying."
    }
    return msg
  }

  private static func formatRequestFailure(_ error: ASCError) -> String {
    let statusCode = error.statusCode
    var msg = "\(stderrRed("Error:")) App Store Connect API returned HTTP \(statusCode)."
    for e in error.errors {
      msg += "\n  \(e.title): \(e.detail)"
      for reason in e.reasons {
        msg += "\n    - " + [reason.title, reason.detail].filter { !$0.isEmpty }.joined(separator: ": ")
      }
    }
    if statusCode == 401 {
      msg += "\n  Check your API credentials (run 'ascelerate configure')."
    } else if error.isMissingPermission {
      msg += "\n  Your API key may lack the required permissions."
    } else if statusCode >= 500 {
      msg += "\n  This is a server-side issue. Try again later."
    }
    return msg
  }

  private static func formatURLError(_ error: URLError) -> String {
    let tag = stderrRed("Error:")
    // GitHub for `update` and `install-skill`, a download's host, or the API.
    let host = error.failingURL?.host() ?? "the server"
    switch error.code {
    case .notConnectedToInternet:
      return "\(tag) No internet connection."
    case .timedOut:
      return "\(tag) Request timed out. Check your connection and try again."
    case .cannotFindHost, .dnsLookupFailed:
      return "\(tag) Could not reach \(host) (DNS lookup failed)."
    case .cannotConnectToHost:
      return "\(tag) Could not connect to \(host)."
    case .networkConnectionLost:
      return "\(tag) Network connection was lost during the request. Try again."
    case .secureConnectionFailed:
      return "\(tag) Secure connection failed. Check your network settings."
    default:
      return "\(tag) Network error — \(error.localizedDescription)"
    }
  }
}
