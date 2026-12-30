///|
// This caller reference retains the same original across parser/command errors.
// It is not a supplier or an initialization/admission receipt.
let command_preparation_invocation : Ref[LocalCommandPreparationOriginal?] = Ref(
  None,
)

///|
// Retire only through the same original's child-first cleanup. On failure the
// caller retains that exact invocation, including its primary and every pending
// receiver; process termination or an output write is not its acknowledgement.
fn local_finish_command_preparation(
  observe_published_stop~ : ((LocalStoppedRunReply) -> Unit)? = None,
) -> Result[Unit, LocalCommandPreparationIssue] {
  match command_preparation_invocation.val {
    None => Ok(())
    Some(original) =>
      match original.close_checked(observe_published_stop~) {
        Err(issue) => {
          original.retain_primary(issue)
          Err(issue)
        }
        Ok(_) => {
          command_preparation_invocation.val = None
          Ok(())
        }
      }
  }
}

///|
// Project only the release boundary/error kind. Never stringify application
// messages, key/material payloads or opaque physical receivers for diagnostics.
fn command_preparation_cleanup_kind(
  issue : LocalCommandPreparationIssue,
) -> String {
  match issue {
    CommandInvalidProfile => "profile"
    CommandUnavailable => "original-unavailable"
    CommandBusinessCapacity => "business-capacity"
    CommandBusinessPureInputs(_) => "business-inputs"
    CommandRequestPreparation(_) => "request-preparation"
    CommandNativeStorage(_) => "native-storage"
    CommandHost(_) => "host"
    CommandDomain(_) => "domain"
    CommandRead(_) => "read"
    CommandRetainedExecution(_) => "business-execution"
    CommandStoreOperation(_) => "business-operation"
    CommandSavedEffectRefusal(_) => "saved-effect-refusal"
    CommandSavedResolution(_) => "checkpoint-resolution"
    CommandBusinessChildren => "business-children"
    CommandSavedFileResource(_) => "saved-file-resource"
    CommandSavedFileEntry(_) => "saved-file-entry"
    CommandSavedFileResume(_) => "saved-file-resume"
    CommandSavedEffectPublication(_) => "saved-effect-publication"
    CommandSavedEffectOutput(_) => "saved-effect-output"
    CommandSavedEffectCompletion(_) => "saved-effect-completion"
    CommandBusinessSource(_) => "business-source"
    CommandBusinessModel(_) => "business-model"
    CommandBusinessModelHttp(_) => "business-model-http"
    CommandBusinessModelGraph(_) => "business-model-graph"
    CommandBusinessModelPlan(_) => "business-model-plan"
    CommandBusinessQueryPlan(_) => "business-query-plan"
    CommandBusinessQueryRequirement(_) => "business-query-requirement"
    CommandBusinessQueryRow(_) => "business-query-row"
    CommandBusinessQueryCapture(_) => "business-query-capture"
    CommandBusinessSourceIdentity(_) => "business-source-identity"
    CommandBusinessEffectProposals(_) => "business-effect-proposals"
    CommandBusinessEffectAcceptance(_) => "business-effect-acceptance"
    CommandBusinessEffectStart(_) => "business-effect-start"
    CommandBusinessPublication => "business-publication"
    CommandBusinessStore(_) => "business-store"
    CommandRunObservationPending => "run-observation-pending"
    CommandRunObservationStore(_) => "run-observation-store"
    CommandBusinessResult(_) => "business-result"
    CommandBusinessFileOutput(_) => "business-file-output"
    CommandPair(value) =>
      match value {
        @initial_arena.Read(read) =>
          "pair-read-" + command_preparation_read_cleanup_kind(read)
        @initial_arena.Sqlite(_) => "pair-sqlite"
        @initial_arena.Domain(_) => "pair-domain"
      }
    CommandRuntime(_) => "runtime"
    CommandSqlite(_) => "sqlite"
    CommandComponent(_) => "crypto-component"
    CommandReadCrypto(_) => "read-crypto"
    CommandSignature(_) => "signature"
    CommandJournal(_) => "journal"
    CommandAdoption(_) => "adoption"
    CommandCapture(_) => "adoption-capture"
    CommandApplication(_) => "application"
    CommandProjectMock(_) => "project-mock"
    CommandFilesystem(_) => "filesystem"
    CommandFilesystemCleanup(_) => "filesystem-cleanup"
    CommandRemoteHttpCleanup => "remote-http-cleanup"
  }
}

///|
// Preserve the original failed cleanup family without exposing messages,
// payloads, paths or opaque receivers. Physical status is the original code,
// not an inferred acknowledgement or a replacement cleanup operation.
fn command_preparation_read_cleanup_kind(
  issue : @initial_arena.InstalledArenaOriginalReadIssue,
) -> String {
  match issue {
    Domain(@initial_bootstrap.Bootstrap(@initial_bootstrap.Physical(code))) =>
      "domain-physical(" + code.to_string() + ")"
    Domain(@initial_bootstrap.Bootstrap(_)) => "domain-bootstrap"
    Domain(@initial_bootstrap.Accounting(_)) => "domain-accounting"
    Child(_) => "child-ledger"
    Read(@initial_resources.CleanupPending) => "read-ledger-pending"
    Read(_) => "read-ledger"
    Buffer(_) => "workspace"
  }
}

///|
// Disclose only closed constructor labels from the already retained failure.
// This does not inspect a path, retry acquisition, or replace cleanup custody.
fn command_adoption_capture_cause(
  issue : @local_host.NativeLocalAdoptionCaptureIssue,
) -> String {
  match issue {
    AdoptionOriginal(Filesystem(cause)) => {
      let tag = match cause {
        UnsupportedTarget => "UnsupportedTarget"
        InvalidName => "InvalidName"
        InvalidLimit => "InvalidLimit"
        RootOpen(_) => "RootOpen"
        Lock(_) => "Lock"
        AdvisoryLockHeld => "AdvisoryLockHeld"
        DirectoryCreationRefused(cause) => {
          let (kind, _) = cause.diagnostic()
          "DirectoryCreationRefused:" + kind
        }
        WriterCreate(_) => "WriterCreate"
        CapacityExceeded => "CapacityExceeded"
        WriterClosed => "WriterClosed"
        Write(_) => "Write"
        Conflict => "Conflict"
        GenerationMismatch => "GenerationMismatch"
        InvalidReadSize => "InvalidReadSize"
        IncompleteRead => "IncompleteRead"
        ReaderClosed => "ReaderClosed"
        Read(_) => "Read"
        Seal(_) => "Seal"
        Cleanup(_) => "Cleanup"
      }
      "AdoptionOriginal:Filesystem:" + tag
    }
    AdoptionOriginal(Crypto(cause)) => {
      let tag = match cause {
        UnsupportedTarget => "UnsupportedTarget"
        InvalidInput => "InvalidInput"
        LibraryLoad(_) => "LibraryLoad"
        InvalidPublicKey(_) => "InvalidPublicKey"
        InvalidPrivateKey(_) => "InvalidPrivateKey"
        UnsupportedKey(_) => "UnsupportedKey"
        Verification(_) => "Verification"
        Signing(_) => "Signing"
        CleanupPending => "CleanupPending"
        CloseUnconfirmed(_) => "CloseUnconfirmed"
      }
      "AdoptionOriginal:Crypto:" + tag
    }
    AdoptionOriginal(cause) =>
      "AdoptionOriginal:" +
      command_preparation_cleanup_cause(CommandAdoption(cause))
    other => command_preparation_cleanup_cause(CommandCapture(other))
  }
}

///|
fn[T] command_preparation_result(
  result : Result[T, LocalCommandPreparationIssue],
  stage~ : String? = None,
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    // read_command retains the original public ClientStop across its physical
    // return. Preserve that application failure after the return completes;
    // it must not become an unrelated preparation/supplier error.
    Err(CommandApplication(message)) =>
      stop(local_command_recovery_failure(message))
    Err(CommandSavedEffectRefusal(refusal)) =>
      stop(local_command_recovery_failure(refusal.code()))
    Err(issue) => {
      // Closed caller-owned labels and the existing error-family projection
      // identify the failed boundary without exposing paths, keys or messages.
      // Select the closed original constructor before the same existing
      // joins. Never inspect its payload or replace the cleanup receiver.
      let kind = match issue {
        CommandRead(Domain(original)) =>
          command_read_domain_cause(original, read_kind=true)
        CommandRead(Child(_)) => "read:Child"
        CommandRead(Read(_)) => "read:Read"
        CommandRead(Buffer(_)) => "read:Buffer"
        _ => command_preparation_cleanup_kind(issue)
      }
      let message = match stage {
        None => "LocalCommandPreparationUnavailable"
        Some(name) => "LocalCommandPreparationUnavailable:" + name + ":" + kind
      }
      let disclosed = match issue {
        CommandAdoption(InterruptedInitialization) if stage
          is Some("retained-installation") =>
          message +
          ". Local installation did not finish initializing. Use a new, unused --state-dir."
        CommandAdoption(cause) => cause.source_access_code(message)
        CommandCapture(original) =>
          message + ":" + command_adoption_capture_cause(original)
        CommandFilesystem(original) =>
          local_bounded_file_diagnostic_message(message, original)
        _ => message
      }
      stop(local_command_recovery_failure(disclosed))
    }
  }
}

