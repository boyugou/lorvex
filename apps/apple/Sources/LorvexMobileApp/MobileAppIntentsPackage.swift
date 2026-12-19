#if os(iOS)
  import AppIntents
  import LorvexSystemIntents
  import LorvexWidgetExtension

  // WidgetKit resolves a configurable widget's default intent under the host app's bundle ID.
  struct MobileAppIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
      [WidgetConfigurationPackage.self, MobileShortcutsPackage.self]
    }
  }
#endif
