#if DEBUG && os(iOS) && LORVEX_PROPOSAL_QA
  import LorvexCloudSync
  import LorvexCore
  import SwiftUI
  import UserNotifications

  /// Test pairing controls around the same review entry and editor as Tasks.
  public struct ProposalReceiverView: View {
    let inbox: DevelopmentMobileInbox
    private var mobile: MobileStore { inbox.mobile }
    @Environment(\.scenePhase) private var phase
    @State private var selection: TaskSuggestion?
    @State private var progress = false
    @State private var status = "Waiting for pairing"
    @State private var paired = false

    public init(inbox: DevelopmentMobileInbox) { self.inbox = inbox }

    public var body: some View {
      NavigationStack {
        List {
          Section {
            Text(verbatim: status)
            if progress { ProgressView() }
            if !paired {
              Button {
                Task { await load(.off) }
              } label: {
                Text(verbatim: "Pair without alerts")
              }
              Button {
                Task { await load(.titles) }
              } label: {
                Text(verbatim: "Pair with sample alerts")
              }
              Button {
                Task { await load(.titles, local: true) }
              } label: {
                Text(verbatim: "Test a local alert")
              }
            } else {
              Button {
                Task { await load() }
              } label: {
                Text(verbatim: "Check for suggestions")
              }
              Button(role: .destructive) {
                inbox.disconnect()
                selection = nil
                paired = false
                status = "Disconnected"
              } label: {
                Text(verbatim: "Disconnect")
              }
            }
          }.disabled(progress)
          MobileSuggestionEntry(store: mobile, selection: $selection)
        }
        .navigationTitle(Text(verbatim: "Development inbox"))
        .suggestionReview(store: mobile, selection: $selection)
        .task { await mobile.observeCloudKitAccountChanges() }
        .task(id: phase) { if phase == .active { await load() } }
        .onChange(of: mobile.notificationReviewID, initial: true) { _, id in
          guard let id else { return }
          selection = mobile.reviewCards.first { $0.reviewID == id }
          mobile.notificationReviewID = nil
        }
        .onChange(of: mobile.sharedReview == nil) { _, detached in
          if detached {
            selection = nil
            status = "Reconnect to the test account"
          }
        }
      }
    }

    private func load(_ mode: ProposalReceiver.Alerts? = nil, local: Bool = false) async {
      guard !progress, !DatabaseSuspension.isSuspended else { return }
      progress = true
      defer { progress = false }
      do {
        if let mode {
          if mode == .titles {
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) else {
              status = "Notifications are off. Pair without alerts or enable notifications in Settings."
              return
            }
          }
          if local {
            try await inbox.prepareLocalAlert()
            paired = true
            status = "Local sample ready. Return to the Home Screen to receive it."
            return
          }
          try await inbox.pair(alerts: mode)
        } else {
          paired = try inbox.receiver.store.proposalReceiver() != nil
          if !paired { return }
          try await inbox.refresh()
        }
        paired = true
        status =
          SharedSuggestionReview.isLocalSample(mobile.sharedReview?.receiver)
          ? "Local sample · no iCloud" : "Connected to the development Mac"
      } catch {
        paired = (try? inbox.receiver.store.proposalReceiver()) != nil
        status = "Could not load this test inbox. Check the pairing, iCloud account and connection."
      }
    }
  }
#endif
