///|
// Pure product configuration assembly. These originals must still pass the
// existing exclusive adoption, current Account, Policy and physical Owners.
// Calling this function is neither adoption nor an execution/read permission.
pub(all) struct ClientLocalProductAssets {
  environment : String
  registry : String
  values : String
  fragment : String
  ordered : String?
  result_policy : String
}

///|
/// Common original bodies only, not a Native profile or authority token.
/// Persist these at explicit adoption; restore the authenticated originals
/// instead of invoking the assembler again to replace custody or expiry.
pub(all) struct ClientLocalProductCommonOriginals {
  account : Bytes
  retention_dependencies : Bytes
  retention_policy : Bytes
  store : Bytes
  result_policy : Bytes
}

///|
priv struct ProductInstalledBootstrapAccount {
  wire : String
  principal : String
  control_connection : String
}

///|
priv struct ProductCommonAssembly {
  control_connection : String
  account : String
  retention_dependencies : String
  retention_policy : String
  store : String
  result_policy : String
  evidence : String
  expires : String
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalProductConfigurationIssue {
  InvalidLocation
  InvalidObservationTime
  InvalidEnvironment
  UnsupportedAsset
  InvalidResultPolicy
  ConfigurationLimit
}

///|
fn product_absolute_location(path : String) -> Bool {
  if !path.has_prefix("/") ||
    path.length() > 4096 ||
    path.length() < 2 ||
    path.has_suffix("/") ||
    path.contains("\u{0000}") {
    return false
  }
  let parts = path.split("/").to_array()
  for index in 1..<parts.length() {
    if parts[index].is_empty() || parts[index] == "." || parts[index] == ".." {
      return false
    }
  }
  true
}

///|
/// Resolve the existing bounded POSIX Project location without opening it.
pub fn resolve_client_project_path(
  directory : String,
  selected : String,
  ordinary_file~ : Bool = false,
  ordinary_directory~ : Bool = false,
) -> String? {
  if (directory != "/" && !product_absolute_location(directory)) ||
    (!ordinary_file && directory.contains("\\")) ||
    selected.is_empty() ||
    selected.length() > 4096 ||
    (!ordinary_file && selected.contains("\\")) ||
    selected.contains("\u{0000}") {
    return None
  }
  let combined = if selected.has_prefix("/") {
    selected
  } else {
    directory + "/" + selected
  }
  let parts = []
  for part in combined.split("/") {
    match part {
      "" | "." => ()
      ".." => {
        guard parts.pop() is Some(_) else { return None }
      }
      _ => parts.push(part.to_owned())
    }
  }
  let absolute = "/" + parts.join("/")
  if (ordinary_file && ordinary_directory && absolute == "/") ||
    product_absolute_location(absolute) {
    Some(absolute)
  } else {
    None
  }
}

///|
fn product_wire(
  value : Json,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  try {
    let canonical = @canonical.from_json(value, 8192, 64, 65536)
    Ok(@canonical.stringify_value(canonical, 65536, 8192, 64))
  } catch {
    _ => Err(ConfigurationLimit)
  }
}

///|
fn product_asset_value(
  wire : String,
) -> Result[@canonical.CanonicalValue, ClientLocalProductConfigurationIssue] {
  let original = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    }) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedAsset)
  }
  Ok(@canonical.from_source(original, 8192, 64, 65536)) catch {
    _ => Err(UnsupportedAsset)
  }
}

///|
fn product_default_account_wire(
  principal : String,
  connection : String,
  original_result_read : Bool,
) -> String raise ProductConfigurationFailure {
  product_require(
    product_wire(
      product_object([
        ("version", Json::string("actql-execution-account-config/0.1")),
        ("account_id", Json::string(principal)),
        (
          "entries",
          Json::array([
            product_object([
              (
                "entry_id",
                Json::string(
                  if original_result_read {
                    @authorization.local_original_result_read_entry_id
                  } else {
                    "local-result-read"
                  },
                ),
              ),
              ("principal", product_selector(principal)),
              ("connection", product_selector(connection)),
              (
                "resource",
                product_selector(
                  if original_result_read {
                    @authorization.local_original_result_read_resource
                  } else {
                    "result/answer"
                  },
                ),
              ),
              ("operation", product_selector("read")),
              ("outcome", Json::string("allow")),
              ("exclusions", Json::array([])),
            ]),
            product_object([
              ("entry_id", Json::string("local-run-control")),
              ("principal", product_selector(principal)),
              ("connection", product_selector(connection)),
              ("resource", product_selector("run")),
              (
                "operation",
                product_object([
                  (
                    "any_of",
                    product_texts(["cancel", "publish", "read", "submit"]),
                  ),
                ]),
              ),
              ("outcome", Json::string("allow")),
              ("exclusions", Json::array([])),
            ]),
          ]),
        ),
      ]),
    ),
  )
}

