///|
// Current-authorized observation metadata only. No raw body, credential,
// issuer configuration or protected request is copied into CLI stdout.
priv struct LocalPreparationRawMetadata {
  use_cid : String
  outcome : String
  use_status : Int?
  raw_use_cid : String
  raw_status : Int
  body_bytes : Int
  body_digest : String
}

///|
fn local_preparation_raw_metadata(
  operation_cid : String,
  use_id : String,
  recovered : @raw_resource.NativeLocalPreparationRawRecovery,
) -> String raise ClientStop {
  local_preparation_raw_metadata_record(operation_cid, use_id, {
    use_cid: recovered.original_use.use_cid,
    outcome: recovered.original_use.outcome,
    use_status: recovered.original_use.status,
    raw_use_cid: recovered.observation.use_cid,
    raw_status: recovered.observation.status,
    body_bytes: recovered.observation.body.length(),
    body_digest: recovered.observation.body_digest,
  })
}

///|
fn local_preparation_raw_metadata_record(
  operation_cid : String,
  use_id : String,
  metadata : LocalPreparationRawMetadata,
) -> String raise ClientStop {
  if metadata.use_cid != metadata.raw_use_cid {
    stop("LocalPreparationRawUseMismatch")
  }
  encode_request_json(
    Json::object(
      Map([
        ("kind", Json::string("local_preparation_raw_lookup")),
        ("operationCid", Json::string(operation_cid)),
        ("useId", Json::string(use_id)),
        ("useCid", Json::string(metadata.use_cid)),
        ("originalUseOutcome", Json::string(metadata.outcome)),
        (
          "originalUseStatus",
          metadata.use_status
          .map(value => Json::number(value.to_double()))
          .unwrap_or(Json::null()),
        ),
        (
          "rawResponse",
          Json::object(
            Map([
              ("status", Json::number(metadata.raw_status.to_double())),
              ("bodyBytes", Json::number(metadata.body_bytes.to_double())),
              ("bodyDigest", Json::string(metadata.body_digest)),
            ]),
          ),
        ),
      ]),
    ),
    4096,
  )
}

///|
fn local_preparation_raw_lookup_issue(
  issue : @local_host.NativeLocalPreparationRawReadIssue,
) -> String {
  match issue {
    UnavailableOriginalGrant => "LocalPreparationRawOriginalGrantUnavailable"
    UnavailableOriginalTarget => "LocalPreparationRawOriginalTargetUnavailable"
    Preparation(AuthorizationDenied) =>
      "LocalPreparationRawReadAuthorizationDenied"
    Preparation(ForeignInstallation) => "LocalPreparationRawReferenceMismatch"
    Preparation(Adoption(issue)) => local_host_issue(issue)
    Journal(ChangedIntent | ForeignRun) =>
      "LocalPreparationRawReferenceMismatch"
    Journal(issue) if issue.requires_transaction_reconciliation() =>
      "LocalPreparationRawLookupUnknown"
    Journal(CustodyLost) => "LocalPreparationRawCustodyLost"
    Resource(AccessDenied) => "LocalPreparationRawReadAuthorizationDenied"
    Resource(Credential(_)) => "LocalPreparationRawOriginalUseUnavailable"
    Resource(RawObservation(_)) => "LocalPreparationRawObservationUnavailable"
    _ => "LocalPreparationRawLookupUnavailable"
  }
}

///|
// Join only the submitted original Run and its immutable grant/use. The
// existing reader has no send capability; an unavailable record never causes
// another GET, grant issue, ordinal, Source acquisition or Run preparation.
priv struct LocalCommandPreparationRawReturn {
  reader : @local_host.NativeLocalPreparationRawReader
  use_id : String
}