///|
// Selection only: the downstream original/current/Account admissions remain
// mandatory. A private submission or an absent business original cannot select
// the public Run's operational route.
fn local_command_preparation_operation_selected(
  matches : @argparse.Matches,
  operation : String,
  business_selected : Bool,
  retained_stream_selected~ : Bool = false,
) -> Bool raise ClientStop {
  operation == "check" ||
  operation == "explain" ||
  operation == "adopt" ||
  (
    matches.subcommand is Some((selected, _)) &&
    selected == operation &&
    (
      selected == "connect" ||
      selected == "checkpoint-state" ||
      selected == "delivery-attempt" ||
      selected == "lookup-policy-upgrade" ||
      selected == "new-submission" ||
      selected == "lookup-submission" ||
      selected == "lookup-request" ||
      (
        retained_stream_selected &&
        (
          selected == "lookup-preparation-grant" ||
          selected == "lookup-preparation-raw" ||
          selected == "upgrade-policy"
        )
      ) ||
      selected == "cancel" ||
      selected == "reconcile" ||
      selected == "lookup-cancellation"
    )
  ) ||
  (
    matches.subcommand is Some((selected, _)) &&
    selected == operation &&
    local_quick_query_operation(selected) &&
    business_selected
  ) ||
  local_checkpoint_action_selected(matches, operation) ||
  (
    matches.subcommand is Some((selected, _)) &&
    selected == operation &&
    local_command_status_selected(matches)
  ) ||
  (
    operation == "read" &&
    matches.subcommand is Some(("read", _)) &&
    business_selected &&
    retained_stream_selected &&
    required(matches, "mode") == "local"
  ) ||
  (
    operation == "result" &&
    matches.subcommand is Some(("result", child)) &&
    optional(child, "run") is Some(_) &&
    business_selected &&
    optional(child, "ref-file") is None &&
    optional(child, "submission-ref-file") is None
  ) ||
  (
    business_selected &&
    operation == "run" &&
    matches.subcommand is Some(("run", _))
  )
}

///|
// Select from the original Journal before opening an operator declaration.
fn LocalCommandPreparationOriginal::retained_product_settings(
  self : LocalCommandPreparationOriginal,
  parent : String,
  shared : Bool,
  source_access~ : @local_host.NativeLocalSourceAccess? = None,
) -> @run_host.ClientLocalRetainedProductSettings raise ClientStop {
  guard self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.read is Some(read) &&
    self.retained_product is None else {
    stop("LocalProductCustodyUnavailable")
  }
  let crypto = command_preparation_result(
    self.library(true),
    stage=Some("installation-signature"),
  )
  let original = @local_host.prepare_native_local_retained_product_opening(
    parent,
    self.profile.diagnostic_ceiling,
    host,
    pair,
    read,
    crypto,
    self.metadata_retained,
    journal_open=@local_journal.open_host_journal,
    shared~,
    runtime=self.runtime,
  )
  self.retained_product = Some(original)
  command_preparation_result(
    self.leave(),
    stage=Some("installation-read-return"),
  )
  let selected = command_preparation_result(
    original.observe(source_access~).map_err(issue => CommandAdoption(issue)),
    stage=Some("retained-installation"),
  )
  self.metadata_retained = original.metadata_retained()
  command_preparation_result(
    self.enter(),
    stage=Some("installation-read-reenter"),
  )
  selected
}