///|
/// Exact prototype for the automatic CLI Product Account. A provenance check
/// at the explicit Project setter must also select that Product entrance.
pub fn client_local_product_has_automatic_account(
  account : @authorization.AdmittedAccountConfiguration,
) -> Bool {
  let (principal, connection) = client_local_product_default_control()
  account.retains_original_bytes(
    @utf8.encode(product_default_account_wire(principal, connection, true)),
  ) catch {
    _ => false
  }
}

///|
fn product_object(fields : Array[(String, Json)]) -> Json {
  Json::object(Map::from_array(fields))
}

///|
fn product_texts(values : Array[String]) -> Json {
  Json::array(values.map(Json::string))
}

///|
fn product_selector(value : String) -> Json {
  product_object([("any_of", product_texts([value]))])
}

///|
fn product_cid(wire : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(wire))
}

///|
/// Shared by the first Local adoption and the Infer execution ceiling.
/// A smaller adopted ceiling still limits every individual request.
pub const STANDARD_MODEL_REQUEST_BYTES : Int64 = 65536L

///|
/// Select the default checking policy before first Local adoption. Installed
/// policy originals are restored as issued. Ordinary materialization is
/// bounded by the execution and publication capacities.
pub fn client_local_product_default_environment(
  wire : String,
  ordinary~ : Bool,
  model_request_bytes~ : Int64 = STANDARD_MODEL_REQUEST_BYTES,
) -> Result[(String, String), ClientLocalProductConfigurationIssue] {
  product_default_environment(wire, ordinary, model_request_bytes, true)
}

///|
fn product_default_environment(
  wire : String,
  ordinary : Bool,
  model_request_bytes : Int64,
  graph_construction_defaults : Bool,
) -> Result[(String, String), ClientLocalProductConfigurationIssue] {
  let value = @json.parse(wire) catch { _ => return Err(UnsupportedAsset) }
  guard value is Object(body) &&
    body.get("host_policy_profile") is Some(Object(host)) &&
    host.get("capacity") is Some(Object(capacity)) else {
    return Err(UnsupportedAsset)
  }
  if model_request_bytes < 1L || model_request_bytes > 9007199254740991L {
    return Err(ConfigurationLimit)
  }
  capacity["max_model_request_bytes_per_item"] = Json::number(
    model_request_bytes.to_double(),
  )
  if ordinary {
    ignore(capacity.remove("max_artifact_rows"))
    // Keep the published Local Graph construction ceilings for first adoption.
    if graph_construction_defaults {
      for
        key in [
          "max_graph_construction_edges", "max_graph_construction_input_rows", "max_graph_construction_nodes",
        ] {
        if !capacity.contains(key) {
          capacity[key] = Json::number(1000)
        }
      }
    }
  }
  ignore(body.remove("evidence_bundle_cid"))
  product_wire(value).bind(original => {
    let cid = product_cid(original)
    body["evidence_bundle_cid"] = Json::string(cid)
    product_wire(value).map(environment => (environment, cid))
  })
}

///|
/// Match the packaged policy or an ordinary adoption policy as issued.
pub fn client_local_product_sdk_environment_matches(
  packaged : String,
  adopted : String,
) -> Bool {
  if adopted == packaged {
    return true
  }
  for graph_construction_defaults in [true, false] {
    if product_default_environment(
        packaged,
        true,
        STANDARD_MODEL_REQUEST_BYTES,
        graph_construction_defaults,
      )
      is Ok((selected, _)) &&
      adopted == selected {
      return true
    }
  }
  false
}