///|
fn local_preparation_raw_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  input_root : String,
  child : @argparse.Matches,
  prepared? : (
    LocalCommandPreparationOriginal,
    LocalCommandConfiguration,
    @local_host.NativeLocalJournalCapture,
    Ref[LocalCommandPreparationRawReturn?],
  )? = None,
) -> String raise ClientStop {
  let capture = prepared.map(value => value.2)
  let scope = local_host_result(
    host.authority_scope_cid(
      settings.principal,
      settings.connection,
      crypto,
      capture~,
    ),
  )
  let current = () => {
    match capture {
      Some(original) =>
        original.authorize_preparation_grant_observation_in_original_read(
          settings.principal,
          settings.connection,
          scope,
        )
        is Ok(true)
      None => local_run_operation_allowed(host, settings, crypto, scope, "read")
    }
  }
  if !current() {
    stop("LocalPreparationRawReadAuthorizationDenied")
  }
  let use_id = required(child, "use-id")
  if use_id.is_empty() || use_id.length() > 256 {
    stop("InvalidLocalPreparationUseId")
  }
  let reference = @local_host.admit_native_local_preparation_grant_reference(
    crypto,
    required(child, "operation-cid"),
    @utf8.encode(
      text_file(input_root, required(child, "grant-ref-file"), 49152L),
    ),
  ).unwrap_or_else(() => stop("InvalidLocalPreparationGrantReference"))
  let selected = local_original_run_selection(
    host,
    input_root,
    child,
    scope,
    current,
    capture~,
    selected_settings=Some(settings),
  )
  if !reference.matches_original_request(selected.request) {
    stop("LocalPreparationRawReferenceMismatch")
  }
  if !current() {
    stop("LocalPreparationRawReadAuthorizationDenied")
  }
  let original_authorization = match capture {
    Some(original) =>
      original.authorize_preparation_raw_reference_in_original_read(
        settings.principal,
        settings.connection,
        reference,
      )
    None =>
      host.authorize_preparation_raw_reference(
        crypto,
        settings.principal,
        settings.connection,
        reference,
      )
  }
  match original_authorization {
    Ok(_) => ()
    Err(issue) => stop(local_preparation_raw_lookup_issue(issue))
  }
  let store = match prepared {
    Some((owner, configuration, original, _)) =>
      owner.open_captured_reference_store(
        host,
        original,
        configuration,
        sqlite,
        selected.namespace_id,
      )
    None =>
      local_original_result_store(host, settings, sqlite, selected.namespace_id)
  }
  let (reply, reader) = {
    errdefer (if capture is None && !(store.close() is Ok(true)) {
      stop("LocalPreparationRawStoreCleanupPending")
    })
    let restored = match capture {
      Some(original) =>
        original.restore_preparation_raw_reader_in_original_read(
          settings.principal,
          settings.connection,
          reference,
          store,
          selected.namespace_id,
        )
      None =>
        host.restore_preparation_raw_reader(
          crypto,
          settings.principal,
          settings.connection,
          reference,
          store,
          selected.namespace_id,
        )
    }
    let reader = match restored {
      Ok(value) => value
      Err(issue) => stop(local_preparation_raw_lookup_issue(issue))
    }
    let observation = match reader.lookup(use_id) {
      Ok(value) => value
      Err(issue) => stop(local_preparation_raw_lookup_issue(issue))
    }
    let result = local_preparation_raw_metadata(
      reference.operation_cid(),
      use_id,
      observation,
    )
    if !current() {
      stop("LocalPreparationRawReadAuthorizationDenied")
    }
    (result, reader)
  }
  if prepared is Some((_, _, _, pending)) {
    pending.val = Some({ reader, use_id, })
    return reply
  }
  if !(store.close() is Ok(true)) {
    stop("LocalPreparationRawStoreCleanupPending")
  }
  match reader.authorize_return(use_id) {
    Ok(_) => ()
    Err(issue) => stop(local_preparation_raw_lookup_issue(issue))
  }
  reply
}

///|
// Keep the candidate nonpublic until the original returned Read, actual
// Publication close and the original credential's metadata-return check.
fn LocalCommandPreparationOriginal::finish_preparation_raw_return(
  self : LocalCommandPreparationOriginal,
  original : LocalCommandPreparationRawReturn,
) -> Unit raise ClientStop {
  guard !self.journal_read_open &&
    !self.phase_open &&
    self.journal is Some(capture) &&
    self.run_observation is Some(observation) &&
    observation.store is Some(_) &&
    self.reply_outcome is Some(Ok(_)) else {
    stop("LocalPreparationRawStoreCleanupPending")
  }
  if self.close_run_observation(require_first_store_close=true) is Err(issue) {
    self.retain_primary(issue)
    stop("LocalPreparationRawStoreCleanupPending")
  }
  let authorized = capture.with_original_read(_ => {
    self.journal_read_open = true
    let checked = original.reader.authorize_return(original.use_id)
    self.journal_read_open = false
    checked
  })
  match authorized {
    Ok(Ok(_)) => ()
    Ok(Err(issue)) => stop(local_preparation_raw_lookup_issue(issue))
    Err(issue) => command_preparation_result(Err(CommandAdoption(issue)))
  }
}
