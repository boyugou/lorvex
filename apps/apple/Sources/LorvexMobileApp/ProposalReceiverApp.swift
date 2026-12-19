#if DEBUG && LORVEX_PROPOSAL_QA && os(iOS)
  import LorvexCore
  import LorvexMobile
  import SwiftUI

  /// Dedicated development build only. Never bootstrap the normal store
  /// or fall back to it when the pairing argument is absent or malformed.
  @main
  struct ProposalReceiverApp: App {
    @UIApplicationDelegateAdaptor(LorvexMobileAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    private let inbox: DevelopmentMobileInbox?
    private let step: (command: String, receipt: UUID)?
    @State private var result = "Checking sample inbox…"
    @State private var started = false

    init() {
      // The hosted test constructs its own inbox. Do not reopen a manual
      // pairing, including when running the test without a valid run ID.
      let environment = ProcessInfo.processInfo.environment
      if environment["XCTestConfigurationFilePath"] != nil || environment["LORVEX_QA_PAIR"] != nil
        || environment["LORVEX_QA_STEP"] != nil
      {
        inbox = nil
        step = nil
        return
      }
      let args = CommandLine.arguments
      let key = "proposal-qa-run"
      let run: UUID?
      // The automated probe never inherits or overwrites a manual pairing.
      if let index = args.firstIndex(of: "--proposal-peer") {
        guard args.indices.contains(index + 3), let receipt = UUID(uuidString: args[index + 3]) else {
          inbox = nil
          step = nil
          return
        }
        run = UUID(uuidString: args[index + 1])
        step = (args[index + 2], receipt)
      } else if let index = args.firstIndex(of: "-lorvexProposalRun") {
        step = nil
        run = args.indices.contains(index + 1) ? UUID(uuidString: args[index + 1]) : nil
        UserDefaults.standard.set(run?.uuidString, forKey: key)
      } else {
        step = nil
        run = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:))
      }
      inbox = run.flatMap { try? DevelopmentMobileInbox(run: $0) }
      LorvexMobileAppDelegate.launchStore = inbox?.mobile
    }

    var body: some Scene {
      WindowGroup {
        if let inbox {
          if let step {
            Text(verbatim: result)
              .task(id: phase) {
                guard phase == .active, !started else { return }
                started = true
                DatabaseSuspension.resume()
                do {
                  try await inbox.exercise(step.command)
                  result = "Passed"
                } catch {
                  let failure = error as NSError
                  result = "Failed (\(failure.domain) \(failure.code))"
                }
                // One receipt per process. A failed launch cannot reuse a prior pass.
                let name = "peer-\(step.receipt.uuidString).txt"
                try? Data(result.utf8).write(to: URL.cachesDirectory.appendingPathComponent(name), options: .atomic)
              }
          } else {
            ProposalReceiverView(inbox: inbox)
          }
        } else {
          Text(verbatim: "Launch with the pairing UUID from the development Mac.")
        }
      }
      .onChange(of: phase, initial: true) { _, value in
        if value == .active {
          DatabaseSuspension.resume()
        } else if value == .background {
          BackgroundDatabaseWork.begin()
          Task { @MainActor in
            defer { BackgroundDatabaseWork.end() }
            await inbox?.deliverLocalAlertIfArmed()
          }
        }
      }
    }
  }
#endif
