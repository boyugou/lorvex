import Foundation
import LorvexCore

extension MobileStore {
  /// Exports the selected categories in the given format and returns the file
  /// bytes ready to share. JSON/CSV are UTF-8 encodings of the rendered string;
  /// ZIP is a `.zip` package with one JSON file per category plus a manifest.
  ///
  /// Returns nil when an export is already running, no categories are selected,
  /// or the core read fails (with `errorMessage` set in the failure case).
  public func exportData(
    format: MobileDataExportFormat,
    categories: Set<LorvexDataExportCategory>
  ) async -> Data? {
    await prepareDataExport(format: format, categories: categories)?.data
  }

  func prepareDataExport(
    format: MobileDataExportFormat,
    categories: Set<LorvexDataExportCategory>
  ) async -> LorvexPreparedDataExport? {
    guard !isExportingData, !categories.isEmpty else { return nil }
    isExportingData = true
    defer { isExportingData = false }

    do {
      let entities = LorvexDataExportCategory.allCases
        .filter { categories.contains($0) }
        .map(\.rawValue)
      return try await core.prepareDataExport(
        entities: entities, format: format.rawValue,
        appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        generatedAt: LorvexDateFormatters.iso8601.string(from: Date()))
    } catch {
      await presentUserFacingError(error)
      return nil
    }
  }
}