///|
/// Assemble the source-free baseline once using the actual selected paths,
/// clock and packaged bodies. Restoration must use the retained originals;
/// it must not call this function to refresh expiry or replace lost custody.
fn product_assemble_common(
  configuration_root : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  original_result_read~ : Bool = false,
  file_account~ : (String, String)? = None,
  installed_account~ : ProductInstalledBootstrapAccount? = None,
) -> Result[ProductCommonAssembly, ClientLocalProductConfigurationIssue] raise ProductConfigurationFailure {
  if !product_absolute_location(configuration_root) {
    return Err(InvalidLocation)
  }
  guard @values.timestamp_epoch_milliseconds(observed_at) is Some(now) else {
    return Err(InvalidObservationTime)
  }
  guard @values.epoch_milliseconds_timestamp(now + 86400000L) is Some(expires) &&
    @values.epoch_milliseconds_timestamp(now + 172800000L) is Some(delete_by) &&
    @values.epoch_milliseconds_timestamp(now + 604800000L)
    is Some(metadata_delete_by) else {
    return Err(InvalidObservationTime)
  }
  let environment_value = match product_asset_value(assets.environment) {
    Ok(value) => value
    Err(_) => return Err(InvalidEnvironment)
  }
  guard @canonical.object_field(environment_value, "evidence_bundle_cid")
    is Some(@canonical.String(evidence)) else {
    return Err(InvalidEnvironment)
  }
  // Retained installations keep their original environment; only an exact
  // installed text-time policy selects the capability, never a refreshed CID.
  let text_time = match
    @canonical.object_field(environment_value, "host_policy_profile") {
    Some(profile) =>
      @canonical.object_field(profile, "text_time_evaluation") is Some(_)
    None => false
  }
  if admit_client_check_environment(
      assets.environment,
      evidence,
      { text_time, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    )
    is None {
    return Err(InvalidEnvironment)
  }
  // The initial bundled profile installs no Source, Model, Effect or credential.
  for
    section in [
      "source_views", "model_task_contracts", "command_contracts", "connector_capabilities",
      "connector_catalogs", "mapping_contracts", "schema_snapshots", "contract_registry",
    ] {
    guard @canonical.object_field(environment_value, section)
      is Some(@canonical.Array(values)) &&
      @canonical.array_count(values) == 0 else {
      return Err(InvalidEnvironment)
    }
  }
  let registry = product_require(product_asset_value(assets.registry))
  let values = product_require(product_asset_value(assets.values))
  let limits : @execution.RegistryLimits = {
    max_body_bytes: 65536,
    max_body_nodes: 8192,
    max_body_depth: 64,
  }
  let installed = match
    @execution.admit_relation_registry(registry, values, limits) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedAsset)
  }
  if @execution.admit_fragment_contract(
      installed,
      product_require(product_asset_value(assets.fragment)),
      limits,
    )
    is Err(_) {
    return Err(UnsupportedAsset)
  }
  if assets.ordered is Some(wire) &&
    @execution.admit_ordered_contract(
      installed,
      product_require(product_asset_value(wire)),
      limits,
    )
    is Err(_) {
    return Err(UnsupportedAsset)
  }
  let policy = product_cid(assets.result_policy)
  if admit_source_free_result_policy_body(
      policy,
      assets.result_policy,
      8192,
      512,
      8,
    )
    is Err(_) {
    return Err(InvalidResultPolicy)
  }
  let principal = installed_account
    .map(account => account.principal)
    .unwrap_or(PRODUCT_DEFAULT_LOCAL_PRINCIPAL)
  guard (
      file_account is None ||
      (mock is None && mock_preparation is None && original_result_read)
    ) &&
    (
      installed_account is None ||
      (
        file_account is None &&
        mock is None &&
        mock_preparation is None &&
        original_result_read
      )
    ) else {
    return Err(UnsupportedAsset)
  }
  let connection = match (installed_account, file_account) {
    (Some(account), _) => account.control_connection
    (None, Some((control, _))) => control
    (None, None) =>
      mock
      .map(subjects => subjects.control_connection)
      .unwrap_or(PRODUCT_DEFAULT_LOCAL_CONNECTION)
  }
  let account = match
    (installed_account, file_account, mock, mock_preparation) {
    (Some(account), _, _, _) => account.wire
    (None, Some((_, account)), None, None) => account
    (None, Some(_), _, _) => return Err(UnsupportedAsset)
    (None, None, Some(subjects), preparation) => {
      // The installing Host selected this disjoint control original under its
      // SAME Read before assembly. A Project cannot replace Host identity.
      if subjects.account_id != principal || subjects.principal != principal {
        return Err(UnsupportedAsset)
      }
      let selected = match preparation {
        Some((targets, prepare)) => {
          guard @authorization.local_mock_account_configuration_prepared(
              subjects,
              targets,
              prepare,
              original_result_read~,
            )
            is Some(result) else {
            return Err(ConfigurationLimit)
          }
          result
        }
        None => {
          if original_result_read {
            return Err(UnsupportedAsset)
          }
          @authorization.local_mock_account_configuration(subjects)
        }
      }
      match selected {
        Ok(original) => original
        Err(_) => return Err(UnsupportedAsset)
      }
    }
    (None, None, None, Some(_)) => return Err(UnsupportedAsset)
    (None, None, None, None) => {
      let account = product_default_account_wire(
        principal, connection, original_result_read,
      )
      if @authorization.admit_account_configuration_json(account) is Err(_) {
        return Err(ConfigurationLimit)
      }
      account
    }
  }
  // Reuse the installed Local policy leaf contract and retain actual preimages.
  let dependencies : Array[Json] = []
  for
    (kind, name) in [
      ("retention_contract", "local-result-retention"),
      ("metadata_retention_policy", "local-result-metadata"),
      ("clock_contract", "local-clock"),
    ] {
    let wire = product_require(
      product_wire(
        product_object([
          ("name", Json::string(name)),
          ("version", Json::string("actql-installed-local-policy/0.1")),
        ]),
      ),
    )
    let cid = product_cid(wire)
    if @publication.admit_captured_effect_dependency_body(
        kind,
        Some(cid),
        wire,
        8192,
        512,
        8,
      )
      is Err(_) {
      return Err(ConfigurationLimit)
    }
    dependencies.push(
      product_object([
        ("kind", Json::string(kind)),
        ("cid", Json::string(cid)),
        ("wire", Json::string(wire)),
      ]),
    )
  }
  let dependency_cid = fn(index) {
    match dependencies[index] {
      Object(fields) =>
        match fields.get("cid") {
          Some(String(value)) => value
          _ => ""
        }
      _ => ""
    }
  }
  let retention_body = product_require(
    product_wire(
      product_object([
        ("version", Json::string("actql-result-retention-policy/0.1")),
        ("retention_contract_cid", Json::string(dependency_cid(0))),
        ("effective_data_policy_cid", Json::string(policy)),
        ("available_until", Json::string(expires)),
        ("delete_by", Json::string(delete_by)),
        ("extension_ceiling_at", Json::string(delete_by)),
        ("metadata_retention_policy_cid", Json::string(dependency_cid(1))),
        ("metadata_delete_by", Json::string(metadata_delete_by)),
        ("clock_contract_cid", Json::string(dependency_cid(2))),
      ]),
    ),
  )
  let retention = match
    @publication.seal_publication_contract(
      "result_retention_policy", retention_body, 8192, 512, 8,
    ) {
    Ok(value) => value
    Err(_) => return Err(ConfigurationLimit)
  }
  let store_original = product_require(
    product_store_owner_wire(configuration_root, principal),
  )
  Ok({
    control_connection: connection,
    account,
    retention_dependencies: product_require(
      product_wire(Json::array(dependencies)),
    ),
    retention_policy: @publication.publication_contract_json(retention),
    store: store_original,
    result_policy: assets.result_policy,
    evidence,
    expires,
  })
}