///|
// The selected package and all of its original asset observations use the
// Runtime's own full scopes. Only then enter the same consuming Read for the
// retained Product/Host selection; do not nest Runtime acquisition inside it.
async fn LocalCommandPreparationOriginal::execute_product_command(
  self : LocalCommandPreparationOriginal,
  matches : @argparse.Matches,
  operation : String,
) -> String raise ClientStop {
  if !local_command_preparation_operation_selected(
      matches,
      operation,
      self.business is Some(_),
      retained_stream_selected=self.native_storage.publication_snapshot_bytes
        is Some(_),
    ) {
    stop("LocalCommandPreparationOperationUnavailable")
  }
  if !(matches.sources.get("config-root") is Some(@argparse.Default)) {
    stop("ExplicitLocalRootRequiresConfiguration")
  }
  guard self.runtime is Some(physical) else {
    stop("LocalCommandPreparationUnavailable")
  }
  // Project discovery was already inside this Read. Suspend only this scope
  // while the Runtime performs its own original-current brackets.
  command_preparation_result(self.leave(), stage=Some("runtime-return"))
  let runtime = local_packaged_runtime_from_physical(physical)
  command_preparation_result(self.enter(), stage=Some("runtime-reenter"))
  // Required HOME/path decoding and selection now allocate in the same
  // consuming Read; an explicit directory never obtains the HOME workspace.
  let location = local_product_original_location(optional(matches, "state-dir"))
  let configuration_root = if location.parent_path == "/" {
    "/" + location.directory_name
  } else {
    location.parent_path + "/" + location.directory_name
  }
  let (_, selected_child) = matches.subcommand.unwrap()
  let source_path = configuration_root + "/source"
  let parent = command_preparation_result(
    self.select_product_parent(location.parent_path),
    stage=Some("product-parent"),
  )
  let first = parent
    .inspect_directory(location.directory_name)
    .unwrap_or_else(() => stop("LocalProductCustodyUnavailable"))
    is None
  let selects_project_sources = self.project is Some(project) &&
    project.source_adoption is Some(_)
  // The existing Store protects a project Source selection change with its
  // Journal Write. Its installation can remain open for retained Run readers.
  let shared_product_read = operation != "adopt" || selects_project_sources
  let configuration_name = if first {
    None
  } else {
    match
      self.retained_product_settings(
        configuration_root,
        shared_product_read,
        source_access=if shared_product_read {
          Some(local_command_source_access(operation, selected_child))
        } else {
          None
        },
      ) {
      @run_host.SdkProduct(_) | @run_host.SdkEffectProduct(_) => None
      @run_host.OperatorProduct(name) => Some(name)
    }
  }
  let declared_mock = self.project is Some(project) &&
    project.profile == Some("mock")
  let initial_signing = operation == "adopt" &&
    selected_child.flags.get("initialize-signing").unwrap_or(false)
  let operator_requested = initial_signing ||
    optional(matches, "host-config") is Some(_)
  let mock = if first &&
    operation == "adopt" &&
    (declared_mock || operator_requested) &&
    self.project is Some(project) &&
    project.mock_declarations is Some(declarations) {
    Some(
      declarations
      .account_subjects(request => self.prepare_account_construction(request))
      .unwrap_or_else(() => stop("LocalMockAccountConstructionUnavailable"))
      .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable")),
    )
  } else {
    None
  }
  let sdk_mock = if declared_mock &&
    !operator_requested &&
    mock is Some((subjects, targets)) &&
    !subjects.sources.is_empty() &&
    targets.is_empty() &&
    subjects.model_tasks.is_empty() {
    Some(subjects)
  } else {
    None
  }
  let empty_mock = mock is Some((subjects, targets)) &&
    subjects.sources.is_empty() &&
    targets.is_empty() &&
    subjects.model_tasks.is_empty()
  let initial_operator = first &&
    operation == "adopt" &&
    ((declared_mock && sdk_mock is None && !empty_mock) || operator_requested)
  if first &&
    declared_mock &&
    operation != "adopt" &&
    (
      local_quick_query_operation(operation) ||
      matches.subcommand is Some(("run", _))
    ) {
    stop("ExplicitLocalAdoptionRequired")
  }
  if configuration_name is None && !initial_operator {
    if operation == "result" {
      return self.execute_adopted_saved_result(
        configuration_root, runtime, selected_child,
      )
    }
    if local_sdk_product_command_requested(matches) {
      if operation == "read" {
        if first {
          stop("LocalOriginalRunUnavailable")
        }
        let input_root = optional(matches, "input-root").unwrap_or_else(() => {
          @env.current_dir().unwrap_or_else(() => {
            stop("LocalDocumentRootUnavailable")
          })
        })
        return self.execute_adopted_reference_read(
          configuration_root, runtime, input_root, selected_child,
        )
      }
      if operation == "adopt" {
        return self.execute_sdk_product_adoption(
          location,
          configuration_root,
          selected_child,
          first,
          mock=sdk_mock,
        )
      }
      return self.execute_sdk_product_operation(
        location, configuration_root, runtime, matches, operation, selected_child,
        first,
      )
    }
    stop("LocalRunInstallationRequired")
  }
  let originals = if initial_operator {
    let ownership = parent
      .bootstrap_parent_ownership()
      .unwrap_or_else(() => stop("LocalProductHomeUntrusted"))
    let (mock, mock_preparation, host_configuration) = match mock {
      Some((subjects, targets)) => {
        let signing = !targets.is_empty()
        let plural = targets.length() > 1
        // The selected subject record, returned triple and its tagged
        // options borrow the already funded target and Source arrays.
        // The plural callback borrows the same installing command Read.
        let controls : @authorization.AccountConfigurationConstructionUnits = {
          record_headers: 3L +
          (if signing { 2L } else { 0L }) +
          (if plural { 3L } else { 0L }),
          reference_slots: 12L +
          (if signing { 2L } else { 0L }) +
          (if plural { 5L } else { 0L }),
          scalar_words: 1L +
          (if signing { 2L } else { 0L }) +
          (if plural { 1L } else { 0L }),
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        }
        if !self.prepare_account_construction({
            retained: controls,
            execution: controls,
          }) {
          stop("LocalMockAccountConstructionUnavailable")
        }
        let control = @authorization.local_mock_control_connection_prepared(
            subjects.control_connection,
            None,
            None,
            subjects.sources,
            targets,
            request => self.prepare_account_construction(request),
          )
          .unwrap_or_else(() => stop("LocalMockAccountConstructionUnavailable"))
          .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable"))
        if plural {
          @authorization.validate_local_mock_inventory_prepared(
            control,
            subjects.sources,
            subjects.model_tasks,
            subjects.request_target,
            targets,
            request => self.prepare_account_construction(request),
          )
          .unwrap_or_else(() => stop("LocalMockAccountConstructionUnavailable"))
          .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable"))
        }
        let host_configuration = if signing {
          Some(self.select_operator_host(matches, true))
        } else {
          None
        }
        let selected = {
          ..subjects,
          control_connection: control,
          signing_key_resource: if signing {
            Some("key/initial-host-attestation")
          } else {
            None
          },
        }
        let preparation = if plural {
          Some(
            (
              targets,
              fn(request : @authorization.AccountConfigurationConstruction) {
                self.prepare_account_construction(request)
              },
            ),
          )
        } else {
          None
        }
        (Some(selected), preparation, host_configuration)
      }
      _ => (None, None, None)
    }
    let upstream_model_outputs = if self.project is Some(project) &&
      project.mock_declarations is Some(_) &&
      project.metadata.mock_upstream_model_outputs_file() is Some(path) {
      let wire = match local_project_required_declaration(project, Some(path)) {
        Ok(value) => value
        Err(_) => stop("LocalOriginalModelOutputPolicyUnavailable")
      }
      let extent = @run_host.client_project_model_environment_read_inventory(
          wire,
        )
        .bind(@execution.preparation_representation_cost)
        .unwrap_or_else(() => stop("LocalOriginalModelOutputPolicyUnavailable"))
      local_host_metadata_prepare(extent, extent)
      let body = @utf8.encode(wire)
      guard @local_host.native_model_output_policy_valid(
        body,
        @run_host.client_local_model_task_limits().bodies,
      ) else {
        stop("InvalidProjectBindings")
      }
      Some(body)
    } else {
      None
    }
    let selected = @run_host.client_native_local_finite_product_originals(
      configuration_root,
      runtime.sqlite,
      runtime.crypto,
      local_utc_now(),
      runtime.assets,
      runtime.manifest,
      shared_journal=true,
      query_contracts=runtime.physical
        .query_contract_assets()
        .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged")),
      mock~,
      mock_preparation~,
      host_configuration~,
      upstream_model_outputs~,
      declared_file=self.project
        .bind(project => project.mock_declarations)
        .bind(declarations => {
          if declarations._retained_catalog.count() == 0 {
            None
          } else {
            Some(
              (
                declarations._retained_connections,
                declarations._retained_catalog,
                declarations._retained_data_file,
              ),
            )
          }
        }),
    ).unwrap_or_else(() => stop("LocalProductDefaultsNotAdmitted"))
    let selected = local_product_policy_originals(
      selected,
      Some(@local_values.client_local_resource_policy()),
      ordinary=true,
    )
    if !(parent.bootstrap_parent_ownership() is Ok(current) &&
      current == ownership) {
      stop("LocalProductHomeUntrusted")
    }
    Some(selected)
  } else {
    None
  }
  if originals is Some(files) {
    command_preparation_result(
      self.stage_installation(location, files),
      stage=Some("product-stage"),
    )
    self.initial_product_selected = true
  }
  let original_runtime = text_file(source_path, "runtime.json", 65536L)
  local_product_require_same_runtime_wire(
    original_runtime,
    @run_host.client_native_local_runtime_original(runtime.manifest),
  )
  let configuration_name = configuration_name.unwrap_or("config.json")
  let configuration = local_host_configuration_text_file(
    source_path, configuration_name,
  )
  let settings = local_host_settings(configuration, configuration_name~)
  if settings.state_parent != configuration_root {
    stop("LocalPublicationOriginalLocationChanged")
  }
  if settings.sqlite_library != runtime.sqlite ||
    settings.signature_library != runtime.crypto ||
    !settings.installation_files.contains("runtime.json") {
    stop("PackagedLocalRuntimeChanged")
  }
  // Bind runtime and configuration bytes to the same adoption before the
  // state owner enters its first or retained Journal Read.
  if optional(matches, "input-root") is None {
    matches.values["input-root"] = [
      @env.current_dir().unwrap_or_else(() => {
        stop("LocalDocumentRootUnavailable")
      }),
    ]
  }
  matches.values["config-root"] = [source_path]
  matches.values["config-file"] = [configuration_name]
  let (_, child) = matches.subcommand.unwrap()
  execute_native_local_adoption(
    matches,
    operation,
    child,
    preparation=Some(self),
    preparation_runtime=Some(runtime),
    configuration_original=Some((configuration, settings)),
  )
}

///|
fn LocalCommandPreparationOriginal::execute_sdk_product_adoption(
  self : LocalCommandPreparationOriginal,
  location : LocalProductLocation,
  parent : String,
  child : @argparse.Matches,
  first : Bool,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
) -> String raise ClientStop {
  guard self.native_storage.publication_snapshot_bytes is Some(_) &&
    self.native_storage.journal_shared_wal_bytes > 0L else {
    stop("LocalPublicationOriginalStorageUnavailable")
  }
  let source_path = parent + "/source"
  if first {
    self.stage_fresh_sdk_product(location, source_path, mock~)
  }
  self.prepare_sdk_product_journal(
    parent,
    source_path,
    @run_host.client_local_product_sdk_settings(),
    first,
    explicit_adopt=true,
  )
  command_preparation_result(
    self.read_command(fn(host, capture) {
      try {
        let account = local_host_result(
          capture.configuration_in_original_read(),
        )
        let reply = local_adoption_metadata_reply(
          true,
          account.account_id(),
          account.configuration_cid(),
          host.adoption_cid(),
          child,
        )
        if self.project is Some(project) &&
          project.source_adoption is Some(connections) {
          let (principal, _) = @run_host.client_local_product_default_control()
          local_host_result(
            capture.adopt_project_sources_in_original_read(
              project.directory,
              connections,
              principal,
              read_definition=command_project_rest_definition,
              standard_account=if @run_host.client_local_product_has_automatic_account(
                  account,
                ) {
                Some(account.configuration_cid())
              } else {
                None
              },
            ),
          )
        }
        Ok(reply)
      } catch {
        ClientStop(message) => Err(message)
      }
    }),
  )
}

///|
fn LocalCommandPreparationOriginal::stage_fresh_sdk_product(
  self : LocalCommandPreparationOriginal,
  location : LocalProductLocation,
  source_path : String,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
) -> Unit raise ClientStop {
  let at = local_utc_now()
  let selected = match mock {
    Some(subjects) => {
      let prepare = request => self.prepare_account_construction(request)
      guard @authorization.local_mock_control_connection_prepared(
          subjects.control_connection,
          None,
          None,
          subjects.sources,
          [],
          prepare,
        )
        is Some(Ok(control)) &&
        control == subjects.control_connection else {
        stop("LocalProjectBindingsUnavailable")
      }
      @run_host.client_local_product_sdk_mock_bootstrap_originals(
        source_path,
        at,
        subjects,
        [],
        prepare,
      )
    }
    None =>
      @run_host.client_local_product_sdk_bootstrap_originals(source_path, at)
  }
  let originals = selected.unwrap_or_else(() => {
    stop("LocalProductDefaultsNotAdmitted")
  })
  command_preparation_result(
    self.stage_installation(location, originals.source_files()),
    stage=Some("product-stage"),
  )
}

