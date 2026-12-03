///|
/// Framing, funded encoding, and sink-progress calls for the selected payload. The
/// Host must call the sink with a separate buffer and report its actual return.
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

///|
#export_name("clientNodeValuesSdkPayloadSteps")
pub fn client_node_values_sdk_payload_steps__js(
  js_arg_0 : @client_local_run.LocalNodeValuesSDKPayload,
) -> (
  () -> Result[Unit, @client_local_run.LocalSDKPayloadEncodingIssue],
  (Bytes, Bool) -> Result[
    (
      FixedArray[String],
      () -> Result[Bytes, @client_local_run.LocalSDKPayloadEncodingIssue],
    ),
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
  (Bool) -> Result[
    FixedArray[Double],
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
  (Int32, (Int32) -> Bool) -> Result[
    Unit,
    @client_local_run.LocalSDKPayloadEncodingIssue,
  ],
) {
  let js_boundary_export_result = client_node_values_sdk_payload_steps(js_arg_0)
  let (
    js_boundary_field_0,
    js_boundary_field_1,
    js_boundary_field_2,
    js_boundary_field_3,
  ) = js_boundary_export_result
  (
    js_boundary_field_0,
    {
      let js_boundary_callback_4 = js_boundary_field_1
      let js_boundary_callback_wrapper_5 = fn(
        js_boundary_argument_6 : Bytes,
        js_boundary_argument_7 : Bool,
      ) -> Result[
        (
          FixedArray[String],
          () -> Result[Bytes, @client_local_run.LocalSDKPayloadEncodingIssue],
        ),
        @client_local_run.LocalSDKPayloadEncodingIssue,
      ] {
        let js_boundary_returned_8 = js_boundary_callback_4(
          js_boundary_argument_6, js_boundary_argument_7,
        )
        match js_boundary_returned_8 {
          Ok(js_boundary_success_9) =>
            Ok(
              {
                let (js_boundary_field_11, js_boundary_field_12) = js_boundary_success_9
                (
                  FixedArray::from_array(js_boundary_field_11[:]),
                  js_boundary_field_12,
                )
              },
            )
          Err(js_boundary_error_10) => Err(js_boundary_error_10)
        }
      }
      js_boundary_callback_wrapper_5
    },
    {
      let js_boundary_callback_13 = js_boundary_field_2
      let js_boundary_callback_wrapper_14 = fn(
        js_boundary_argument_15 : Bool,
      ) -> Result[
        FixedArray[Double],
        @client_local_run.LocalSDKPayloadEncodingIssue,
      ] {
        let js_boundary_returned_16 = js_boundary_callback_13(
          js_boundary_argument_15,
        )
        match js_boundary_returned_16 {
          Ok(js_boundary_success_17) =>
            Ok(FixedArray::from_array(js_boundary_success_17[:]))
          Err(js_boundary_error_18) => Err(js_boundary_error_18)
        }
      }
      js_boundary_callback_wrapper_14
    },
    js_boundary_field_3,
  )
}