///|
// Initial construction and retained-store admission use the same ordered wire.
fn product_store_owner_wire(
  configuration_root : String,
  principal : String,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  let writer = @encode.writer(8192, 16, 4) catch {
    _ => return Err(ConfigurationLimit)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-local-store-owner/0.1")
    @encode.key(writer, "root")
    @encode.string_value(
      writer,
      configuration_root + "/" + client_local_publication_results_directory(),
    )
    @encode.key(writer, "principalId")
    @encode.string_value(writer, principal)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(ConfigurationLimit)
  }
}

///|
/// Select the authority of the exact retained store.json under this original
/// installation and principal. Physical open and current authority remain
/// with the Host. This selection never creates or replaces a retained file.
pub fn client_local_product_store_authority_for_original(
  configuration_root : String,
  principal : String,
  store_original : Bytes,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  if !product_absolute_location(configuration_root) {
    return Err(InvalidLocation)
  }
  if principal.is_empty() ||
    store_original.is_empty() ||
    store_original.length() > 8192 {
    return Err(UnsupportedAsset)
  }
  product_store_owner_wire(configuration_root, principal).bind(expected => {
    if @utf8.encode(expected) == store_original {
      Ok(product_cid(expected))
    } else {
      Err(UnsupportedAsset)
    }
  })
}