///|
// Explicit operator DATA selects no executable or Library. Reuse the SAME
// packaged Runtime and command carrier before opening its configuration Root;
// the adoption Owner still captures every original/current generation.
async fn LocalCommandPreparationOriginal::execute_operator_command(
  self : LocalCommandPreparationOriginal,
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  guard matches.sources.get("config-file") is Some(@argparse.Argv) &&
    self.runtime is Some(physical) else {
    stop("ExplicitLocalConfigurationRequiresOriginalSupplier")
  }
  command_preparation_result(self.leave(), stage=Some("runtime-return"))
  let runtime = local_packaged_runtime_from_physical(physical)
  command_preparation_result(self.enter(), stage=Some("runtime-reenter"))
  execute_native_local_adoption(
    matches,
    operation,
    child,
    preparation=Some(self),
    preparation_runtime=Some(runtime),
  )
}

///|
// Continue the existing selected configuration comparisons. The same actual
// adoption capture owns every partial Root/Lock and the original child Journal;
// this path never loads a second SQLite Library or a stock Crypto fallback.
async fn LocalCommandPreparationOriginal::execute_adopted_command(
  self : LocalCommandPreparationOriginal,
  operation : String,
  root : String,
  configuration : LocalCommandConfiguration,
  selected_files : Array[String],
  selected_additional : Array[(String, Bytes)],
  input_root : String,
  child : @argparse.Matches,
  preparation_runtime~ : LocalPackagedRuntime? = None,
) -> String raise ClientStop {
  let settings = configuration.settings
  let input = match
    settings.retained_adoption_input(
      settings.state_parent,
      root,
      selected_files,
    ) {
    Ok(input) => input
    Err(_) => stop("LocalPublicationOriginalLocationChanged")
  }
  let name = configuration.configuration_name
  let environment_name = configuration.environment_name
  // This selected status route returns State only on success. Its failures
  // are command diagnostics, never a legacy Run/Unknown response container.
  if local_run_observation_operation(operation) {
    command_preparation_diagnostic.val = RunObservationFailed
  }
  let session = command_preparation_result(
    self.prepare_adoption(
      input,
      operation == "adopt" || self.initial_product_selected,
      explicit_adopt=operation == "adopt",
      source_originals=Some(configuration.sources),
      environment_file=Some(environment_name),
      initialization=@local_host.WithOperationCustody,
      effect_http=settings.effect_http_installation,
      model_configurations=settings.selected_model_configurations(
        @run_host.client_local_model_task_limits().bodies,
      ),
      model_authorization=configuration.model_authorization,
      selected_calendar=settings.calendar_table is Some(_),
    ),
    stage=Some("adoption-open"),
  )
  let expected = [(environment_name, configuration.environment_body)]
  let (source_names, selector_names) = settings.source_check_namespaces
  let namespaced_check = operation == "check" &&
    (source_names is Some(_) || selector_names is Some(_))
  if settings.effect_http_installation is Some(_) ||
    settings.initial_host_signing is Some(_) ||
    configuration.model_authorization is Some(_) ||
    namespaced_check {
    local_host_result(
      session.retain_operator_configuration(
        name,
        configuration.configuration_body,
        settings,
        environment_name,
        configuration.environment_evidence,
        match configuration.run_original {
          Some(OperatorRun(original)) => Some(original)
          _ => None
        },
      ),
    )
  } else {
    expected.push((name, configuration.configuration_body))
  }
  for item in selected_additional {
    expected.push(item)
  }
  for (file, body) in expected {
    guard session.selected_configuration(file) is Ok(selected) &&
      selected == body else {
      stop("LocalConfigurationChanged")
    }
  }
  // Trusted literal quick queries may initialize a genuinely absent default
  // Host through the same original Session. This selects physical setup only,
  // not Reviewer registration, Effect approval or missing-state repair.
  // Explicit first Product adoption uses that same initial-signing entrance;
  // the original Session still checks eligibility before issuing material.
  let initialize_signing = (
      operation == "adopt" &&
      child.flags.get("initialize-signing").unwrap_or(false)
    ) ||
    (self.initial_product_selected && settings.initial_host_signing is Some(_))
  command_preparation_result(
    self.prepare_adopted_journal(
      {
        initialize_signing,
        ttl_ms: settings.ttl_ms,
        max_records: settings.record_limit,
        max_snapshot_bytes: settings.snapshot_bytes,
        initial_host_signing: settings.initial_host_signing,
      },
      signing_installations=configuration.model_authorization
        .map(original => original.signing_installations())
        .unwrap_or([]),
    ),
    stage=Some("journal-open"),
  )
  |> ignore
  let retained_run_entrance = local_retained_run_entrance(operation, child)
  let running_program = operation == "run"
  if local_cli_publication_work(operation) {
    self.prepare_publication_entrance(
      settings.state_parent,
      allow_journal_status=retained_run_entrance,
    )
  }
  if operation == "status" ||
    operation == "wait" ||
    operation == "delivery-attempt" ||
    operation == "lookup-preparation-raw" ||
    operation == "cancel" ||
    operation == "approve" ||
    operation == "reject" ||
    operation == "reconcile" ||
    (running_program && !child.flags.get("json").unwrap_or(false)) {
    command_preparation_result(self.prepare_run_observation_operation())
  }
  let require_configuration = fn(
    capture : @local_host.NativeLocalJournalCapture,
  ) -> Unit raise ClientStop {
    // Join the already decoded DATA to this original captured selection
    // once. Trusted internal consumers reuse it; Account/current admission
    // and the actual Read/Runtime lifetime remain with their existing owners.
    guard capture.selected_configuration_in_original_read(name)
      is Ok(selected_configuration) &&
      selected_configuration == configuration.configuration_body &&
      capture.selected_configuration_in_original_read(environment_name)
      is Ok(selected_environment) &&
      selected_environment == configuration.environment_body &&
      configuration.declared_file_source_current(capture) else {
      stop("LocalConfigurationChanged")
    }
  }
  if local_run_observation_operation(operation) {
    let runtime = preparation_runtime.unwrap_or_else(() => {
      stop("LocalRunObservationOriginalUnavailable")
    })
    let primary : Ref[String?] = Ref(None)
    match
      self.status_read_scope((_, capture) => {
        try {
          require_configuration(capture)
          Ok(())
        } catch {
          ClientStop(message) => {
            primary.val = Some(message)
            Err(@run_host.StatusOriginalUnavailable)
          }
        }
      }) {
      Ok(_) => ()
      Err(issue) => stop(local_common_status_failure(issue, primary.val))
    }
    return self.read_selected_status(
      configuration, runtime, input_root, operation, child,
    )
  }
  if operation == "read" {
    if optional(child, "format") == Some("arrow") {
      stop("LocalArrowResultRequiresResultCommand")
    }
    return self.read_saved_stdout((host, capture) => {
      require_configuration(capture)
      guard self.host is Some(physical) &&
        self.pair is Some(pair) &&
        physical.borrow_local_host_sqlite(pair) is Ok(sqlite) else {
        stop("LocalReadOriginalCustodyUnavailable")
      }
      let quote = local_host_metadata_price(
        local_host_metadata_units(14L, 34L, 0L, 0L),
      )
      command_preparation_result(self.prepare_host_metadata(quote, quote))
      prepare_local_saved_read(
        host,
        settings,
        sqlite,
        input_root,
        child,
        prepared=(self, configuration, capture),
      )
    })
  }
  let crypto = self.inner_library.unwrap()
  let selected_result = fn(
    host : @local_host.NativeLocalHostConnection,
    capture : @local_host.NativeLocalJournalCapture,
  ) -> LocalCommandResultOriginal raise ClientStop {
    let runtime = preparation_runtime.unwrap_or_else(() => {
      stop("LocalBusinessOriginalUnavailable")
    })
    guard self.host is Some(physical) &&
      self.pair is Some(pair) &&
      physical.borrow_local_host_sqlite(pair) is Ok(sqlite) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    self.prepare_original_result(
      host,
      capture,
      settings,
      name,
      runtime,
      sqlite,
      child,
      configuration=Some(configuration),
      preparation=SelectForSavedRead,
    )
  }
  if operation == "result" &&
    !child.values.contains("output") &&
    !child.values.contains("deliver") {
    local_result_stdout_only(child)
    return self.read_saved_stdout((host, capture) => {
      require_configuration(capture)
      selected_result(host, capture).select_saved_result(
        settings.principal,
        local_result_format(child),
        _ => local_generation_cid(crypto),
      )
    })
  }
  if operation == "result" {
    let directory = @env.current_dir().unwrap_or_else(() => {
      stop("ProjectConfigurationDirectoryUnavailable")
    })
    let delivery = local_result_delivery_selection(child, directory)
    return self.read_saved_files(
      (host, capture) => {
        require_configuration(capture)
        selected_result(host, capture)
      },
      settings,
      crypto,
      delivery,
    )
  }
  let quick_query = local_quick_query_operation(operation)
  if quick_query || running_program {
    return self.present_command((host, capture) => {
      require_configuration(capture)
      let runtime = preparation_runtime.unwrap_or_else(() => {
        stop("LocalBusinessOriginalUnavailable")
      })
      if quick_query {
        self.execute_original_quick_query(
          host, capture, configuration, runtime, input_root, operation, child,
        )
      } else {
        self.execute_selected_run(
          host, capture, configuration, runtime, crypto, input_root, operation, child,
        )
      }
    })
  }
  if operation == "approve" || operation == "reject" || operation == "reconcile" {
    return self.execute_original_checkpoint_command(
      preparation_runtime,
      operation,
      input_root,
      child,
      capture => {
        require_configuration(capture)
        configuration
      },
    )
  }
  if operation == "adopt" &&
    self.project is Some(project) &&
    project.source_adoption is Some(connections) {
    let journal = self
      .command_journal()
      .unwrap_or_else(() => stop("LocalHostAdoptionRefused"))
    let written = local_host_result(
      self.with_command_journal_read(journal, (_, capture) => {
        try {
          require_configuration(capture)
          local_host_result(
            capture.adopt_project_sources_in_original_read(
              project.directory,
              connections,
              settings.principal,
              read_definition=command_project_rest_definition,
            ),
          )
          Ok(())
        } catch {
          ClientStop(message) => Err(message)
        }
      }),
    )
    if written is Err(message) {
      stop(message)
    }
  }
  let raw_return : Ref[LocalCommandPreparationRawReturn?]? = if operation ==
    "lookup-preparation-raw" {
    Some(Ref(None))
  } else {
    None
  }
  let reply = command_preparation_result(
    self.read_command(fn(host, capture) {
      try {
        require_configuration(capture)
        let body = if operation == "check" {
          self.check_original_request(
            host, capture, crypto, configuration, input_root, child,
          )
        } else if operation == "new-submission" {
          local_new_submission_reference(settings, capture, child)
        } else if operation == "lookup-submission" {
          local_submission_lookup(
            host,
            settings,
            crypto,
            input_root,
            child,
            capture=Some(capture),
            namespace_id=configuration.submission_namespace(capture),
          )
        } else if operation == "lookup-request" {
          local_request_lookup(
            host,
            settings,
            crypto,
            child,
            capture=Some(capture),
            namespace_id=configuration.submission_namespace(capture),
          )
        } else if operation == "checkpoint-state" {
          local_checkpoint_metadata_lookup_with_capture(
            host,
            settings,
            crypto,
            input_root,
            child,
            capture=Some(capture),
          )
        } else if operation == "lookup-preparation-grant" {
          let runtime = self.runtime.unwrap_or_else(() => {
            stop("PackagedLocalRuntimeChanged")
          })
          let run_file = settings.run_file.unwrap_or_else(() => {
            stop("LocalRunInstallationRequired")
          })
          capture
          .bind_packaged_runtime_in_original_read(
            runtime,
            settings.principal,
            settings.connection,
            environment_name,
            run_file,
            "runtime.json",
          )
          .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
          local_preparation_grant_lookup(
            host,
            settings,
            crypto,
            input_root,
            child,
            capture=Some(capture),
          )
        } else if operation == "lookup-preparation-raw" {
          guard self.host is Some(physical) &&
            self.pair is Some(pair) &&
            raw_return is Some(pending) else {
            stop("LocalRunObservationOriginalUnavailable")
          }
          let sqlite = physical
            .borrow_local_host_sqlite(pair)
            .unwrap_or_else(() => stop("LocalRunObservationOriginalUnavailable"))
          local_preparation_raw_lookup(
            host,
            settings,
            crypto,
            sqlite,
            input_root,
            child,
            prepared=(self, configuration, capture, pending),
          )
        } else if operation == "delivery-attempt" {
          let physical = self.host.unwrap_or_else(() => {
            stop("LocalRunObservationOriginalUnavailable")
          })
          let pair = self.pair.unwrap_or_else(() => {
            stop("LocalRunObservationOriginalUnavailable")
          })
          let sqlite = physical
            .borrow_local_host_sqlite(pair)
            .unwrap_or_else(() => stop("LocalRunObservationOriginalUnavailable"))
          local_delivery_attempt_lookup(
            host,
            settings,
            crypto,
            sqlite,
            input_root,
            child,
            prepared=(self, configuration, capture),
          )
        } else if operation == "lookup-policy-upgrade" ||
          operation == "upgrade-policy" {
          let runtime = self.runtime.unwrap_or_else(() => {
            stop("PackagedLocalRuntimeChanged")
          })
          let run_file = settings.run_file.unwrap_or_else(() => {
            stop("LocalRunInstallationRequired")
          })
          capture
          .bind_packaged_runtime_in_original_read(
            runtime,
            settings.principal,
            settings.connection,
            environment_name,
            run_file,
            "runtime.json",
          )
          .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
          local_run_policy_upgrade_operation(
            host,
            settings,
            crypto,
            operation,
            child,
            capture=Some(capture),
          )
        } else if operation == "lookup-cancellation" || operation == "cancel" {
          local_cancellation_operation(
            self,
            host,
            settings,
            crypto,
            input_root,
            child,
            capture,
            operation == "cancel",
            namespace_id => {
              Ok(
                self.open_cancellation_store(
                  host, capture, configuration, namespace_id,
                ),
              ) catch {
                ClientStop(message) => Err(message)
              }
            },
            configuration~,
          )
        } else if operation == "explain" {
          if optional(child, "run") is Some(_) {
            local_saved_run_explain(
              host,
              settings,
              crypto,
              child,
              capture=Some(capture),
            )
          } else {
            self.explain_original_request(
              host,
              capture,
              crypto,
              configuration,
              input_root,
              child,
              preparation_runtime.map(runtime => runtime.installed_contracts),
            )
          }
        } else {
          let runtime = self.runtime.unwrap()
          let run_file = settings.run_file.unwrap_or_else(() => {
            stop("LocalRunInstallationRequired")
          })
          local_host_result(
            capture.bind_packaged_runtime_in_original_read(
              runtime,
              settings.principal,
              settings.connection,
              environment_name,
              run_file,
              "runtime.json",
              admitted_environment=configuration.environment,
            ),
          )
          let account = local_host_result(
            capture.configuration_in_original_read(),
          )
          if account.account_id() != settings.account_id {
            stop("LocalConfigurationChanged")
          }
          let body = local_adoption_metadata_reply(
            operation == "adopt",
            settings.account_id,
            account.configuration_cid(),
            host.adoption_cid(),
            child,
          )
          local_host_result(capture.check_current_in_original_read())
          // Adoption is the closed writer of the configured projection.
          // Return the prepared reply after its commit. No later operation
          // in this callback consumes the invalidated installation snapshot.
          if operation == "adopt" &&
            settings.model_http_installations is Some(selected) {
            let configurations = self.read_model_http_configurations(
              capture,
              selected,
              @run_host.client_local_model_task_limits(),
            )
            local_host_result(
              capture.adopt_model_http_configurations_in_original_read(
                configurations,
              ),
            )
          }
          body
        }
        Ok(
          if running_program && !child.flags.get("json").unwrap_or(false) {
            self.prepare_human_run_reply(settings, body)
          } else {
            body
          },
        )
      } catch {
        ClientStop(message) => Err(message)
      }
    }),
  )
  if raw_return is Some(pending) {
    guard pending.val is Some(original) else {
      stop("LocalPreparationRawLookupUnavailable")
    }
    pending.val = None
    self.finish_preparation_raw_return(original)
  }
  reply
}

