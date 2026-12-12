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

    init() {
      let args = CommandLine.arguments
      let key = "proposal-qa-run"
      let run: UUID?
      if let index = args.firstIndex(of: "-lorvexProposalRun") {
        run = args.indices.contains(index + 1) ? UUID(uuidString: args[index + 1]) : nil
        UserDefaults.standard.set(run?.uuidString, forKey: key)
      } else {
        run = UserDefaults.standard.string(forKey: key).flatMap(UUID.init(uuidString:))
      }
      inbox = run.flatMap { try? DevelopmentMobileInbox(run: $0) }
      LorvexMobileAppDelegate.launchStore = inbox?.mobile
    }

    var body: some Scene {
      WindowGroup {
        if let inbox {
          ProposalReceiverView(inbox: inbox)
        } else {
          Text(verbatim: "Launch with the pairing UUID from the development Mac.")
        }
      }
      .onChange(of: phase, initial: true) { _, value in
        if value == .active {
          DatabaseSuspension.resume()
        } else if value == .background {
          BackgroundDatabaseWork.begin()
          BackgroundDatabaseWork.end()
        }
      }
    }
  }
#endif
