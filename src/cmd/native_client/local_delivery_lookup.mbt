///|
// Result lookup has explicit current Run and named-Result authority. A
// Submission, grant reference or historical attempt supplies no permission.
fn local_delivery_lookup_allowed(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
  result_name : String,
) -> Bool {
  native_timing_count(19)
  local_captured_run_operation_allowed(capture, settings, scope, "read") &&
  local_named_result_read_allowed(capture, settings, result_name)
}

///|
fn local_named_result_read_allowed(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  result_name : String,
) -> Bool {
  capture.authorize_in_original_read({
    principal: settings.principal,
    connection: settings.connection,
    resource: "result/" + result_name,
    operation: "read",
  })
  is Ok(Allow(_))
}

///|
fn LocalCommandPreparationOriginal::select_captured_reference_store(
  owner : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  original : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  namespace_id : String,
) -> (LocalRunInstallation, String) raise ClientStop {
  let settings = configuration.settings
  guard owner.journal is Some(actual) &&
    physical_equal(actual, original) &&
    original.original_host() is Some(actual_host) &&
    physical_equal(actual_host, host) &&
    owner.runtime is Some(runtime) else {
    stop("LocalRunObservationOriginalUnavailable")
  }
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunInstallationRequired")
  })
  local_host_result(
    original.bind_packaged_runtime_in_original_read(
      runtime,
      settings.principal,
      settings.connection,
      configuration.environment_name,
      run_file,
      "runtime.json",
    ),
  )
  |> ignore
  let run = configuration.run_installation(
    run_file,
    local_host_result(
      original.selected_configuration_in_original_read(run_file),
    ),
  )
  if run.namespace_id != namespace_id {
    stop("LocalOriginalRunReferenceMismatch")
  }
  let managed = local_host_result(original.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  (run, managed)
}

///|
// The original command owns the same adopted Store throughout the operation
// and closes it before releasing the Journal or returning public metadata.
fn LocalCommandPreparationOriginal::open_captured_reference_store(
  owner : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  original : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  sqlite : @local_sqlite.Library,
  namespace_id : String,
  stream_delivery~ : Bool = false,
) -> @local_store.Store raise ClientStop {
  let (run, managed) = owner.select_captured_reference_store(
    host, original, configuration, namespace_id,
  )
  if stream_delivery {
    guard owner.business is Some(business) &&
      business.profile.kind == SavedResultRead &&
      business.operation is Some(operation) else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    command_preparation_result(
      operation.activate().map_err(issue => CommandStoreOperation(issue)),
    )
    owner.open_business_store(
      sqlite,
      managed,
      run,
      owner.expected_publication_root(),
    )
  } else {
    owner.open_run_observation_store(sqlite, managed, run)
  }
}

///|
fn local_delivery_contract_json(
  contract : @publication.PublicationContract,
) -> Json raise ClientStop {
  guard @publication.publication_contract_check_limits(
      contract, 65536, 8192, 64,
    )
    is Ok(_) else {
    stop("LocalDeliveryOriginalInvalid")
  }
  @json.parse(@publication.publication_contract_json(contract)) catch {
    _ => stop("LocalDeliveryOriginalInvalid")
  }
}

///|
// Metadata-only use of the existing original-Submission/Result owners. Read
// admission, byte disclosure and receipt creation are deliberately unavailable
// in this service; lookup cannot invoke any of these hooks or advance a Run.
fn local_delivery_attempt_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  input_root : String,
  child : @argparse.Matches,
  prepared~ : (
    LocalCommandPreparationOriginal,
    LocalCommandConfiguration,
    @local_host.NativeLocalJournalCapture,
  ),
) -> String raise ClientStop {
  let (owner, configuration, original) = prepared
  let capture = Some(original)
  let scope = local_host_result(
    host.authority_scope_cid(
      settings.principal,
      settings.connection,
      crypto,
      capture~,
    ),
  )
  let authority = original
    .admit_run_read_in_original_read(settings.principal, settings.connection)
    .unwrap_or_else(() => stop("LocalDeliveryLookupAuthorizationDenied"))
  if authority.run_read_scope() != scope {
    stop("LocalDeliveryLookupAuthorizationDenied")
  }
  let result_name = required(child, "result-name")
  let purpose = required(child, "purpose")
  let attempt_id = required(child, "attempt-id")
  if result_name.is_empty() ||
    result_name.length() > 128 ||
    purpose.is_empty() ||
    purpose.length() > 256 ||
    attempt_id.is_empty() ||
    attempt_id.length() > 256 {
    stop("InvalidLocalDeliveryLookup")
  }
  if !local_named_result_read_allowed(original, settings, result_name) {
    stop("LocalDeliveryLookupAuthorizationDenied")
  }
  let current = () => authority.current_in_original_run_read(original)
  let selected = local_captured_read_run_selection(
    original,
    settings,
    input_root,
    child,
    scope,
    current,
    authority=Some(authority),
  )
  if !current() {
    stop("LocalDeliveryLookupAuthorizationDenied")
  }
  let store = owner.open_captured_reference_store(
    host,
    original,
    configuration,
    sqlite,
    selected.namespace_id,
  )
  let reply = {
    let authority = @local_result.install_native_result_access_authority(
      _ => false,
      _ => None,
      _ => false,
      authorize_lookup=Some(queried => {
        queried.namespace_id == selected.namespace_id &&
        queried.authority_scope_cid == scope &&
        queried.run_definition_cid == selected.run_definition_cid &&
        queried.principal_id == settings.principal &&
        queried.purpose == purpose &&
        queried.result_name == result_name &&
        queried.attempt_id == attempt_id &&
        current()
      }),
    )
    let service = @local_result.install_native_result_access_service(
      store, authority, local_utc_now, 65536, 8192, 64, 65536, 16384,
    ).unwrap_or_else(() => stop("LocalDeliveryLookupUnavailable"))
    let selection : @local_host.NativeClientDeliveryAttemptSelection = {
      namespace_id: selected.namespace_id,
      principal_id: settings.principal,
      purpose,
      result_name,
      attempt_id,
    }
    let now = @env.now().to_double()
    let lookup = original.lookup_submitted_delivery_attempt_in_original_read(
      selected.submission,
      scope,
      current,
      now,
      service,
      selection,
    )
    let observed = match lookup {
      Ok(value) => value
      Err(_) => stop("LocalDeliveryLookupUnavailable")
    }
    let fields : Map[String, Json] = Map([
      ("kind", Json::string("local_delivery_attempt_lookup")),
      ("ref", selected.reference),
      ("resultName", Json::string(result_name)),
      ("purpose", Json::string(purpose)),
      ("attemptId", Json::string(attempt_id)),
    ])
    match observed {
      None => fields["history"] = Json::string("unresolved")
      Some(original) => {
        fields["history"] = Json::string("retained")
        fields["attempt"] = local_delivery_contract_json(original.attempt)
        fields["record"] = match original.record {
          None => Json::null()
          Some(record) => local_delivery_contract_json(record)
        }
        fields["hostReleaseReceipt"] = match original.host_release_receipt {
          None => Json::null()
          Some(receipt) => local_delivery_contract_json(receipt)
        }
      }
    }
    encode_request_json(Json::object(fields), 65536)
  }
  if !current() {
    stop("LocalDeliveryLookupAuthorizationDenied")
  }
  reply
}
