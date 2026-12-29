///|
#export_name("strategyRemoteGatewayRetainedReceipts")
pub fn strategy_remote_gateway_retained_receipts() -> (String, String) -> (() -> Unit)? {
  @remote.gateway_retained_receipts()
}
