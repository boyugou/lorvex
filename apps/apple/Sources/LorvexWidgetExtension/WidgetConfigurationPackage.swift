#if os(iOS)
  import AppIntents
  import LorvexWidgetIntents

  public struct WidgetConfigurationPackage: AppIntentsPackage {
    public static var includedPackages: [any AppIntentsPackage.Type] {
      [WidgetActionsPackage.self]
    }
  }
#endif
