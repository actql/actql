///|
/// Existing Native Run configuration DATA diagnostics.
#derive(Eq, Debug)
pub(all) enum ClientLocalRunInstallationDataIssue {
  InvalidLocalResultRetentionPolicy
  InvalidLocalRunInstallation
  InvalidLocalRunLimits
  InvalidLocalRunLocation
  InvalidLocalValuesInstallation
  InvalidLocalValuesInstalledContracts
  InvalidLocalValuesResultPolicyOriginal
}

///|
priv suberror LocalRunInstallationDataStop {
  LocalRunInstallationDataStop(ClientLocalRunInstallationDataIssue)
}

///|
// Explicit installed Run/Result settings, retained by the adoption Owner.
// Admission opens no Store, executes no Program, and issues no delivery grant.
pub(all) struct ClientLocalRunInstallationData {
  namespace_id : String
  store_name : String
  store_authority_cid : String
  store_capacity_bytes : Int64
  store_objects : Int64
  store_record_bytes : Int64
  result_payload_bytes : Int64
  retention : @publication.PublicationContract
  retention_policy_wire : String
  request_limits : @resources.LedgerLimits
  source_free : ClientLocalValuesInstallationData?
  compute_engine : @decode.Cursor?
}

///|
fn local_run_data_setting(
  object : @decode.ObjectView,
  key : String,
) -> @decode.Cursor raise LocalRunInstallationDataStop {
  @decode.lookup(object, key).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  })
}

///|
fn local_run_data_text(
  object : @decode.ObjectView,
  key : String,
  maximum~ : Int32 = 4096,
) -> String raise LocalRunInstallationDataStop {
  guard @decode.text(local_run_data_setting(object, key)) is Ok(value) &&
    !value.is_empty() &&
    value.length() <= maximum else {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  }
  value
}

///|
fn local_run_data_quantity(
  object : @decode.ObjectView,
  key : String,
  maximum : Int64,
  minimum~ : Int64 = 0L,
) -> Int64 raise LocalRunInstallationDataStop {
  guard @decode.safe_integer(local_run_data_setting(object, key)) is Ok(value) &&
    value >= minimum &&
    value <= maximum else {
    raise LocalRunInstallationDataStop(InvalidLocalRunLimits)
  }
  value
}

///|
fn local_run_data_publication_target(
  run : @decode.ObjectView,
) -> (String, String) raise LocalRunInstallationDataStop {
  let namespace_id = local_run_data_text(run, "namespace_id", maximum=128)
  let authority = local_run_data_text(run, "store_authority_cid", maximum=71)
  if !authority.has_prefix("sha256:") || authority.length() != 71 {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  }
  for index in 7..<authority.length() {
    let unit = authority[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
    }
  }
  (namespace_id, authority)
}

///|
/// Project the selected Store from the already admitted Run original.
/// The caller still checks complete settings, the Run and current authority.
pub fn client_local_run_installation_publication_target(
  cursor : @decode.Cursor,
) -> Result[(String, String), ClientLocalRunInstallationDataIssue] {
  try {
    guard @decode.open_object(cursor) is Ok(root) &&
      local_run_data_text(root, "version") == "actql-config/0.1" &&
      @decode.open_object(local_run_data_setting(root, "native")) is Ok(native) &&
      @decode.open_object(local_run_data_setting(native, "run")) is Ok(run) else {
      return Err(InvalidLocalRunInstallation)
    }
    Ok(local_run_data_publication_target(run))
  } catch {
    LocalRunInstallationDataStop(issue) => Err(issue)
  }
}

///|
fn local_run_request_limits(
  run : @decode.ObjectView,
) -> @resources.LedgerLimits raise LocalRunInstallationDataStop {
  let memory = @decode.lookup(run, "request_memory").map(cursor => {
    let fields = @decode.closed_object(cursor, [
      "retained_bytes", "execution_bytes",
    ]).unwrap_or_else(() => {
      raise LocalRunInstallationDataStop(InvalidLocalRunLimits)
    })
    let quantity = (key : String) => {
      local_run_data_quantity(fields, key, 9007199254740991L, minimum=1L)
    }
    (quantity("retained_bytes"), quantity("execution_bytes"))
  })
  client_local_preparation_initial_limits(
    client_local_resource_policy(),
    retained_bytes=memory.map(pair => pair.0),
    execution_bytes=memory.map(pair => pair.1),
  ).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalRunLimits)
  })
}