///|
// Select the retained-object/intent count of the fresh finite Local profile. Its
// ordinary Local default retains each Model proof/response cell separately.
// Journal snapshot bytes, Store bytes and Result limits remain independent;
// the original absolute
// profile retains eight objects. This is configuration DATA, not occupancy,
// prepaid memory, a reservation or permission to discard retained evidence.
fn product_default_store_objects(finite_run_profile : Bool) -> Int32 {
  if finite_run_profile {
    100000
  } else {
    8
  }
}

///|
fn product_stdout_read_wire(
  principal : String,
  connection : String,
  policy_cid : String,
  expires_at : String,
  profile : ClientLocalRunPolicyProfile?,
  run_file : String,
  accepted_run_policy : Bool,
  original_result_read : Bool,
  sink~ : String = "stdout",
  purpose~ : String = "cli-read",
  max_bytes~ : Int64 = 65536L,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  let fields = [
    ("enabled", Json::boolean(true)),
    ("principal", Json::string(principal)),
    ("connection", Json::string(connection)),
    ("formats", product_texts(["csv", "json", "jsonl"])),
    ("purpose", Json::string(purpose)),
    ("sink", Json::string(sink)),
    if accepted_run_policy {
      ("accepted_run_policy", Json::boolean(true))
    } else {
      ("data_policy_cids", product_texts([policy_cid]))
    },
    ("max_bytes", Json::number(max_bytes.to_double())),
    ("max_uses", Json::number(1)),
  ]
  match profile {
    Some(profile) => {
      fields.push(
        (
          "result_selection",
          product_object([
            (
              "authority",
              Json::string(
                if original_result_read {
                  "original_result_read"
                } else {
                  "named_result_read"
                },
              ),
            ),
            ("kind", Json::string("requested_original_result")),
          ]),
        ),
      )
      fields.push(
        (
          "run_policy_profile_cid",
          Json::string(client_local_run_policy_profile_cid(profile)),
        ),
      )
      fields.push(("run_file", Json::string(run_file)))
      fields.push(("retention_file", Json::string("retention.json")))
      fields.push(("store_file", Json::string("store.json")))
    }
    None => {
      fields.push(("result_names", product_texts(["answer"])))
      fields.push(("expires_at", Json::string(expires_at)))
    }
  }
  product_wire(
    product_object([
      ("version", Json::string("actql-config/0.1")),
      ("native", product_object([("result_read", product_object(fields))])),
    ]),
  )
}

///|
/// The standard Local stdout purpose for an already admitted finite profile.
/// Its lifetime comes from the saved Run. The current Account, committed
/// Result, policy ceiling and actual receiver must still be admitted.
pub fn client_local_default_stdout_read_original(
  profile : ClientLocalRunPolicyProfile,
  run_file : String,
  sdk_read~ : @publication.LocalSDKResultReadSelection? = None,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  product_installed_read_original(
    profile, run_file, sdk_read, "stdout", "cli-read",
  )
}