///|
// Project discovery may advance only after the same missing-file receiver has
// acknowledged its cleanup. Retain it before returning to the existing caller;
// an unresolved Reader/Root prevents a second physical acquisition.
fn command_project_original_text(
  root : String,
  name : String,
) -> Result[String, @files.NativeBoundedTextFailure] raise ClientStop {
  command_project_text_with_limit(root, name, None)
}

///|
fn command_project_text_with_limit(
  root : String,
  name : String,
  max_size : Int64?,
) -> Result[String, @files.NativeBoundedTextFailure] raise ClientStop {
  guard command_preparation_invocation.val is Some(original) else {
    return @files.read_bounded_text_file_with_custody(
      root,
      name,
      max_size.unwrap_or(65536L),
    )
  }
  if (!original.phase_open && !original.journal_read_open) ||
    original.closing ||
    original.closed ||
    original.primary is Some(_) {
    stop("LocalCommandPreparationUnavailable")
  }
  if original.read_failure is Some(previous) {
    match previous.retry_cleanup() {
      Err(_) => return Err(previous)
      Ok(_) => original.read_failure = None
    }
  }
  let result = @files.read_observed_text_file_in_current_read_context_with_custody(
    root,
    name,
    original.profile.diagnostic_ceiling,
    bytes => {
      if max_size is Some(limit) && bytes > limit {
        return false
      }
      match original.prepare_project_text_payload(bytes) {
        Ok(_) => true
        Err(issue) => {
          original.retain_primary(issue)
          false
        }
      }
    },
  )
  if result is Err(failure) {
    original.read_failure = Some(failure)
  }
  result
}

