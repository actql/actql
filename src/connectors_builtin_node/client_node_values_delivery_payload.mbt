///|
/// Borrow the saved Run and Publication for this acknowledged delivery.
#export_name("clientPrepareNodeValuesSdkPayload")
pub fn client_prepare_node_values_sdk_payload(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : ClientNodePublicationRead,
  reserve : ((Int64, Int64, String, FixedArray[String]) -> Int32?)?,
  retain_serializer : ((@publication.ResultDeliverySerializer) -> Bool)?,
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
  @client_local_run.LocalSDKPayloadPreparationIssue[ClientNodePublicationIssue],
] {
  @client_local_run.prepare_local_node_values_sdk_payload_encoding(
    delivery,
    max_row_bytes,
    input_chunk_bytes,
    (namespace_name, key, extent) => {
      read.point(namespace_name, key, extent.to_int64())
    },
    reserve=reserve.map(callback => {
      (bytes, rows, schema, fields) => {
        callback(bytes, rows, schema, FixedArray::from_array(fields[:]))
      }
    }),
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
      FixedArray::from_array(
        client_node_delivery_words([
          generation.size,
          generation.device.reinterpret_as_int64(),
          generation.inode.reinterpret_as_int64(),
        ])[:],
      ),
    )
  })
}