///|
fn product_installed_read_original(
  profile : ClientLocalRunPolicyProfile,
  run_file : String,
  sdk_read : @publication.LocalSDKResultReadSelection?,
  sink : String,
  purpose : String,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  let roles = client_local_product_sdk_settings()
  if run_file != "run.json" && run_file != roles.compute {
    return Err(UnsupportedAsset)
  }
  let (
    principal,
    connection,
    installed_result_authority,
    accepted_run_policy,
    max_bytes,
  ) = match sdk_read {
    None =>
      (
        PRODUCT_DEFAULT_LOCAL_PRINCIPAL,
        PRODUCT_DEFAULT_LOCAL_CONNECTION,
        true,
        false,
        65536L,
      )
    Some(read) => {
      let (principal, connection, _, _, _, max_bytes, _) = @publication.local_sdk_result_read_selection_parameters(
        read,
      )
      let installed = @publication.local_sdk_result_read_selection_uses_installed_result_authority(
        read,
      )
      if !installed &&
        !@publication.local_sdk_result_read_selection_uses_requested_named_authority(
          read,
        ) {
        return Err(UnsupportedAsset)
      }
      (
        principal,
        connection,
        installed,
        @publication.local_sdk_result_read_selection_uses_accepted_run_policy(
          read,
        ),
        max_bytes,
      )
    }
  }
  product_stdout_read_wire(
    principal,
    connection,
    profile.result_policy_cid,
    "",
    Some(profile),
    run_file,
    accepted_run_policy,
    installed_result_authority,
    sink~,
    purpose~,
    max_bytes~,
  )
}

