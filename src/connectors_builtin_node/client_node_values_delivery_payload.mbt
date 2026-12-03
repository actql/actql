///|
/// Borrow the authorized, current Run and Publication read once for the
/// original acknowledged delivery. The file reader is admitted separately.
pub fn client_prepare_node_values_sdk_payload(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int32,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  reserve : ((Int32, Int32, String, Array[String]) -> Int32?)?,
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
  ),
  @client_local_run.LocalSDKPayloadPreparationIssue[Int32],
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
  max_results : Int32,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Unit, @client_local_run.LocalSDKReadPayloadCodecIssue[Int32]] {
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

///|
#export_name("clientPrepareNodeValuesSdkPayload")
pub fn client_prepare_node_values_sdk_payload__js(
  js_arg_0 : @client_local_run.LocalNodeValuesSDKDelivery,
  js_arg_1 : @publication_host.ClientLocalSavedRunOriginal,
  js_arg_2 : @authorization.AdmittedAccountConfiguration,
  js_arg_3 : @publication.PublicationCommitPreparation,
  js_arg_4 : @publication.PublicationCommitReadView,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : ClientNodeSubmissionPhysicalRead,
  js_arg_11 : () -> Bool,
  js_arg_12 : ((Int32, Int32, String, FixedArray[String]) -> Int32?)?,
  js_arg_13 : ((@publication.ResultDeliverySerializer) -> Bool)?,
) -> Result[
  (
    @client_local_run.LocalNodeValuesSDKPayload,
    String,
    String,
    String,
    String,
    String,
    FixedArray[Double],
  ),
  @client_local_run.LocalSDKPayloadPreparationIssue[Int32],
] {
  let js_boundary_export_result = client_prepare_node_values_sdk_payload(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    match js_arg_12 {
      Some(js_boundary_present_0) =>
        Some(
          {
            let js_boundary_callback_1 = js_boundary_present_0
            let js_boundary_callback_wrapper_2 = fn(
              js_boundary_argument_3 : Int32,
              js_boundary_argument_4 : Int32,
              js_boundary_argument_5 : String,
              js_boundary_argument_6 : Array[String],
            ) -> Int32? {
              let js_boundary_returned_7 = js_boundary_callback_1(
                js_boundary_argument_3,
                js_boundary_argument_4,
                js_boundary_argument_5,
                FixedArray::from_array(js_boundary_argument_6[:]),
              )
              js_boundary_returned_7
            }
            js_boundary_callback_wrapper_2
          },
        )
      None => None
    },
    js_arg_13,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_8) =>
      Ok(
        {
          let (
            js_boundary_field_10,
            js_boundary_field_11,
            js_boundary_field_12,
            js_boundary_field_13,
            js_boundary_field_14,
            js_boundary_field_15,
            js_boundary_field_16,
          ) = js_boundary_success_8
          (
            js_boundary_field_10,
            js_boundary_field_11,
            js_boundary_field_12,
            js_boundary_field_13,
            js_boundary_field_14,
            js_boundary_field_15,
            FixedArray::from_array(js_boundary_field_16[:]),
          )
        },
      )
    Err(js_boundary_error_9) => Err(js_boundary_error_9)
  }
}
