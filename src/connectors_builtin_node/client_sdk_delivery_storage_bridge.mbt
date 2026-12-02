///|
#export_name("clientVisitSdkDeliveryStoragePlan")
pub fn client_visit_sdk_delivery_storage_plan(
  plan : @client_local_run.LocalSDKDeliveryStoragePlan,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  plan.visit_physical_words(guard_row, mutation)
}