///|
fn command_project_rest_definition(path : String) -> String? {
  guard path.rev_find("/") is Some(slash) else { return None }
  let parent = if slash == 0 { "/" } else { path[:slash].to_owned() }
  command_project_text_with_limit(
    parent,
    path[slash + 1:].to_owned(),
    Some(65536L),
  ).to_option() catch {
    ClientStop(_) => None
  }
}

///|
// The bounded Reader's original transport/UTF8 envelope, also used by the
// existing Request intake: fixed controls, one Reader quantum and overlapping
// accumulation/copy buffers. These are representation quantities, not input
// ceilings, parser/Account admission or a physical allocation theorem.
fn local_project_text_payload_extent(bytes : Int64) -> (Int64, Int64)? {
  if bytes < 0L || bytes > 2147483518L {
    return None
  }
  guard @execution.checked_preparation_add_product(0L, bytes, 2L)
    is Some(text_peak) &&
    @execution.checked_preparation_add_product(65536L, bytes, 4L)
    is Some(wire_peak) &&
    @execution.preparation_representation_cost({
      record_headers: 8L,
      reference_slots: 16L,
      scalar_words: 16L,
      owned_utf16_units: bytes,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: 8L,
      reference_slots: 16L,
      scalar_words: 16L,
      owned_utf16_units: text_peak,
      owned_wire_bytes: wire_peak,
    })
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
// Project discovery precedes the business Request. Use only the SAME entered
// initial Read, retaining each new text frame before its Reader/buffers exist.
// The existing owner checks selected policy/currentness and obtains actual
// domain backing before growing the original reservation. No MAX is prepaid.
fn LocalCommandPreparationOriginal::prepare_project_text_payload(
  self : Self,
  bytes : Int64,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard local_project_text_payload_extent(bytes) is Some((r, e)) else {
    return Err(CommandUnavailable)
  }
  // Keep the actual escaping String in the same metadata prefix used by the
  // next parser/index/settings constructor. Finished Reader scratch is a max,
  // never a second retained frame or a sum of historical temporary peaks.
  self.prepare_host_metadata(r, e)
}

///|
// The same cancellation reference survives command/cleanup failure. It grants
// no resend, physical ACK or replacement operation.
fn local_command_recovery_failure(message : String) -> String {
  match command_preparation_invocation.val {
    Some(original) =>
      local_cancellation_recovery_failure(
        original.cancellation_recovery.val,
        message,
      )
    None => message
  }
}

///|
// Closed response projection only; the reference is retained by the actual
// command before its cancellation transaction, never inferred here.
fn local_cancellation_recovery_failure(
  reference : String?,
  message : String,
) -> String {
  match reference {
    Some(original) =>
      local_cancellation_unknown(original) + " reason=" + message
    None => message
  }
}

///|
// Keep only immutable public correlation DATA in the existing initial-control
// owner before the cancellation transaction. Its original Read and every
// Store/DB receiver remain with their existing actual cleanup owners.
fn LocalCommandPreparationOriginal::retain_cancellation_recovery(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  reference : String,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.journal_read_open &&
    self.cancellation_recovery.val is None &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    return Err(CommandUnavailable)
  }
  match capture.suspend_original_read_for_preparation() {
    Err(issue) => return Err(CommandAdoption(issue))
    Ok(_) => ()
  }
  // The SAME bounded wire is borrowed while that Read remains retained. Only
  // its exact UTF-16 DATA is copied in the actual initial control context.
  self.cancellation_recovery.val = Some(command_control_copy_text(reference))
  capture
  .resume_original_read_after_preparation()
  .map_err(issue => CommandAdoption(issue))
}