///|
fn product_assemble_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  finite_run_profile~ : Bool = false,
  shared_journal~ : Bool = false,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] raise ProductConfigurationFailure {
  if !product_absolute_location(configuration_root) ||
    !product_absolute_location(sqlite_library) ||
    !product_absolute_location(signature_library) ||
    sqlite_library == signature_library {
    return Err(InvalidLocation)
  }
  let original_result_read = finite_run_profile && mock is None
  let common = product_require(
    product_assemble_common(
      configuration_root,
      observed_at,
      assets,
      mock~,
      mock_preparation~,
      original_result_read~,
    ),
  )
  let profile = if finite_run_profile {
    match
      client_local_run_policy_profile({
        account: @utf8.encode(common.account),
        retention_dependencies: @utf8.encode(common.retention_dependencies),
        retention_policy: @utf8.encode(common.retention_policy),
        store: @utf8.encode(common.store),
        result_policy: @utf8.encode(common.result_policy),
      }) {
      Ok(value) => Some(value)
      Err(_) => return Err(UnsupportedAsset)
    }
  } else {
    None
  }
  let principal = PRODUCT_DEFAULT_LOCAL_PRINCIPAL
  let connection = common.control_connection
  let policy = product_cid(common.result_policy)
  let source_free = product_object([
    ("registry", Json::string(assets.registry)),
    ("values", Json::string(assets.values)),
    ("fragment", Json::string(assets.fragment)),
    ("result_policy_cid", Json::string(policy)),
    ("result_policy_wire", Json::string(assets.result_policy)),
  ])
  if assets.ordered is Some(wire) && source_free is Object(fields) {
    fields["ordered"] = Json::string(wire)
  }
  let result_payload_bytes = if finite_run_profile && mock is Some(_) {
    @publication.LOCAL_SDK_RESULT_STREAM_BYTES
  } else {
    65536L
  }
  let run = product_require(
    product_wire(
      product_object([
        ("version", Json::string("actql-config/0.1")),
        (
          "native",
          product_object([
            (
              "run",
              product_object([
                ("namespace_id", Json::string("local")),
                ("store_name", Json::string("results")),
                ("store_authority_cid", Json::string(product_cid(common.store))),
                (
                  "store_capacity_bytes",
                  Json::number(
                    Int64::max(1048576L, result_payload_bytes).to_double(),
                  ),
                ),
                (
                  "store_objects",
                  Json::number(
                    product_default_store_objects(finite_run_profile).to_double(),
                  ),
                ),
                ("store_record_bytes", Json::number(1048576)),
                (
                  "result_payload_bytes",
                  Json::number(result_payload_bytes.to_double()),
                ),
                ("retention_policy_wire", Json::string(common.retention_policy)),
                ("source_free", source_free),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
  let read = product_require(
    product_wire(
      product_object([
        ("version", Json::string("actql-config/0.1")),
        (
          "native",
          product_object([
            (
              "result_read",
              product_object([
                ("enabled", Json::boolean(true)),
                ("principal", Json::string(principal)),
                ("connection", Json::string(connection)),
                if finite_run_profile {
                  (
                    "result_selection",
                    product_object([
                      (
                        "authority",
                        Json::string(
                          if original_result_read {
                            "original_result_read"
                          } else {
                            "named_result_read"
                          },
                        ),
                      ),
                      ("kind", Json::string("requested_original_result")),
                    ]),
                  )
                } else {
                  ("result_names", product_texts(["answer"]))
                },
                ("formats", product_texts(["csv", "json", "jsonl"])),
                ("purpose", Json::string("cli-read")),
                ("sink", Json::string("stdout")),
                if finite_run_profile && mock is Some(_) {
                  ("accepted_run_policy", Json::boolean(true))
                } else {
                  ("data_policy_cids", product_texts([policy]))
                },
                ("max_bytes", Json::number(result_payload_bytes.to_double())),
                ("max_uses", Json::number(1)),
                ("expires_at", Json::string(common.expires)),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
  let state_name = if shared_journal {
    client_local_journal_state_directory()
  } else {
    "host"
  }
  let configuration = product_require(
    product_wire(
      product_object([
        ("version", Json::string("actql-config/0.1")),
        ("account_config", Json::string("account.json")),
        ("state_dir", Json::string(configuration_root + "/" + state_name)),
        (
          "native",
          product_object([
            (
              "check_environment",
              product_object([
                ("file", Json::string("environment.json")),
                ("evidence_bundle_cid", Json::string(common.evidence)),
              ]),
            ),
            (
              "local",
              product_object([
                ("account_id", Json::string(principal)),
                ("principal", Json::string(principal)),
                ("connection", Json::string(connection)),
                ("state_parent", Json::string(configuration_root)),
                ("state_name", Json::string(state_name)),
                ("managed_root", Json::string(configuration_root)),
                ("sqlite_library", Json::string(sqlite_library)),
                ("signature_library", Json::string(signature_library)),
                ("submission_ttl_ms", Json::number(86400000)),
                (
                  "journal_record_limit",
                  Json::number(
                    product_default_store_objects(finite_run_profile).to_double(),
                  ),
                ),
                ("journal_snapshot_bytes", Json::number(8388608)),
                (
                  "installation_files",
                  product_texts([
                    "read.json", "run.json", "retention.json", "store.json",
                  ]),
                ),
                ("run_file", Json::string("run.json")),
                ("read_file", Json::string("read.json")),
              ]),
            ),
          ]),
        ),
      ]),
    ),
  )
  let originals = [
    ("account.json", @utf8.encode(common.account)),
    ("config.json", @utf8.encode(configuration)),
    ("environment.json", @utf8.encode(assets.environment)),
    ("run.json", @utf8.encode(run)),
    ("read.json", @utf8.encode(read)),
    ("retention.json", @utf8.encode(common.retention_dependencies)),
    ("store.json", @utf8.encode(common.store)),
  ]
  if profile is Some(profile) {
    // First explicit finite adoption only. The old factory and restored
    // absolute originals never enter this branch and remain byte-identical.
    for index, (name, bytes) in originals {
      if name == "config.json" || name == "read.json" {
        let text = @utf8.decode(bytes) catch {
          _ => return Err(ConfigurationLimit)
        }
        let value = @json.parse(text) catch {
          _ => return Err(ConfigurationLimit)
        }
        guard value is Object(root) &&
          root.get("native") is Some(Object(native)) else {
          return Err(ConfigurationLimit)
        }
        if name == "config.json" {
          guard native.get("local") is Some(Object(settings)) else {
            return Err(ConfigurationLimit)
          }
          settings["run_policy_profile_file"] = Json::string("profile.json")
          settings["installation_files"] = product_texts([
            "read.json", "run.json", "retention.json", "store.json", "profile.json",
            "material-read.json", "file-read.json",
          ])
        } else {
          guard native.get("result_read") is Some(Object(read)) else {
            return Err(ConfigurationLimit)
          }
          read.remove("expires_at") |> ignore
          read["run_policy_profile_cid"] = Json::string(
            client_local_run_policy_profile_cid(profile),
          )
          read["run_file"] = Json::string("run.json")
          read["retention_file"] = Json::string("retention.json")
          read["store_file"] = Json::string("store.json")
        }
        originals[index] = (
          name,
          @utf8.encode(product_require(product_wire(value))),
        )
      }
    }
    originals.push(
      (
        "profile.json",
        @utf8.encode(client_local_run_policy_profile_wire(profile)),
      ),
    )
    // Independent initial Material selection. Preserve the stdout original's
    // bytes/CID and its existing saved Run-policy identity unchanged.
    guard originals.iter().find_first(entry => entry.0 == "read.json")
      is Some((_, read_bytes)) else {
      return Err(ConfigurationLimit)
    }
    let material_text = @utf8.decode(read_bytes) catch {
      _ => return Err(ConfigurationLimit)
    }
    let material = @json.parse(material_text) catch {
      _ => return Err(ConfigurationLimit)
    }
    guard material is Object(root) &&
      root.get("native") is Some(Object(native)) &&
      native.get("result_read") is Some(Object(read)) else {
      return Err(ConfigurationLimit)
    }
    read["sink"] = Json::string("material")
    read["purpose"] = Json::string("cli-table")
    read["formats"] = product_texts(["json"])
    originals.push(
      (
        "material-read.json",
        @utf8.encode(product_require(product_wire(material))),
      ),
    )
    // Independent first-initialization File selection. Neither a later CLI
    // destination nor a restored stdout original manufactures this policy.
    // The original stdout and Material bodies remain byte-identical.
    let file = @json.parse(material_text) catch {
      _ => return Err(ConfigurationLimit)
    }
    guard file is Object(root) &&
      root.get("native") is Some(Object(native)) &&
      native.get("result_read") is Some(Object(read)) else {
      return Err(ConfigurationLimit)
    }
    read["sink"] = Json::string("file")
    read["purpose"] = Json::string("cli-file")
    originals.push(
      ("file-read.json", @utf8.encode(product_require(product_wire(file)))),
    )
  }
  Ok(originals)
}

///|
priv suberror ProductConfigurationFailure {
  ProductConfigurationFailure(ClientLocalProductConfigurationIssue)
}

///|
fn[T] product_require(
  value : Result[T, ClientLocalProductConfigurationIssue],
) -> T raise ProductConfigurationFailure {
  match value {
    Ok(value) => value
    Err(issue) => raise ProductConfigurationFailure(issue)
  }
}

///|
/// Create bounded originals for the first explicit adoption only. This pure
/// assembler does not inspect files, issue authority or repair lost originals.
pub fn client_local_product_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] {
  product_assemble_originals(
    configuration_root, sqlite_library, signature_library, observed_at, assets,
  ) catch {
    ProductConfigurationFailure(issue) => Err(issue)
  }
}

///|
/// Distinct first-install metadata for an explicitly selected finite profile.
/// It does not adopt, renew old installations, accept work or authorize read.
pub fn client_local_product_finite_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  shared_journal~ : Bool = false,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] {
  product_assemble_originals(
    configuration_root,
    sqlite_library,
    signature_library,
    observed_at,
    assets,
    finite_run_profile=true,
    shared_journal~,
    mock~,
    mock_preparation~,
  ) catch {
    ProductConfigurationFailure(issue) => Err(issue)
  }
}

///|
/// Assemble the shared bounded originals without requiring Native library
/// paths, Native configuration or a CLI read purpose. This is first-adoption
/// metadata only; each Host must still enforce current Account, Policy, Store
/// and custody checks through the existing Owners.
pub fn client_local_product_common_originals(
  configuration_root : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
) -> Result[
  ClientLocalProductCommonOriginals,
  ClientLocalProductConfigurationIssue,
] {
  product_common_bootstrap_originals(
    configuration_root, observed_at, assets, false,
  )
}

///|
fn product_common_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  original_result_read : Bool,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  file_account~ : (String, String)? = None,
  installed_account~ : ProductInstalledBootstrapAccount? = None,
) -> Result[
  ClientLocalProductCommonOriginals,
  ClientLocalProductConfigurationIssue,
] {
  try {
    let common = product_require(
      product_assemble_common(
        configuration_root,
        observed_at,
        assets,
        original_result_read~,
        mock~,
        mock_preparation~,
        file_account~,
        installed_account~,
      ),
    )
    Ok({
      account: @utf8.encode(common.account),
      retention_dependencies: @utf8.encode(common.retention_dependencies),
      retention_policy: @utf8.encode(common.retention_policy),
      store: @utf8.encode(common.store),
      result_policy: @utf8.encode(common.result_policy),
    })
  } catch {
    ProductConfigurationFailure(issue) => Err(issue)
  }
}
