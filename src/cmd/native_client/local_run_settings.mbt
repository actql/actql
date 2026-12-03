///|
type LocalRunInstallation = @local_values.ClientLocalRunInstallationData

///|
type LocalValuesInstallation = @local_values.ClientLocalValuesInstallationData

///|
fn run_setting(
  object : @decode.ObjectView,
  key : String,
) -> @decode.Cursor raise ClientStop {
  @decode.lookup(object, key).unwrap_or_else(() => {
    stop("InvalidLocalRunInstallation")
  })
}

///|
fn run_text(
  object : @decode.ObjectView,
  key : String,
  maximum~ : Int32 = 4096,
) -> String raise ClientStop {
  guard @decode.text(run_setting(object, key)) is Ok(value) &&
    !value.is_empty() &&
    value.length() <= maximum else {
    stop("InvalidLocalRunInstallation")
  }
  value
}

///|
fn local_run_data_issue(
  issue : @local_values.ClientLocalRunInstallationDataIssue,
) -> String {
  match issue {
    InvalidLocalResultRetentionPolicy => "InvalidLocalResultRetentionPolicy"
    InvalidLocalRunInstallation => "InvalidLocalRunInstallation"
    InvalidLocalRunLimits => "InvalidLocalRunLimits"
    InvalidLocalRunLocation => "InvalidLocalRunLocation"
    InvalidLocalValuesInstallation => "InvalidLocalValuesInstallation"
    InvalidLocalValuesInstalledContracts =>
      "InvalidLocalValuesInstalledContracts"
    InvalidLocalValuesResultPolicyOriginal =>
      "InvalidLocalValuesResultPolicyOriginal"
  }
}

///|
fn local_run_installation(
  text : String,
) -> LocalRunInstallation raise ClientStop {
  // Actual decode/policy-admission attempts, never uses of retained DATA.
  native_timing_count(31)
  match
    @local_values.admit_client_local_run_installation_data(
      local_input_cursor(text),
    ) {
    Ok(value) => value
    Err(issue) => stop(local_run_data_issue(issue))
  }
}

///|
// Called only after the Host's original unaccepted intent, saved runtime
// correspondence and typed scalar profile have passed their existing Owners.
// This retains the selected Result Policy rather than renewing or replacing it.
fn local_current_values_installation(
  original : LocalValuesInstallation,
  assets : @run_host.ClientLocalProductAssets,
  installed_contracts : @local_values.ClientInstalledSequenceContracts,
) -> LocalValuesInstallation raise ClientStop {
  if assets.result_policy != original.result_policy_wire {
    stop("LocalValuesResultPolicyOriginalChanged")
  }
  {
    ..original,
    installed_contracts,
    _observed_registry_body: assets.registry,
    values_body: assets.values,
    fragment_body: Some(assets.fragment),
    ordered_body: assets.ordered,
  }
}
