///|
/// Framing, funded encoding, and sink-progress calls for the selected payload. The
/// Host must call the sink with a separate buffer and report its actual return.
#export_name("clientNodeValuesSdkPayloadSteps")
pub fn client_node_values_sdk_payload_steps(
  payload : @client_local_run.LocalNodeValuesSDKPayload,
) -> (
  () -> Result[Unit, @client_local_run.LocalSDKPayloadEncodingIssue],
  (Bytes, Bool) -> Result[
    (
      Array[String],
      () -> Result[Bytes, @client_local_run.LocalSDKPayloadEncodingIssue],
    ),
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
  (Bool) -> Result[
    Array[Double],
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
  (Int32, (Int32) -> Bool) -> Result[
    Unit,
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
) {
  let encoding = payload.encoder()
  (
    () => encoding.prepare_input(),
    (chunk, eof) => {
      encoding
      .stage_chunk(chunk, eof)
      .map(original => (original.rows(), () => original.encode()))
    },
    empty => {
      let result = if empty {
        encoding.observe_empty_output()
      } else {
        encoding.confirm_chunk()
      }
      result.map(total => client_node_delivery_words([total]))
    },
    (chunk_bytes, fund) => encoding.grow_input(chunk_bytes, fund),
  )
}
