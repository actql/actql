///|
type LocalHostSettings = @local_host.LocalHostSettings

///|
type LocalModelHttpInstallationSettings = @local_host.LocalModelHttpInstallationSettings

///|
fn local_host_settings(
  text : String,
  configuration_name~ : String = "config.json",
) -> LocalHostSettings raise ClientStop {
  native_timing_count(27)
  let cursor = local_host_settings_cursor(text)
  let failure = Ref(None)
  @local_host.admit_native_local_operator_settings(
    cursor,
    configuration_name~,
    funding=local_operator_settings_funding(failure),
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) =>
      local_operator_settings_failure(failure, issue)
  }
}

///|
fn local_runtime_binding_issue(
  issue : @local_host.NativeLocalRuntimeBindingIssue,
) -> String {
  match issue {
    EnvironmentMismatch => "PackagedLocalRuntimeEnvironmentMismatch"
    CapacityPolicyMismatch => "InstalledHostConfigurationMismatch"
    SourceOriginalChanged => "PackagedLocalRuntimeSourceChanged"
    InstalledAssetsMismatch => "PackagedLocalRuntimeAssetsMismatch"
  }
}

///|
fn local_host_issue(issue : @local_host.NativeLocalAdoptionIssue) -> String {
  match issue {
    SourceChanged | AccountChangedInPlace => "LocalConfigurationChanged"
    CustodyLost => "LocalHostCustodyLost"
    ContentEvidenceKeyUnavailable => "ContentEvidenceKeyUnavailable"
    Journal(Checkpoint(Expired)) => "CheckpointExpired"
    AmbiguousInitialization | TransactionUnknown => "LocalAdoptionUnknown"
    issue if issue.requires_transaction_reconciliation() =>
      "LocalAdoptionUnknown"
    Journal(RuntimeBinding(cause)) => local_runtime_binding_issue(cause)
    InstallationReadTransactionFailure(Journal(RuntimeBinding(cause)), _) =>
      local_runtime_binding_issue(cause)
    ForeignAccount => "ForeignLocalAccount"
    Fenced => "LocalHostFenced"
    _ => "LocalHostAdoptionRefused"
  }
}

///|
fn[T] local_host_result(
  value : Result[T, @local_host.NativeLocalAdoptionIssue],
) -> T raise ClientStop {
  match value {
    Ok(value) => value
    Err(issue) => stop(local_host_issue(issue))
  }
}

