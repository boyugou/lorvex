#if canImport(UIKit)
  import LorvexCore
  import SwiftUI
  import UIKit

  struct MobileDatabaseRecoveryView: View {
    let service: any LorvexDatabaseRecoveryExportServicing

    @State private var archives: [LorvexDatabaseRecoveryArchive]?
    @State private var loadFailed = false
    @State private var requestedArchive: LorvexDatabaseRecoveryArchive?
    @State private var exportFailed = false
    @State private var export: RecoveryFile?

    static var title: String {
      String(
        localized: "database.recovery.title_settings", defaultValue: "Database Recovery",
        table: "Localizable", bundle: MobileL10n.bundle)
    }

    var body: some View {
      List {
        Section {
          if let archives {
            if archives.isEmpty {
              Text(
                String(
                  localized: "database.recovery.no_archives",
                  defaultValue: "No databases have been set aside on this device.",
                  table: "Localizable", bundle: MobileL10n.bundle)
              )
              .foregroundStyle(.secondary)
            }
            ForEach(archives) { archive in
              Button {
                requestedArchive = archive
              } label: {
                Label {
                  VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
                    Text(
                      archive.date,
                      format: .dateTime.year().month(.abbreviated).day()
                        .hour().minute().second()
                    )
                    .foregroundStyle(.primary)
                    Text(
                      String(
                        localized: "database.recovery.save_zip", defaultValue: "Save ZIP",
                        table: "Localizable", bundle: MobileL10n.bundle)
                    )
                    .font(LorvexDesign.Typography.secondaryText)
                    .foregroundStyle(.tint)
                  }
                } icon: {
                  Image(systemName: "square.and.arrow.down")
                    .foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .disabled(requestedArchive != nil || export != nil)
            }
          } else if loadFailed {
            Button {
              Task { await load() }
            } label: {
              Text(
                String(
                  localized: "database.recovery.retry_load",
                  defaultValue: "Couldn’t load recovery files. Try again.",
                  table: "Localizable", bundle: MobileL10n.bundle))
            }
          } else {
            ProgressView()
          }
          if requestedArchive != nil {
            ProgressView(
              String(
                localized: "data_export.preparing", defaultValue: "Preparing export…",
                table: "Localizable", bundle: MobileL10n.bundle))
          }
        } footer: {
          Text(
            String(
              localized: "database.recovery.archive_footer",
              defaultValue:
                "Save a copy of a database Lorvex couldn’t open. The ZIP can contain private workspace data.",
              table: "Localizable", bundle: MobileL10n.bundle))
        }
      }
      .navigationTitle(Self.title)
      .task { await load() }
      .task(id: requestedArchive?.id) {
        if let requestedArchive { await prepare(requestedArchive) }
      }
      .refreshable { await load() }
      .sheet(item: $export) { item in
        RecoveryFilePicker(file: item.file) { finish(item.file) }
          .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(role: .cancel) {
              finish(item.file)
            } label: {
              Text(
                String(
                  localized: "common.cancel", defaultValue: "Cancel",
                  table: "Localizable", bundle: MobileL10n.bundle)
              )
              .frame(maxWidth: .infinity, minHeight: 44)
              .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("databaseRecovery.cancelExport")
            .background(.bar)
          }
          .interactiveDismissDisabled()
      }
      .alert(
        String(
          localized: "database.recovery.export_failed",
          defaultValue: "Couldn’t save the recovery file", table: "Localizable",
          bundle: MobileL10n.bundle),
        isPresented: $exportFailed
      ) {
        Button(
          String(
            localized: "common.ok", defaultValue: "OK",
            table: "Localizable", bundle: MobileL10n.bundle), role: .cancel
        ) {}
      }
    }

    private func load() async {
      loadFailed = false
      do {
        archives = try await service.databaseRecoveryArchives()
      } catch {
        archives = nil
        loadFailed = true
      }
    }

    private func prepare(_ archive: LorvexDatabaseRecoveryArchive) async {
      defer { requestedArchive = nil }
      do {
        let file = try await service.prepareDatabaseRecoveryExport(id: archive.id)
        try Task.checkCancellation()
        export = RecoveryFile(file: file)
      } catch {
        guard !Task.isCancelled else { return }
        exportFailed = true
        await load()
      }
    }

    private func finish(_ file: LorvexDatabaseRecoveryExport) {
      file.discard()
      export = nil
    }
  }

  private struct RecoveryFile: Identifiable {
    let file: LorvexDatabaseRecoveryExport
    var id: URL { file.url }
  }

  /// Copy the file through Files while keeping the ZIP on disk.
  private struct RecoveryFilePicker: UIViewControllerRepresentable {
    let file: LorvexDatabaseRecoveryExport
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
      let picker = UIDocumentPickerViewController(forExporting: [file.url], asCopy: true)
      picker.delegate = context.coordinator
      return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
      let onFinish: () -> Void

      init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

      func documentPicker(
        _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
      ) {
        onFinish()
      }

      func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onFinish()
      }
    }
  }
#endif
