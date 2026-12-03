///|
#export_name("clientReadNodeValuesSdkDeliveryAttempt")
pub fn client_read_node_values_sdk_delivery_attempt(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  max_results : Int32,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[
  String,
  @client_local_run.LocalSDKReadDeliveryObservationIssue[Int32],
] {
  @client_local_run.read_local_node_values_sdk_delivery_attempt(
    saved,
    owner,
    view,
    result_name,
    principal,
    purpose,
    attempt_id,
    max_results,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        read,
        namespace_name,
        key,
        extent.to_int64(),
      )
    },
    () => if current() { Ok(()) } else { Err(1) },
  )
}