///|
fn local_run_installation_data(
  cursor : @decode.Cursor,
  compute : Bytes?,
  installed : ClientInstalledSequenceContracts?,
) -> ClientLocalRunInstallationData raise LocalRunInstallationDataStop {
  let root = @decode.closed_object(cursor, ["version", "native"]).unwrap_or_else(() => {
      raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
    },
  )
  guard local_run_data_text(root, "version") == "actql-config/0.1" else {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  }
  let native = @decode.closed_object(local_run_data_setting(root, "native"), [
    "run",
  ]).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  })
  let run = @decode.closed_object(
    local_run_data_setting(native, "run"),
    @publication_host.client_local_run_installation_fields(),
  ).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalRunInstallation)
  })
  let component = local_run_data_text(run, "store_name", maximum=128)
  if component == "." ||
    component == ".." ||
    component.contains("/") ||
    component.contains("\\") ||
    component.contains("\u{0000}") {
    raise LocalRunInstallationDataStop(InvalidLocalRunLocation)
  }
  let (namespace_id, authority) = local_run_data_publication_target(run)
  let payload = local_run_data_quantity(run, "store_capacity_bytes", 536870912L)
  let record = local_run_data_quantity(
    run,
    "store_record_bytes",
    536870912L,
    minimum=1L,
  )
  let result = local_run_data_quantity(run, "result_payload_bytes", 536870912L)
  if result > payload {
    raise LocalRunInstallationDataStop(InvalidLocalRunLimits)
  }
  // A complete original is admitted, including its self CID. The CLI never
  // seals a caller body with a newly generated identity to hide a mismatch.
  let retention_policy_wire = local_run_data_text(
    run,
    "retention_policy_wire",
    maximum=8192,
  )
  let retention = @publication.admit_publication_contract(
    "result_retention_policy", retention_policy_wire, 8192, 64, 8,
  ).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalResultRetentionPolicy)
  })
  {
    namespace_id,
    store_name: component,
    store_authority_cid: authority,
    store_capacity_bytes: payload,
    store_objects: local_run_data_quantity(
      run,
      "store_objects",
      2147483647L,
      minimum=1L,
    ),
    store_record_bytes: record,
    result_payload_bytes: result,
    retention,
    retention_policy_wire,
    request_limits: local_run_request_limits(run),
    source_free: match @decode.lookup(run, "source_free") {
      Some(values) =>
        Some(local_values_installation_data(values, compute, installed))
      None if compute is Some(_) =>
        raise LocalRunInstallationDataStop(InvalidLocalValuesInstallation)
      None => None
    },
    compute_engine: @decode.lookup(run, "compute_engine"),
  }
}

///|
// Installed Compute contract bodies and Result Policy are configuration
// originals selected by the adoption Owner. They confer no I/O or read grant.
pub(all) struct ClientLocalValuesInstallationData {
  // Exact registry wire of the installed original.
  _observed_registry_body : String
  installed_contracts : ClientInstalledSequenceContracts
  values_body : String
  fragment_body : String?
  ordered_body : String?
  values_max_rows : Int32?
  max_work : Int32?
  result_policy_cid : String
  result_policy_wire : String
}

///|
fn local_values_installation_data(
  cursor : @decode.Cursor,
  compute : Bytes?,
  installed : ClientInstalledSequenceContracts?,
) -> ClientLocalValuesInstallationData raise LocalRunInstallationDataStop {
  let settings = @decode.closed_object(
    cursor,
    @publication_host.client_local_run_source_free_fields(),
  ).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalValuesInstallation)
  })
  let cid = local_run_data_text(settings, "result_policy_cid", maximum=71)
  let wire = local_run_data_text(settings, "result_policy_wire", maximum=8192)
  @publication_host.admit_source_free_result_policy_body(
    cid, wire, 8192, 512, 8,
  ).unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalValuesResultPolicyOriginal)
  })
  |> ignore
  let registry_body = local_run_data_text(settings, "registry", maximum=65536)
  let values_body = local_run_data_text(settings, "values", maximum=65536)
  let fragment_body = match @decode.lookup(settings, "fragment") {
    None => None
    Some(_) => Some(local_run_data_text(settings, "fragment", maximum=65536))
  }
  let ordered_body = match @decode.lookup(settings, "ordered") {
    None => None
    Some(_) => Some(local_run_data_text(settings, "ordered", maximum=65536))
  }
  let values_max_rows = @decode.lookup(settings, "values_max_rows").map(_ => {
    local_run_data_quantity(
      settings,
      "values_max_rows",
      2147483647L,
      minimum=1L,
    ).to_int()
  })
  let selected = match compute {
    None =>
      select_installed_sequence_contracts(
        registry_body, values_body, fragment_body, ordered_body, installed,
      )
    Some(body) => {
      guard fragment_body is Some(fragment) else {
        raise LocalRunInstallationDataStop(InvalidLocalValuesInstalledContracts)
      }
      admit_client_local_shared_compute_original(
        body, registry_body, values_body, fragment, ordered_body, installed,
      )
    }
  }
  let installed_contracts = selected.unwrap_or_else(() => {
    raise LocalRunInstallationDataStop(InvalidLocalValuesInstalledContracts)
  })
  {
    _observed_registry_body: registry_body,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    values_max_rows,
    max_work: @decode.lookup(settings, "max_work").map(_ => {
      local_run_data_quantity(settings, "max_work", 2147483647L, minimum=1L).to_int()
    }),
    result_policy_cid: cid,
    result_policy_wire: wire,
  }
}