///|
// Read only a retained typed refusal. Every returned label is complete/static:
// no error payload, Source/path, amount or opaque original is formatted. The
// generic legacy code/prefix remains when no precise closed cause is retained.
fn local_file_publication_failure_message(
  issue : @local_host.NativeClientSourceWorkIssue?,
) -> String {
  match issue {
    Some(Configuration) =>
      "LocalSourcePublicationEvidenceUnavailable:configuration"
    Some(OriginalRunNotCurrent) =>
      "LocalSourcePublicationEvidenceUnavailable:current"
    Some(NeedsOriginalReconciliation) =>
      "LocalSourcePublicationEvidenceUnavailable:reconciliation"
    Some(OriginalOperation(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:operation"
    Some(Journal(_)) => "LocalSourcePublicationEvidenceUnavailable:journal"
    Some(RelationFile(_)) => "LocalSourcePublicationEvidenceUnavailable:capture"
    Some(CaptureIdentity(Unavailable)) =>
      "LocalSourcePublicationEvidenceUnavailable:identity-unavailable"
    Some(CaptureIdentity(DependencyBodyLimit)) =>
      "LocalSourcePublicationEvidenceUnavailable:identity-body-limit"
    Some(CaptureIdentity(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:identity"
    Some(InputLogical(ForeignPrepared)) =>
      "LocalSourcePublicationEvidenceUnavailable:logical-foreign-prepared"
    Some(InputLogical(ForeignIdentity)) =>
      "LocalSourcePublicationEvidenceUnavailable:logical-foreign-identity"
    Some(InputLogical(ForeignRequirement)) =>
      "LocalSourcePublicationEvidenceUnavailable:logical-foreign-requirement"
    Some(InputLogical(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:logical-evidence"
    Some(SourceEvidence(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:source-evidence"
    Some(InstalledRun(Resource(Resource(RetentionLimit)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-retention"
    Some(InstalledRun(Resource(Resource(ExecutionLimit)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-execution"
    Some(InstalledRun(Resource(Resource(InvalidLimits)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-invalid-limits"
    Some(InstalledRun(Resource(Resource(ForeignOwner)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-foreign-owner"
    Some(InstalledRun(Resource(Resource(ClosedReservation)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-closed-reservation"
    Some(InstalledRun(Resource(Resource(InvalidCharge)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-invalid-charge"
    Some(InstalledRun(Resource(Resource(ChildFundingUnavailable)))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-funding-unavailable"
    Some(InstalledRun(Resource(_))) =>
      "LocalSourcePublicationEvidenceUnavailable:body-original"
    Some(InstalledRun(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:installed-run"
    Some(Preparation(ForeignOriginal)) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-foreign-original"
    Some(Preparation(WrongPhase)) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-wrong-phase"
    Some(
      Preparation(
        PublicationInvocation(RunEvidenceReferenceMismatch("task_run")),
      ),
    ) => "LocalSourcePublicationEvidenceUnavailable:preparation-task-run"
    Some(
      Preparation(
        PublicationInvocation(RunEvidenceReferenceMismatch("source_coverage")),
      ),
    ) => "LocalSourcePublicationEvidenceUnavailable:preparation-source-coverage"
    Some(
      Preparation(
        PublicationInvocation(RunEvidenceReferenceMismatch("source_task")),
      ),
    ) => "LocalSourcePublicationEvidenceUnavailable:preparation-source-task"
    Some(
      Preparation(
        PublicationInvocation(RunEvidenceReferenceMismatch("source_policy")),
      ),
    ) => "LocalSourcePublicationEvidenceUnavailable:preparation-source-policy"
    Some(
      Preparation(
        PublicationInvocation(RunEvidenceReferenceMismatch("source_evidence")),
      ),
    ) => "LocalSourcePublicationEvidenceUnavailable:preparation-source-evidence"
    Some(
      Preparation(
        PublicationInvocation(
          RunEvidenceReferenceMismatch("publication_data_policy"),
        ),
      ),
    ) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-publication-data-policy"
    Some(Preparation(PublicationInvocation(RunEvidenceReferenceMismatch(_)))) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-reference"
    Some(Preparation(PublicationInvocation(RunEvidenceInvalidLimits))) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-limits"
    Some(Preparation(PublicationInvocation(RunEvidenceInvalidWire))) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-wire"
    Some(Preparation(PublicationInvocation(_))) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation-invocation"
    Some(Preparation(_)) =>
      "LocalSourcePublicationEvidenceUnavailable:preparation"
    _ => "LocalSourcePublicationEvidenceUnavailable"
  }
}

///|
// The failed Work already owns this exact typed primary and cleanup. Use
// the shared public response diagnostic, otherwise keep the stage label.
fn local_file_open_failure_message(
  issue : @local_host.NativeClientSourceWorkIssue,
) -> String {
  if issue.response_diagnostic() is Some((code, message)) {
    return code + ": " + message
  }
  match issue {
    Configuration => "LocalOriginalSourceWorkUnavailable:configuration"
    OriginalRunNotCurrent => "LocalOriginalSourceWorkUnavailable:current"
    NeedsOriginalReconciliation =>
      "LocalOriginalSourceWorkUnavailable:reconciliation"
    AuthorizationDenied => "LocalOriginalSourceWorkUnavailable:authorization"
    FileWorkSourceBinding => "LocalOriginalSourceWorkUnavailable:source-binding"
    WholeModelProducerExport(_) =>
      "LocalOriginalSourceWorkUnavailable:producer-export"
    WholeModelOutcomeExport(_) =>
      "LocalOriginalSourceWorkUnavailable:model-outcome-export"
    ModelContent(_) => "LocalOriginalSourceWorkUnavailable:model-content"
    FileWorkControlQuote => "LocalOriginalSourceWorkUnavailable:control-quote"
    FileWorkEntry(_) => "LocalOriginalSourceWorkUnavailable:entry"
    FileWorkPreparedCapacity(_) =>
      "LocalOriginalSourceWorkUnavailable:prepared-capacity"
    InstalledRead(ForeignOriginal) =>
      "LocalOriginalSourceWorkUnavailable:read-foreign-original"
    InstalledRead(AlreadyBound) =>
      "LocalOriginalSourceWorkUnavailable:read-already-bound"
    InstalledRead(AlreadyStarted) =>
      "LocalOriginalSourceWorkUnavailable:read-already-started"
    InstalledRead(Unbound) => "LocalOriginalSourceWorkUnavailable:read-unbound"
    InstalledRead(Retired) => "LocalOriginalSourceWorkUnavailable:read-retired"
    InstalledRead(CleanupPending) =>
      "LocalOriginalSourceWorkUnavailable:read-cleanup-pending"
    InstalledRead(_) => "LocalOriginalSourceWorkUnavailable:read"
    InstalledCapture(_) => "LocalOriginalSourceWorkUnavailable:capture-host"
    LocalExecution(ModelApprovalPending(_)) =>
      "LocalOriginalSourceWorkUnavailable:model-approval-pending"
    LocalExecution(InvalidLimits) =>
      "LocalOriginalSourceWorkUnavailable:compute-invalid-limits"
    LocalExecution(Fenced) =>
      "LocalOriginalSourceWorkUnavailable:compute-fenced"
    LocalExecution(UnsupportedGraph) =>
      "LocalOriginalSourceWorkUnavailable:compute-unsupported-graph"
    LocalExecution(MissingLocalModule) =>
      "LocalOriginalSourceWorkUnavailable:compute-missing-module"
    LocalExecution(Driver(original)) =>
      local_file_driver_failure_message(original)
    LocalExecution(Estimate(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-estimate"
    LocalExecution(FinalizationLimit) =>
      "LocalOriginalSourceWorkUnavailable:compute-finalization-limit"
    LocalExecution(MissingOutput) =>
      "LocalOriginalSourceWorkUnavailable:compute-missing-output"
    RelationFile(InvalidInput) =>
      "LocalOriginalSourceWorkUnavailable:source-invalid-input"
    RelationFile(Unavailable) =>
      "LocalOriginalSourceWorkUnavailable:source-unavailable"
    RelationFile(ForeignOriginal) =>
      "LocalOriginalSourceWorkUnavailable:source-foreign-original"
    RelationFile(Capacity) =>
      "LocalOriginalSourceWorkUnavailable:source-capacity"
    RelationFile(FileLimit) =>
      "LocalOriginalSourceWorkUnavailable:source-file-limit"
    RelationFile(Filesystem(_)) =>
      @local_host.native_local_file_filesystem_refusal()
    RelationFile(Execution(_)) =>
      "LocalOriginalSourceWorkUnavailable:source-execution"
    RelationFile(Resource(RetentionLimit)) =>
      "LocalOriginalSourceWorkUnavailable:source-retention"
    RelationFile(Resource(ExecutionLimit)) =>
      "LocalOriginalSourceWorkUnavailable:source-execution-limit"
    RelationFile(Resource(InvalidLimits)) =>
      "LocalOriginalSourceWorkUnavailable:source-invalid-limits"
    RelationFile(Resource(_)) =>
      "LocalOriginalSourceWorkUnavailable:source-resource"
    RelationFile(Row(_)) => "LocalOriginalSourceWorkUnavailable:source-row"
    RelationFile(Document(_)) =>
      "LocalOriginalSourceWorkUnavailable:source-document"
    RelationFile(Mapping(_)) =>
      "LocalOriginalSourceWorkUnavailable:source-mapping"
    RelationFile(ManagedRead(_)) =>
      "LocalOriginalSourceWorkUnavailable:source-managed-read"
    RelationFile(_) => "LocalOriginalSourceWorkUnavailable:source"
    InstalledRun(Resource(Resource(RetentionLimit))) =>
      "LocalOriginalSourceWorkUnavailable:run-retention"
    InstalledRun(Resource(Resource(ExecutionLimit))) =>
      "LocalOriginalSourceWorkUnavailable:run-execution"
    InstalledRun(Resource(Resource(InvalidLimits))) =>
      "LocalOriginalSourceWorkUnavailable:run-invalid-limits"
    InstalledRun(Resource(Resource(ChildFundingUnavailable))) =>
      "LocalOriginalSourceWorkUnavailable:run-funding-unavailable"
    InstalledRun(Resource(_)) =>
      "LocalOriginalSourceWorkUnavailable:run-original"
    InstalledRun(_) => "LocalOriginalSourceWorkUnavailable:run"
    OriginalOperation(_) =>
      "LocalOriginalSourceWorkUnavailable:original-operation"
    Journal(_) => "LocalOriginalSourceWorkUnavailable:journal"
    CaptureIdentity(_) => "LocalOriginalSourceWorkUnavailable:capture-identity"
    InputLogical(_) => "LocalOriginalSourceWorkUnavailable:logical"
    Normalization(_) => "LocalOriginalSourceWorkUnavailable:normalization"
    _ => "LocalOriginalSourceWorkUnavailable"
  }
}

///|
// Preserve the driver's existing typed branch while borrowing its original
// cause. Static full labels only: no quantities, operation indices, Error
// contents, Source identities or provider strings are copied or formatted.
fn local_file_driver_failure_message(
  issue : @local_driver.LocalDispatchIssue,
) -> String {
  match issue {
    Configuration(original) =>
      local_file_fixed_compute_failure_message(original)
    Preparation(Candidate(original)) =>
      local_file_fixed_compute_failure_message(original)
    Preparation(Execution(original)) =>
      local_file_fixed_compute_failure_message(original)
    Preparation(NotSelected) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-preparation-not-selected"
    Preparation(Capacity) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-preparation-capacity"
    Preparation(Materializing(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-preparation-materializing"
    Dispatch(_) => "LocalOriginalSourceWorkUnavailable:compute-driver-dispatch"
    Execution(Compute(original)) =>
      local_file_fixed_compute_failure_message(original)
    Execution(Physical(original)) =>
      local_file_driver_capacity_failure_message(original)
    Execution(UnsupportedGraph) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-unsupported-graph"
    Execution(ForeignCapture) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-foreign-capture"
    Execution(NotReady) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-not-ready"
    Execution(Stopped) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-stopped"
    Execution(ForeignCandidate) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-foreign-candidate"
    Execution(PreviewWorkLimit) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-preview-work"
    Execution(MissingOutput) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-missing-output"
    Execution(Capture(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-capture"
    Execution(Binding(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-binding"
    Execution(Read(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-read"
    Execution(Implementation(_)) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-implementation-unclassified"
    Execution(ActivationNotAuthorized) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-execution-not-authorized"
    Search(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-search-unclassified"
    ManagedValues(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-managed-values-unclassified"
    ManagedCopy(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-managed-copy-unclassified"
    ManagedRetention(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-managed-retention-unclassified"
    ManagedCompletion(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-managed-completion-unclassified"
    IdentityExport(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-identity-export-unclassified"
    CarrierSnapshot(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-carrier-snapshot-unclassified"
    ControlWorkLimit(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-control-work"
    LogicalWorkLimit(_, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-logical-work"
    CaptureWorkRefusal(step, limit, remaining, _) =>
      local_file_sequence_failure_message(
        Capture(step, CaptureWorkRefusal(limit, remaining)),
      )
    ExecutionCapacityRefusal(original, _, _, _) =>
      local_file_driver_capacity_failure_message(original)
  }
}

///|
// These same typed FixedCompute leaves can arrive through configuration,
// module preparation or Compute execution. Their outer primary stays retained;
// no wrapper or diagnostic parser is constructed to classify the leaf.
fn local_file_fixed_compute_failure_message(
  issue : @compute_sdk.FixedComputeIssue,
) -> String {
  match issue {
    UnsupportedInputShape =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-input-shape"
    InputUnavailable =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-input-unavailable"
    ForeignPreparation =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-foreign-preparation"
    ForeignRequest(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-foreign-request"
    ForeignCapability(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-foreign-capability"
    CapabilityClosed =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-capability-closed"
    ComputeUnsupported =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-unsupported-compute"
    NotSelected =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-not-selected"
    InvalidLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-invalid-limits"
    CapacityContract =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-capacity-contract"
    CommonInputRows =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-input-rows"
    SerializationRowLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-serialization-row-limit"
    SerializationByteLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-serialization-byte-limit"
    ModelItemLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-item-limit"
    ModelRetentionLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-retention-limit"
    ModelExecutionLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-execution-limit"
    ModelAdditionalRequestRefused =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-additional-request-refused"
    ComputeAuthorizationDenied =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-authorization-denied"
    ModelInputEgressRejected(UnknownDataClassification) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-input-provenance-unknown"
    ModelInputEgressRejected(DataPolicyDenied) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-model-input-egress-denied"
    CommonFragmentUnsupported =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-unsupported-fragment"
    LogicalIdentityUnsupported =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-logical-identity"
    PlanningLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-planning-limit"
    NegativeQuantity =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-negative-quantity"
    ControlWorkLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-fixed-control-work"
    GraphPropertyConflict =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-property-conflict"
    GraphEndpointConflict =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-endpoint-conflict"
    GraphDeltaRejected(Malformed) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-delta-malformed"
    GraphDeltaRejected(WrongBase) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-delta-wrong-base"
    GraphDeltaRejected(BeforeMismatch) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-delta-before-mismatch"
    GraphDeltaRejected(WrongTarget) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-delta-wrong-target"
    GraphNumericPropertyInput =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-numeric-property-input"
    GraphSubgraphSelectionRejected =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-subgraph-selection-rejected"
    GraphDuplicateNodeKey =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-duplicate-node-key"
    GraphDuplicateEdgeKey =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-duplicate-edge-key"
    GraphWorkLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-work-limit"
    GraphWorkspaceLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-workspace-limit"
    GraphOutputLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-graph-output-limit"
    Execution(original) => local_file_sequence_failure_message(original)
    Cost(original) => local_file_cost_failure_message(original)
    Guard(original) => local_file_guard_failure_message(original)
  }
}

///|
fn local_file_driver_capacity_failure_message(
  issue : @initial_resources.LedgerIssue,
) -> String {
  match issue {
    RetentionLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-retention"
    ExecutionLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-execution"
    InvalidLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-invalid-limits"
    PlanningLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-planning"
    AttemptLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-attempt"
    HoldingLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-holding"
    TransferLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-transfer"
    ForeignOwner =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-foreign-owner"
    ClosedReservation =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-closed-reservation"
    ClosedHolding =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-closed-holding"
    InvalidCharge =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-invalid-charge"
    IdentityOverflow =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-identity-overflow"
    TokenLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-token"
    CostLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-cost"
    DurationLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-duration"
    ResourceParked =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-parked"
    ChildFundingUnavailable =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-capacity-child-funding"
  }
}

///|
fn local_file_cost_failure_message(issue : @cost.CostIssue) -> String {
  match issue {
    InvalidLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-invalid-limit"
    PlanningLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-planning-limit"
    EmptyCoverage(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-empty-coverage"
    InvalidSlot(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-invalid-slot"
    DuplicateSlot(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-duplicate-slot"
    NegativeDuration(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-negative-duration"
    DurationOverflow =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-duration-overflow"
    InvalidPreference =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-cost-invalid-preference"
  }
}

///|
fn local_file_guard_failure_message(
  issue : @execution.FixedInputGuardIssue,
) -> String {
  match issue {
    InvalidLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-invalid-limits"
    ForeignInput =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-foreign-input"
    MeasurementWork =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-measurement-work"
    Measurement(_, _, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-measurement-unclassified"
    ValueBytes(_, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-value-bytes"
    InvalidLayout =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-invalid-layout"
    InputRows =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-input-rows"
    OutputRows =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-output-rows"
    MissingOutput =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-missing-output"
    InputRepresentationRequired(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-guard-representation-required"
    Execution(original) => local_file_sequence_failure_message(original)
  }
}

///|
fn local_file_sequence_failure_message(
  issue : @execution.SequenceRunIssue,
) -> String {
  match issue {
    InvalidLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-invalid-limits"
    InputOwnership =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-ownership"
    InputSet =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-set"
    InputExecutionEvidencePending(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-evidence-pending"
    InputRepresentationRequired(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-representation-required"
    InputLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-limit"
    InputKey(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-key-unclassified"
    InputScore(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-input-score-unclassified"
    Wiring(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-wiring-unclassified"
    Capture(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-capture-unclassified"
    Store(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-store-unclassified"
    OrderedContext(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-ordered-context-unclassified"
    FragmentContext(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-fragment-context-unclassified"
    MissingFragmentContext(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-fragment-context-missing"
    MixedExecutionConfiguration =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-mixed-configuration"
    UnsupportedRowComparison(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-sequence-row-comparison-unsupported"
    Rows(_, original) => local_file_row_failure_message(original)
  }
}

///|
fn local_file_row_failure_message(issue : @execution.RowIssue) -> String {
  match issue {
    OwnerMismatch =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-owner-mismatch"
    InputMismatch =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-input-mismatch"
    InvalidRows =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-invalid-rows"
    InvalidRowLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-invalid-limits"
    MissingOrderedResourceContext =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-ordered-context-missing"
    RowLimit | LogicalRows(_) | JoinInputRowsLimit(..) =>
      if @execution.row_failure_is_row_limit(issue) {
        @local_host.native_local_compute_row_limit_diagnostic().0
      } else {
        "LocalOriginalSourceWorkUnavailable:compute-driver-row-logical-budget-unclassified"
      }
    AggregateArrayItemsLimit(..) => "ACTQL_E_EXECUTION_LIMIT"
    Evaluation(_, _, original) =>
      local_file_evaluation_kind_failure_message(original.kind)
    Comparison(original) | Aggregation(original) =>
      local_file_scalar_failure_message(original)
    Signed64SumOutOfRange => @execution.signed64_sum_overflow_diagnostic().0
    DedupeTopTie(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-dedupe-top-tie"
    DedupeIdentityCollision =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-dedupe-collision"
    AssertionPredicate(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-assertion-predicate"
    AssertionNullKey(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-assertion-null-key"
    AssertionDuplicate(_, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-assertion-duplicate"
    JoinNullKey(_, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-join-null-key"
    JoinDuplicateKey(_, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-join-duplicate-key"
    AsOfTopTie(_, _, _) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-asof-top-tie"
    WindowTime(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-window-time"
    WindowArithmetic(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-window-arithmetic"
    AnalyticEnvelope(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-analytic-envelope-unclassified"
    NestItemLimitRequired =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-nest-limit-required"
    NestItemLimit(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-nest-item-limit"
    NestEnvelope(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-nest-envelope-unclassified"
    TemporalPrecisionUnavailable =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-row-temporal-precision"
  }
}

///|
// EvalIssue exposes this existing readonly kind; its expression stays private
// to the retained original. No diagnostic object or expression copy is needed.
fn local_file_evaluation_kind_failure_message(
  kind : @execution.EvalIssueKind,
) -> String {
  match kind {
    InvalidControlLimits =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-invalid-control-limits"
    ControlLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-control-limit"
    WorkspaceLimit =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-workspace-limit"
    MissingValue =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-missing-value"
    Scalar(original) => local_file_scalar_failure_message(original)
    LogicalEntry(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-logical-entry-unclassified"
    LogicalValue(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-logical-value-unclassified"
    QueryEvaluationTimeUnavailable =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-query-time-unavailable"
    TextBounds(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-text-bounds-unclassified"
    NumberConversion(_) =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-number-conversion-unclassified"
    TimestampCanonicalRequired =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-evaluation-timestamp-canonical-required"
  }
}

///|
// Evaluation, comparison and aggregation retain their original outer primary;
// these three closed scalar leaves contain no diagnostic values or expressions.
fn local_file_scalar_failure_message(issue : @execution.ScalarIssue) -> String {
  match issue {
    InvalidOperand =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-invalid-operand"
    ArithmeticFailure =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-arithmetic-failure"
    ComparisonDomainNotImplemented =>
      "LocalOriginalSourceWorkUnavailable:compute-driver-scalar-comparison-domain-unimplemented"
  }
}
