import MCP

extension SystemContextToolCatalog {
  static let syncStatusTool = Tool(
    name: "get_sync_status",
    title: "Get Sync Status",
    description:
      "Mac sync_health and sync_advisory describe the whole workspace. A recent pass never "
      + "confirms delivery to another device. Check app_running, app_reported_sync, "
      + "cloud_outstanding_count, cloud_waiting_count, inbound_deferred_count, "
      + "inbound_quarantined_count and reseed_required. Open Lorvex on this Mac to resume sync. "
      + "sync_backend_kind is unknown until the app reports.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([:]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )
}