///|
/// Admit the original, already funded Native Run document. This opens no
/// Store and does not select any execution or delivery authorization.
pub fn admit_client_local_run_installation_data(
  cursor : @decode.Cursor,
  installed~ : ClientInstalledSequenceContracts? = None,
) -> Result[ClientLocalRunInstallationData, ClientLocalRunInstallationDataIssue] {
  Ok(local_run_installation_data(cursor, None, installed)) catch {
    LocalRunInstallationDataStop(issue) => Err(issue)
  }
}

///|
/// The shared retained installation additionally binds its exact SDK Compute
/// original to the same Native Run contract bodies.
pub fn admit_client_local_shared_run_installation_data(
  cursor : @decode.Cursor,
  compute : Bytes,
  installed : ClientInstalledSequenceContracts?,
) -> Result[ClientLocalRunInstallationData, ClientLocalRunInstallationDataIssue] {
  Ok(local_run_installation_data(cursor, Some(compute), installed)) catch {
    LocalRunInstallationDataStop(issue) => Err(issue)
  }
}

///|
/// Retain the same DATA admission for callers holding a source-free portion.
pub fn admit_client_local_values_installation_data(
  cursor : @decode.Cursor,
) -> Result[
  ClientLocalValuesInstallationData,
  ClientLocalRunInstallationDataIssue,
] {
  Ok(local_values_installation_data(cursor, None, None)) catch {
    LocalRunInstallationDataStop(issue) => Err(issue)
  }
}

///|
/// Admit Store and retention settings from the standard Local installation.
/// The two original files come from the same live adoption. The returned
/// settings cannot open a Store or authorize a Result delivery.
pub fn admit_client_local_standard_saved_store(
  source_path : String,
  principal : String,
  store_original : Bytes,
  retention_original : Bytes,
  sdk_read : @publication.LocalSDKResultReadSelection,
) -> Result[ClientLocalRunInstallationData, ClientLocalRunInstallationDataIssue] {
  guard @publication_host.client_local_product_store_authority_for_original(
      source_path, principal, store_original,
    )
    is Ok(store_authority_cid) else {
    return Err(InvalidLocalRunLocation)
  }
  let retention_policy_wire = @utf8.decode(retention_original) catch {
    _ => return Err(InvalidLocalResultRetentionPolicy)
  }
  guard @publication.admit_publication_contract(
      "result_retention_policy", retention_policy_wire, 8192, 512, 8,
    )
    is Ok(retention) &&
    @publication.result_retention_intervals_valid(retention) else {
    return Err(InvalidLocalResultRetentionPolicy)
  }
  let (_, _, _, _, _, result_payload_bytes, _) = @publication.local_sdk_result_read_selection_parameters(
    sdk_read,
  )
  let capacity_bytes = Int64::max(8388608L, result_payload_bytes)
  Ok({
    namespace_id: "local",
    store_name: @publication_host.client_local_publication_results_directory(),
    store_authority_cid,
    store_capacity_bytes: capacity_bytes,
    // Without an explicit count, every nonempty object is already byte-bounded.
    store_objects: capacity_bytes,
    store_record_bytes: 1048576L,
    result_payload_bytes,
    retention,
    retention_policy_wire,
    request_limits: client_local_preparation_initial_limits(
      client_local_resource_policy(),
    ).unwrap(),
    source_free: None,
    compute_engine: None,
  })
}
