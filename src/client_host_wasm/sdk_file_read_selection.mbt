///|
// Only the adopted Mock Project may derive the captured File selector from
// the original fixed read metadata. The actual File Plan or the saved Task
// and finite Run originals are checked by the respective caller.
fn sdk_mock_file_read_selection_needed(
  configuration : StoredRunConfiguration,
  sdk : StoredSDKRunConfiguration,
) -> Bool {
  let (_, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    sdk.read,
  )
  configuration.mock_project is Some(_) &&
  configuration.local_project is None &&
  connection == "local" &&
  @publication.local_sdk_result_read_selection_uses_installed_result_authority(
    sdk.read,
  ) &&
  !@publication.local_sdk_result_read_selection_uses_accepted_run_policy(
    sdk.read,
  )
}

///|
// A composed Local Model can derive the accepted-Run selector only from the
// adopted Local Project and its exact installed Model configuration.
fn sdk_local_model_file_read_selection_needed(
  configuration : StoredRunConfiguration,
  sdk : StoredSDKRunConfiguration,
) -> Bool {
  let (_, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    sdk.read,
  )
  configuration.local_project is Some(_) &&
  configuration.mock_project is None &&
  sdk.portable_model is Some(_) &&
  connection == configuration.tuple.connection &&
  @publication.local_sdk_result_read_selection_uses_installed_result_authority(
    sdk.read,
  ) &&
  !@publication.local_sdk_result_read_selection_uses_accepted_run_policy(
    sdk.read,
  )
}

///|
fn sdk_accepted_file_read_selection_capacity(
  sdk : StoredSDKRunConfiguration,
) -> (Int64, Int64)? {
  @host.client_local_accepted_source_read_selection_capacity(sdk.read)
}

///|
fn issue_sdk_accepted_file_read_selection(
  configuration : StoredRunConfiguration,
  sdk : StoredSDKRunConfiguration,
) -> Result[@publication.LocalSDKResultReadSelection, Int32] {
  guard sdk_mock_file_read_selection_needed(configuration, sdk) ||
    sdk_local_model_file_read_selection_needed(configuration, sdk) else {
    return Err(-32)
  }
  @host.issue_client_local_accepted_source_read_selection(sdk.profile, sdk.read).map_err(_ => {
      -32
    },
  )
}
