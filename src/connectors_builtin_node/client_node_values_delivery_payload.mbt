///|
/// Borrow the authorized, current Run and Publication read once for the
/// original acknowledged delivery. The file reader is admitted separately.
#export_name("clientPrepareNodeValuesSdkPayload")
pub fn client_prepare_node_values_sdk_payload(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  max_row_bytes : Int,
  input_chunk_bytes : Int,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  reserve : ((Int, Int, String, Array[String]) -> Int?)?,
  retain_serializer : ((@publication.ResultDeliverySerializer) -> Bool)?,
) -> Result[
  (
    @client_local_run.LocalNodeValuesSDKPayload,
    String,
    String,
    String,
    String,
    String,
    Array[Double],
    (
      @authorization.AdmittedAccountConfiguration,
      String,
      String,
      ClientNodeSubmissionPhysicalRead,
      () -> Bool,
    ) -> Result[Unit, @client_local_run.LocalSDKReadPayloadCodecIssue[Int]],
  ),
  @client_local_run.LocalSDKPayloadPreparationIssue[Int],
] {
  @client_local_run.prepare_local_node_values_sdk_payload_encoding(
    delivery,
    saved,
    account,
    owner,
    view,
    attempt_id,
    observed_at,
    max_results,
    max_row_bytes,
    input_chunk_bytes,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        read,
        namespace_name,
        key,
        extent.to_int64(),
      )
    },
    () => if current() { Ok(()) } else { Err(1) },
    2,
    reserve~,
    retain_serializer~,
  ).map(result => {
    let (payload, material) = result
    let (name, generation) = payload.physical_original()
    (
      payload,
      material.material_generation_cid,
      material.store_authority_cid,
      material.durable_result_binding_cid,
      material.physical_sha256,
      name,
      client_node_delivery_words([
        generation.size,
        generation.device.reinterpret_as_int64(),
        generation.inode.reinterpret_as_int64(),
      ]),
      (account, attempt_id, observed_at, read, current) => {
        @client_local_run.validate_local_node_values_sdk_payload_original_current(
          delivery,
          payload,
          account,
          attempt_id,
          observed_at,
          (namespace_name, key, extent) => {
            client_node_submission_read_point(
              read,
              namespace_name,
              key,
              extent.to_int64(),
            )
          },
          () => if current() { Ok(()) } else { Err(1) },
          2,
        )
      },
    )
  })
}

///|
#export_name("clientObserveNodeValuesSdkPayloadCurrent")
pub fn client_observe_node_values_sdk_payload_current(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Unit, @client_local_run.LocalSDKReadPayloadCodecIssue[Int]] {
  @client_local_run.validate_local_node_values_sdk_payload_current(
    delivery,
    payload,
    saved,
    account,
    owner,
    view,
    attempt_id,
    observed_at,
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
    2,
  )
}
