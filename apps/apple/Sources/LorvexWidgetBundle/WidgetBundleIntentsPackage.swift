#if os(iOS)
  import AppIntents
  import LorvexWidgetExtension

  struct WidgetBundleIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
      [WidgetConfigurationPackage.self]
    }
  }
#endif