///|
async fn execute_native_local_adoption(
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
  preparation~ : LocalCommandPreparationOriginal? = None,
  preparation_runtime~ : LocalPackagedRuntime? = None,
  configuration_original~ : (String, LocalHostSettings)? = None,
) -> String raise ClientStop {
  native_timing_begin(12)
  defer native_timing_end(12)
  guard preparation is Some(original) else {
    guard command_preparation_invocation.val is Some(owner) else {
      stop("ExplicitLocalConfigurationRequiresOriginalSupplier")
    }
    return owner.execute_operator_command(matches, operation, child)
  }
  let root = required(matches, "config-root")
  let name = required(matches, "config-file")
  let input_root = local_document_root(matches, root)
  // Refuse an untrusted discovery root before loading configuration-selected
  // physical libraries. The adoption Owner rechecks all original generations.
  let selected_root = command_preparation_result(
    original.select_configuration_root(root),
    stage=Some("configuration-root"),
  )
  let root_ownership = selected_root
    .private_ownership()
    .unwrap_or_else(() => stop("LocalConfigurationRootUntrusted"))
  // The selected Product path already read and decoded this exact body. Its
  // original Session still compares the bytes before opening the Journal.
  let (configuration, settings) = match configuration_original {
    Some(configured) => configured
    None => {
      let body = local_host_configuration_text_file(root, name)
      (body, local_host_settings(body, configuration_name=name))
    }
  }
  if local_project_explicit_operator_selected(matches) {
    guard original.project is Some(project) &&
      local_product_selected_location(Some(project.state_directory), None)
      is { parent_path, directory_name, } &&
      parent_path == settings.state_parent &&
      directory_name == settings.state_name else {
      stop("ConflictingLocalHostState")
    }
    if project.profile == Some("mock") &&
      matches.subcommand is Some(("check" | "run", _)) &&
      !(settings.model_http_installations is Some([_])) {
      stop("LocalOriginalModelHttpEffectUnavailable")
    }
  }
  if configuration_original is None && preparation_runtime is Some(runtime) {
    if settings.sqlite_library != runtime.sqlite ||
      settings.signature_library != runtime.crypto ||
      !settings.installation_files.contains("runtime.json") {
      stop("PackagedLocalRuntimeChanged")
    }
    local_product_require_same_runtime_wire(
      text_file(root, "runtime.json", 65536L),
      @run_host.client_native_local_runtime_original(runtime.manifest),
    )
  }
  let (environment_file, evidence_cid) = local_configuration(configuration)
  let environment = text_file(root, environment_file, 65536L)
  let check_environment = local_command_check_environment(
    operation,
    child,
    environment,
    evidence_cid,
    admit=Some((body, evidence) => {
      guard settings.calendar_table is Some(table) else {
        return local_admitted_check_environment(body, evidence)
      }
      let host = if settings.initial_host_signing is Some(_) {
        original.select_operator_host(matches, false)
      } else {
        text_file(root, "host.json", 65536L)
      }
      guard @run_host.admit_client_check_environment_wire(body, evidence)
        is Some(wire) else {
        return None
      }
      Some(
        local_host_result(
          @local_host.admit_native_local_calendar_environment(
            wire,
            selected_root,
            table,
            @utf8.encode(host),
            (retained, execution) => {
              original.prepare_host_metadata(retained, execution) is Ok(_)
            },
            graph=true,
          ),
        ),
      )
    }),
  )
  guard selected_root.private_ownership() is Ok(current) &&
    current == root_ownership else {
    stop("LocalConfigurationRootUntrusted")
  }
  if optional(matches, "host-config") is Some(_) &&
    settings.initial_host_signing is None {
    stop("LocalConfiguredHostInstallationUnavailable")
  }
  if settings.initial_host_signing is Some(_) {
    ignore(original.select_operator_host(matches, false))
  }
  let profile = original.project.bind(project => project.profile)
  // Portable Model projects report the connection after admitting their
  // installed bindings in local_command_project_environment.
  if profile != Some("mock") &&
    !(original.project is Some(project) && project.portable_model is Some(_)) &&
    local_project_execution_operation(operation) {
    local_project_report_connection(profile, "LOCAL", settings.connection)
  }
  // The operator selects installation originals separately from submitted
  // Program data. Their bytes and generations join the same adoption intent;
  // naming a file installs no Source, Policy, credential or execution grant.
  let model_authorization = local_model_authorization_original(root, settings)
  let model_count = settings.selected_model_installation_count()
  if model_count > 0 {
    let installed = settings.installation_files
    let host_file = settings.initial_host_signing is Some(_) ||
      installed.contains("host.json")
    let add_host = settings.initial_host_signing is Some(_) &&
      !installed.contains("host.json")
    let count = installed.length() + 2 + (if add_host { 1 } else { 0 })
    let model_signing_files = model_authorization
      .map(original => original.separately_counted_file_count())
      .unwrap_or(0)
    let allowed = Int32::min(
      @run_host.client_local_model_configuration_file_limit(model_count),
      count - model_signing_files - (if host_file { 1 } else { 0 }),
    )
    if !@run_host.client_local_configuration_file_count_supported(
        count,
        host_file,
        allowed,
        model_count,
        http_effect=settings.effect_http_installation is Some(_),
        model_signing_files~,
      ) &&
      !@run_host.client_local_configuration_file_count_supported(
        count,
        host_file,
        allowed,
        model_count,
        http_effect=settings.effect_http_installation is Some(_),
        model_signing_files~,
        file_site_placement=true,
      ) {
      stop("LocalModelHttpConfigurationLimit")
    }
    // The command's distinct input vector and the selected Model descriptor
    // are live through the next capture's separately funded snapshot.
    let bindings = model_count.to_int64()
    let inventory = local_host_metadata_price(
      local_host_metadata_units(
        10L + 2L * bindings,
        32L + 2L * count.to_int64() + 7L * bindings,
        18L,
        0L,
      ),
    )
    local_host_metadata_prepare(inventory, inventory)
  }
  let selected_files = settings.selected_configuration_names(
    name, environment_file,
  ) catch {
    @local_host.NativeLocalOperatorSettingsIssue(issue) => stop(issue)
  }
  let (selected_source, declared_file_source, resident_source, https_source) = match
    settings.source_file {
    None => (None, None, None, None)
    Some(file) => {
      let text = if file == name {
        configuration
      } else {
        if !settings.installation_files.contains(file) {
          stop("LocalSourceOriginalNotSelected")
        }
        text_file(root, file, 65536L)
      }
      let installation = local_prepare_source_installation(
        file,
        text,
        operator_configuration=file == name,
      )
      if settings.inline_https_with_resident {
        let inline = local_prepare_source_installation(
          name,
          configuration,
          operator_configuration=true,
        )
        guard installation is Resident(resident) &&
          inline is HttpsSite(site) &&
          inline.site_file_is_selected(settings.installation_files) else {
          stop("LocalSourceOriginalNotSelected")
        }
        let site = site.with_resident(resident) catch {
          @local_host.NativeLocalOperatorSettingsIssue(issue) => stop(issue)
        }
        (
          Some((resident.binding.name, resident.binding.body)),
          None,
          Some(resident),
          Some(site),
        )
      } else if !installation.site_file_is_selected(settings.installation_files) {
        stop("LocalSourceOriginalNotSelected")
      } else {
        match installation {
          DeclaredFile(original) =>
            (Some((original.name, original.body)), Some(original), None, None)
          Resident(original) =>
            (
              Some((original.binding.name, original.binding.body)),
              None,
              Some(original),
              None,
            )
          HttpsSite(original) =>
            (Some((original.name, original.body)), None, None, Some(original))
        }
      }
    }
  }
  let (selected_run, run_original) = match settings.run_file {
    None => (None, None)
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalRunOriginalNotSelected")
      }
      let original = local_command_run_installation_original(
        file,
        text_file(root, file, 65536L),
      )
      (Some((file, original.body)), Some(original))
    }
  }
  let selected_read = match settings.read_file {
    None => None
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalReadPolicyOriginalNotSelected")
      }
      let body = text_file(root, file, 65536L)
      ignore(local_read_installation_or_stop(body))
      Some((file, @utf8.encode(body)))
    }
  }
  let selected_reviewer = local_selected_effect_reviewer_original(
    root, settings,
  )
  if !local_command_preparation_operation_selected(
      matches,
      operation,
      original.business is Some(_),
      retained_stream_selected=original.native_storage.publication_snapshot_bytes
        is Some(_),
    ) {
    stop("LocalCommandPreparationOperationUnavailable")
  }
  let additional : Array[(String, Bytes)] = []
  for
    selected in [
      selected_source,
      selected_run,
      selected_read,
      selected_reviewer,
      model_authorization.map(original => original.selected_file()),
    ] {
    if selected is Some(value) {
      additional.push(value)
    }
  }
  original.execute_adopted_command(
    operation,
    root,
    {
      configuration_name: name,
      configuration_body: @utf8.encode(configuration),
      settings,
      environment_name: environment_file,
      environment_evidence: evidence_cid,
      environment_body: @utf8.encode(environment),
      environment: check_environment,
      run_original,
      declared_file_source,
      resident_source,
      https_source,
      model_authorization,
    },
    selected_files,
    additional,
    input_root,
    child,
    public_run=matches.subcommand is Some(("run", _)),
    preparation_runtime~,
  )
}

///|
// Observe the original journal only. A missing record cannot authorize a new
// submission, preparation, acquisition or physical start. The epoch Owner
// authenticates the original token, including after its admission expiry.
fn local_submission_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  local_submission_lookup_selected(
    host,
    settings,
    crypto,
    () => {
      @local_host.admit_native_client_submission_reference(
        text_file(input_root, required(child, "submission-ref-file"), 4096L),
      ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
    },
    capture~,
  )
}

///|
fn local_request_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  if capture is Some(original) {
    let scope = local_host_result(
      original.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let observed = original
      .lookup_submitted_intent_by_request_id_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        required(child, "request-id"),
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
      .unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
    guard observed is @local_host.Submitted(record) else {
      stop("LocalRequestHistoryUnavailable")
    }
    // The same Owner already checked RunRead and Submit around its one clock
    // and selected row. Keep that admitted row; do not look it up a second time.
    return local_submission_lookup_reply(
      host,
      settings,
      crypto,
      @local_host.native_client_submitted_intent_reference(record),
      scope,
      observed,
      capture~,
    )
  }
  let scope = local_host_result(
    host.authority_scope_cid(settings.principal, settings.connection, crypto),
  )
  let reply = local_submission_lookup_selected(host, settings, crypto, () => {
    let reference = host
      .lookup_submission_reference_by_request_id(
        crypto,
        settings.principal,
        settings.connection,
        required(child, "request-id"),
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
    reference.unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
  })
  // Independent compatibility entrance retains its original read boundary.
  if !local_run_operation_allowed(host, settings, crypto, scope, "read") {
    stop("LocalRequestReadAuthorizationDenied")
  }
  reply
}

///|
fn local_submission_lookup_selected(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  select_reference : () -> @local_host.NativeClientSubmissionReference raise ClientStop,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let authorized = match capture {
    Some(original) =>
      original.authorize_in_original_read({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
    None =>
      host.authorize({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
  }
  guard authorized is Ok(Allow(_)) else {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let reference = select_reference()
  let scope = local_host_result(
    match capture {
      Some(original) =>
        original.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        )
      None =>
        host.authority_scope_cid(
          settings.principal,
          settings.connection,
          crypto,
        )
    },
  )
  let observed = match capture {
    Some(original) =>
      original
      .lookup_submitted_intent_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        reference,
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
    None => {
      let journal = local_host_result(host.run_journal())
      let epoch = local_host_result(host.epoch_authority())
      let observed = journal
        .lookup_submitted_intent(
          epoch,
          reference,
          scope,
          true,
          @env.now().to_double(),
        )
        .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
      guard host.authorize({
          principal: settings.principal,
          connection: settings.connection,
          resource: "run",
          operation: "submit",
        })
        is Ok(Allow(_)) else {
        stop("LocalSubmissionAuthorizationDenied")
      }
      observed
    }
  }
  local_submission_lookup_reply(
    host,
    settings,
    crypto,
    reference,
    scope,
    observed,
    capture~,
  )
}

///|
// Projection of the same checked original. It creates no preparation or Run;
// a retained Run joins only its original Journal record, never current files.
fn local_submission_lookup_reply(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  reference : @local_host.NativeClientSubmissionReference,
  scope : String,
  observed : @local_host.NativeClientSubmittedIntentLookup,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let reference_json = @json.parse(
    @local_host.native_client_submission_reference_wire(reference),
  ) catch {
    _ => stop("InvalidSubmissionRef")
  }
  let fields : Map[String, Json] = Map([
    ("kind", Json::string("local_submission_lookup")),
    ("submissionRef", reference_json),
    (
      "requestId",
      Json::string(@local_host.native_client_submission_request_id(reference)),
    ),
  ])
  match observed {
    UnresolvedSubmissionHistory =>
      fields.set("history", Json::string("unresolved"))
    Submitted(record) => {
      fields.set("history", Json::string("retained"))
      fields.set(
        "intentCid",
        Json::string(
          @run_host.client_submitted_intent_cid(
            @local_host.native_client_submitted_intent(record),
          ),
        ),
      )
      fields.set(
        "revision",
        Json::string(
          @local_host.native_client_submitted_intent_revision(record).to_string(),
        ),
      )
      match @local_host.native_local_submission_record_phase(record) {
        AwaitingAdmission => fields.set("phase", Json::string("preparing"))
        PreparationRefused(code, classification) => {
          fields.set(
            "phase",
            Json::string(
              @local_host.native_client_submitted_preparation_refusal_phase(
                record,
              ),
            ),
          )
          fields.set("problem", {
            "code": Json::string(code),
            "classification": Json::string(classification),
          })
        }
        AlreadyAdmitted(admission) => {
          // Resolve the original durable Run rather than rebuilding a reference
          // from current settings or treating admission revision as control.
          let run = match capture {
            Some(original) =>
              original
              .lookup_submitted_run_in_original_read(
                settings.principal,
                settings.connection,
                scope,
                admission,
              )
              .unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
            None => {
              let journal = local_host_result(host.run_journal())
              let (_, run) = local_resolve_admitted_run(
                journal,
                admission,
                scope,
                () => local_submit_allowed(host, settings, crypto, scope),
              )
              if !local_submit_allowed(host, settings, crypto, scope) {
                stop("LocalSubmissionAuthorizationDenied")
              }
              run
            }
          }
          let definition = @local_host.native_client_run_definition(run)
          fields.set("ref", local_original_run_reference(definition, scope))
          fields.set(
            "controlRevision",
            Json::string(
              @local_host.native_client_run_record_revision(run).to_string(),
            ),
          )
          fields.set("phase", Json::string("ready"))
          fields.set(
            "runDefinitionCid",
            Json::string(
              @local_host.native_client_submitted_run_definition_cid(admission),
            ),
          )
          fields.set(
            "admittedRevision",
            Json::string(
              @local_host.native_client_submitted_run_admission_revision(
                admission,
              ).to_string(),
            ),
          )
        }
      }
    }
  }
  encode_request_json(Json::object(fields), 4096)
}

///|
// A common Run reference is projected only from the already-admitted original
// definition and currently verified authority. It grants no attach, dispatch,
// delivery or cancellation; each operation still uses its existing Owner.
fn local_original_run_reference(
  definition : @publication.PublicationContract,
  scope : String,
) -> Json raise ClientStop {
  // The definition already owns its admitted immutable fields. Projection
  // does not parse its wire again or obtain another current authorization.
  let run_namespace = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
  let reference = Json::object(
    Map([
      ("namespaceId", Json::string(run_namespace)),
      ("authorityScopeCid", Json::string(scope)),
      (
        "runDefinitionCid",
        Json::string(@publication.publication_contract_identity(definition)),
      ),
    ]),
  )
  if !wire_run_ref_shape(reference) {
    stop("LocalRunReferenceInvalid")
  }
  reference
}

///|
// Reply presentation only. The caller must obtain all fields through its same
// current adopted Host/capture; these strings cannot issue authority or a Run.
fn local_adoption_metadata_reply(
  adopted : Bool,
  account_id : String,
  configuration_cid : String,
  adoption_cid : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  if child.flags.get("json").unwrap_or(false) {
    encode_request_json(
      Json::object(
        Map([
          (
            "kind",
            Json::string(
              if adopted {
                "local_host_adopted"
              } else {
                "local_host_connected"
              },
            ),
          ),
          ("mode", Json::string("local")),
          ("accountId", Json::string(account_id)),
          ("accountConfigurationCid", Json::string(configuration_cid)),
          ("adoptionCid", Json::string(adoption_cid)),
        ]),
      ),
      4096,
    )
  } else {
    "Local Host " +
    (if adopted { "adopted" } else { "connected" }) +
    "; no Run has been admitted.\nAccount: " +
    account_id +
    "\nAdoption: " +
    adoption_cid
  }
}
