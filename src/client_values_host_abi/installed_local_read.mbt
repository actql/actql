///|
priv struct InstalledLocalRunRef {
  namespace_id : String
  scope : String
  definition_cid : String
}

///|
fn installed_local_run_ref(request : Json) -> InstalledLocalRunRef? {
  guard request is Object(body) &&
    body.get("ref") is Some(Object(fields)) &&
    fields.get("namespaceId") is Some(String(namespace_id)) &&
    fields.get("authorityScopeCid") is Some(String(scope)) &&
    fields.get("runDefinitionCid") is Some(String(definition_cid)) else {
    return None
  }
  Some({ namespace_id, scope, definition_cid, })
}

///|
fn installed_local_adopted_run_policy(
  journal : @installed_host.NativeLocalJournalCapture,
) -> Result[
  (
    @installed_host.NativeLocalRunPolicyBinding,
    @client.ClientLocalRunInstallationData,
  ),
  InstalledLocalRuntimeIssue,
] {
  journal
  .bind_adopted_sdk_run_policy_in_original_read()
  .map_err(issue => Adoption(issue))
  .bind(policy => {
    guard policy.sdk_publication_store() is Some(installation) else {
      return Err(Adoption(CustodyLost))
    }
    Ok((policy, installation))
  })
}

///|
fn installed_local_adopted_run(
  journal : @installed_host.NativeLocalJournalCapture,
  reference : InstalledLocalRunRef,
) -> Result[
  (
    @installed_host.NativeLocalRunPolicyBinding,
    @client.ClientLocalRunInstallationData,
    @installed_host.NativeClientOriginalRunSelection,
    Int64,
  ),
  InstalledLocalRuntimeIssue,
] {
  installed_local_adopted_run_policy(journal).bind(selected => {
    let (policy, installation) = selected
    journal
    .lookup_retained_sdk_run_in_original_read(
      policy,
      reference.namespace_id,
      reference.scope,
      reference.definition_cid,
    )
    .map(value => (policy, installation, value.0, value.1))
    .map_err(issue => Adoption(issue))
  })
}

///|
#export_name("clientInstalledLocalAttach")
pub fn client_installed_local_attach(
  lease : InstalledLocalSdkLease,
  wire : String,
) -> Result[String, InstalledLocalRuntimeIssue] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) else {
    return Err(Adoption(InvalidInput))
  }
  journal
  .with_original_read(_ => {
    installed_local_adopted_run(journal, run_ref).map(result => {
      let (_, _, _, revision) = result
      installed_local_attach_reply(run_ref, revision)
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
}

///|
#export_name("clientInstalledConfiguredHttpsAttach")
pub fn client_installed_configured_https_attach(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account_wire : Bytes,
  wire : String,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.configured_https_scope is Some(_) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) else {
    return Err(Adoption(InvalidInput))
  }
  journal
  .with_original_read(_ => {
    select_configured_https_saved_run(
      journal, authenticated_principal, current_account_wire, run_ref,
    ).map(value => installed_local_attach_reply(run_ref, value.2))
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Adoption(issue)))
}

///|
fn select_configured_https_saved_run(
  journal : @installed_host.NativeLocalJournalCapture,
  principal : String,
  account : Bytes,
  run_ref : InstalledLocalRunRef,
) -> Result[
  (
    @installed_host.NativeLocalPolicyAuthority,
    @installed_host.NativeClientOriginalRunSelection,
    Int64,
  ),
  @installed_host.NativeLocalAdoptionIssue,
] {
  let authority = match
    journal.admit_configured_https_run_read_in_original_read(principal, account) {
    Ok(value) => value
    Err(@installed_host.RunReadScope(issue)) => return Err(issue)
    Err(@installed_host.RunReadUnavailable | @installed_host.RunReadDenied) =>
      return Err(Journal(AuthorizationDenied))
  }
  journal
  .lookup_configured_https_run_in_original_read(
    authority,
    run_ref.namespace_id,
    run_ref.scope,
    run_ref.definition_cid,
  )
  .map(value => (authority, value.0, value.1))
}

///|
fn installed_local_attach_reply(
  run_ref : InstalledLocalRunRef,
  revision : Int64,
) -> String {
  let admission : Json = {
    "ref": {
      "namespaceId": run_ref.namespace_id,
      "authorityScopeCid": run_ref.scope,
      "runDefinitionCid": run_ref.definition_cid,
    },
    "durability": "durable",
    "revision": revision.to_double(),
  }
  admission.stringify()
}

///|
priv struct InstalledLocalSavedRead {
  connection : @host.ClientLocalConnectionLease?
  publication_store : InstalledLocalStoreAccess
  mut running : Bool
  mut terminal : (async () -> Bool)?
}

///|
pub(all) enum InstalledLocalSavedReadIssue {
  ReadPending
  Storage(@installed_host.NativeLocalAdoptionIssue)
  Binding(@installed_host.NativeLocalReadBindingIssue)
  Native(@installed_host.NativeSavedResultCause)
  Result(@host.ClientSavedResultReadIssue[InstalledLocalSavedReadIssue])
  Sink
  Clock
}

///|
priv struct InstalledLocalSavedReadSelection {
  original : @installed_host.NativeClientOriginalRunSelection
  binding : @installed_host.NativeLocalReadPolicyBinding
  store : @local_store.Store
  namespace_id : String
  request : @host.ClientSavedResultReadRequest
  row_bytes : Int32
}

///|
fn InstalledLocalRuntime::prepare_saved_read(
  self : Self,
  read : InstalledLocalSavedRead,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  input : Json,
  now : Double,
  lookup~ : Bool = false,
  format~ : String = "jsonl",
) -> Result[InstalledLocalSavedReadSelection, InstalledLocalRuntimeIssue] {
  journal
  .with_original_read(_ => {
    self.prepare_saved_read_in_original(
      read,
      journal,
      runtime,
      input,
      now,
      lookup~,
      format~,
    )
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
}

///|
fn InstalledLocalRuntime::prepare_saved_read_in_original(
  self : Self,
  read : InstalledLocalSavedRead,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  input : Json,
  now : Double,
  lookup~ : Bool = false,
  format~ : String = "jsonl",
  https_subject~ : (String, Bytes)? = None,
  https_download~ : Bool = false,
) -> Result[InstalledLocalSavedReadSelection, InstalledLocalRuntimeIssue] {
  guard installed_local_run_ref(input) is Some(run_ref) &&
    input is Object(fields) &&
    fields.get("resultName") is Some(String(name)) &&
    fields.get("attemptId") is Some(String(attempt)) &&
    (lookup || fields.get("format") == Some(Json::string(format))) else {
    return Err(Adoption(InvalidInput))
  }
  let selected = match https_subject {
    None =>
      installed_local_adopted_run(journal, run_ref).map(value => {
        let (policy, installation, original, _) = value
        (policy, installation, original, None)
      })
    Some((principal, account)) =>
      installed_configured_https_result_run(
        journal, principal, account, run_ref, name,
      )
  }
  selected.bind(selected => {
    let (policy, installation, original, https_authority) = selected
    let (principal, _) = policy.subjects()
    let download = if https_download {
      Some(Int64::min(2147483646L, self.request_limits.transfer_bytes))
    } else {
      None
    }
    match
      journal.bind_adopted_sdk_runtime_in_original_read(
        runtime,
        policy,
        https_authority~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Adoption(issue))
    }
    read.publication_store
    .open(runtime, journal, installation, self.root_primitives)
    .map_err(issue => Submission(issue))
    .bind(store => {
      journal
      .bind_requested_original_result_read_in_original_read(
        policy,
        original,
        if lookup && !https_download {
          Some(store)
        } else {
          None
        },
        run_ref.namespace_id,
        name,
        now,
        (r, e) => journal.fund_saved_result_read_metadata(r, e),
        https_authority~,
        https_download=download,
      )
      .map_err(issue => SavedRead(Binding(issue)))
      .bind(binding => {
        binding
        .disclosure_parameters()
        .map_err(issue => SavedRead(Binding(issue)))
        .map(parameters => {
          original,
          binding,
          store,
          namespace_id: run_ref.namespace_id,
          request: {
            principal_id: principal,
            purpose: parameters.purpose,
            result_name: name,
            attempt_id: attempt,
            format,
            chunk_bytes: match download {
              Some(maximum) =>
                Int32::min(
                  maximum.to_int(),
                  @publication.PUBLICATION_STORE_WINDOW_TARGET_BYTES,
                )
              None => 16384
            },
            max_output_bytes: None,
            limits: if https_authority is Some(_) && !https_download {
              { wire_bytes: 1000000, nodes: 100000, depth: 64, }
            } else {
              { wire_bytes: 65536, nodes: 8192, depth: 64, }
            },
          },
          row_bytes: Int64::min(parameters.max_output_bytes, 2147483647L).to_int(),
        })
      })
    })
  })
}

///|
fn installed_configured_https_result_run(
  journal : @installed_host.NativeLocalJournalCapture,
  principal : String,
  account : Bytes,
  reference : InstalledLocalRunRef,
  name : String,
) -> Result[
  (
    @installed_host.NativeLocalRunPolicyBinding,
    @client.ClientLocalRunInstallationData,
    @installed_host.NativeClientOriginalRunSelection,
    @installed_host.NativeLocalPolicyAuthority?,
  ),
  InstalledLocalRuntimeIssue,
] {
  let authority = match
    journal.admit_configured_https_result_read_in_original_read(
      principal, account, name,
    ) {
    Ok(value) => value
    Err(@installed_host.RunReadScope(issue)) => return Err(Adoption(issue))
    Err(@installed_host.RunReadUnavailable | @installed_host.RunReadDenied) =>
      return Err(Adoption(Journal(AuthorizationDenied)))
  }
  journal
  .lookup_configured_https_result_run_in_original_read(
    authority,
    reference.namespace_id,
    reference.scope,
    reference.definition_cid,
  )
  .bind(original => {
    journal
    .bind_configured_https_read_policy_in_original_read(authority)
    .bind(policy => {
      guard policy.sdk_publication_store() is Some(installation) else {
        return Err(CustodyLost)
      }
      Ok((policy, installation, original, Some(authority)))
    })
  })
  .map_err(issue => Adoption(issue))
}

///|
async fn InstalledLocalSavedReadSelection::deliver(
  self : Self,
  capture : @installed_host.NativeLocalJournalCapture,
  read : InstalledLocalSavedRead,
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
  https_account~ : (() -> Bytes?)? = None,
) -> Result[Unit, InstalledLocalRuntimeIssue] noraise {
  let scope_failure = issue => @host.SavedResultStorageFailure(Storage(issue))
  let (journal, material) = @installed_host.bind_native_saved_result_ports(
    self.store,
    self.request,
    self.row_bytes,
    at => {
      capture
      .with_original_read(
        _ => {
          let binding = match https_account {
            None => self.binding
            Some(current) => {
              guard current() is Some(account) else {
                return Err(@host.SavedResultAccessDenied)
              }
              match
                self.binding.renew_configured_https_delivery_in_original_read(
                  account,
                ) {
                Ok(value) => value
                Err(AuthorizationDenied | Journal(AuthorizationDenied)) =>
                  return Err(@host.SavedResultAccessDenied)
                Err(issue) =>
                  return Err(
                    @host.SavedResultStorageFailure(
                      InstalledLocalSavedReadIssue::Binding(issue),
                    ),
                  )
              }
            }
          }
          binding.read_saved_result_in_original_read(
            self.original,
            self.store,
            self.namespace_id,
            self.request,
            at,
            cause => Native(cause),
          ).reply
        },
        resume_result=Some(self.binding),
      )
      .map_err(scope_failure)
      .bind(result => result)
    },
    write => {
      capture
      .with_original_read(_ => write(capture), resume_result=Some(self.binding))
      .map_err(scope_failure)
      .bind(reply => reply.map_err(scope_failure))
    },
    () => Ok(()),
    cause => Native(cause),
    material_nodes=if https_account is Some(_) {
      Some(self.row_bytes)
    } else {
      None
    },
  )
  let sink : @host.ClientSavedResultSink[InstalledLocalSavedReadIssue] = {
    write: bytes => {
      if write_chunk(bytes).wait() {
        Ok(())
      } else {
        Err((Sink, @publication.InvokedOfferFailed(0, None)))
      }
    },
    finish: () => if finish_sink().wait() { Ok(()) } else { Err(Sink) },
  }
  let clock : @host.ClientSavedResultClock[InstalledLocalSavedReadIssue] = {
    read: () => {
      match @values.epoch_milliseconds_timestamp(now().to_int64()) {
        Some(value) => Ok(value)
        None => Err(Clock)
      }
    },
  }
  let initial = @host.client_read_saved_result(
    self.request,
    journal,
    material,
    sink,
    clock,
    cancelled,
  )
  match @host.finish_client_saved_result_read(initial) {
    Ok(_) => Ok(())
    Err(issue) => {
      match issue {
        SavedResultCompletionUnrecorded(_, _, original) =>
          read.terminal = Some(() => original.release())
        SavedResultFailureUnrecorded(_, _, Some(original)) =>
          read.terminal = Some(() => original.release())
        _ => ()
      }
      Err(SavedRead(Result(issue)))
    }
  }
}

///|
fn[T] InstalledLocalRuntime::return_saved_read(
  self : Self,
  read : InstalledLocalSavedRead,
  reply : Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  read.running = false
  if read.terminal is Some(_) {
    return reply
  }
  match read.publication_store.close() {
    Ok(_) => {
      self.saved_read = None
      reply
    }
    Err(issue) => reply.bind(_ => Err(Submission(issue)))
  }
}

///|
// Closing either transport returns the same pending terminal write. Retrying
// this owner never recreates the read, a delivery attempt, or its sink.
async fn InstalledLocalSavedRead::close(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard !self.running else { return Err(SavedRead(ReadPending)) }
  if self.terminal is Some(release) {
    let released = {
      self.running = true
      defer {
        self.running = false
      }
      release()
    }
    guard released else { return Err(SavedRead(ReadPending)) }
    self.terminal = None
  }
  self.publication_store.close().map_err(issue => Submission(issue))
}

///|
async fn InstalledLocalRuntime::close_saved_read(
  self : Self,
  read : InstalledLocalSavedRead,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  let closed = read.close()
  if closed is Ok(_) {
    self.saved_read = None
  }
  closed
}

///|
fn InstalledLocalSdkLease::begin_saved_read(
  self : Self,
  wire : String,
) -> Result[
  (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
    InstalledLocalSavedRead,
    Json,
  ),
  InstalledLocalRuntimeIssue,
] {
  guard self.connection.is_open() else { return Err(SavedRead(ReadPending)) }
  self.original.begin_saved_read(wire, Some(self.connection))
}

///|
fn InstalledLocalRuntime::begin_saved_read(
  self : Self,
  wire : String,
  connection : @host.ClientLocalConnectionLease?,
) -> Result[
  (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
    InstalledLocalSavedRead,
    Json,
  ),
  InstalledLocalRuntimeIssue,
] {
  guard self.journal is Some(journal) &&
    self.runtime is Some(runtime) &&
    self.submission is None &&
    self.saved_read is None else {
    return Err(SavedRead(ReadPending))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  let read : InstalledLocalSavedRead = {
    connection,
    publication_store: local_store_access(),
    running: true,
    terminal: None,
  }
  self.saved_read = Some(read)
  Ok((journal, runtime, read, parsed))
}

///|
#export_name("clientInstalledLocalDeliveryAttempt")
pub fn client_installed_local_delivery_attempt(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(SavedRead(Clock))
  }
  let (journal, runtime, read, parsed) = match lease.begin_saved_read(wire) {
    Ok(scope) => scope
    Err(issue) => return Err(issue)
  }
  let original = lease.original
  let reply = original
    .prepare_saved_read(read, journal, runtime, parsed, now, lookup=true)
    .bind(selected => {
      journal
      .with_original_read(
        _ => selected.lookup_delivery_in_original_read(at),
        resume_result=Some(selected.binding),
      )
      .map_err(issue => Adoption(issue))
      .bind(value => value)
    })
  original.return_saved_read(read, reply)
}

///|
#export_name("clientInstalledConfiguredHttpsDeliveryAttempt")
pub fn client_installed_configured_https_delivery_attempt(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.configured_https_scope is Some(_) else {
    return Err(Adoption(Closed))
  }
  guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(SavedRead(Clock))
  }
  let (journal, runtime, read, parsed) = match
    original.begin_saved_read(wire, None) {
    Ok(scope) => scope
    Err(issue) => return Err(issue)
  }
  let reply = journal
    .with_original_read(_ => {
      guard current_account() is Some(account) else {
        return Err(Adoption(Journal(AuthorizationDenied)))
      }
      original
      .prepare_saved_read_in_original(
        read,
        journal,
        runtime,
        parsed,
        now,
        lookup=true,
        https_subject=Some((authenticated_principal, account)),
        https_download=true,
      )
      .bind(selected => selected.lookup_delivery_in_original_read(at))
    })
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  original.return_saved_read(read, reply)
}

///|
fn InstalledLocalSavedReadSelection::lookup_delivery_in_original_read(
  self : Self,
  at : String,
) -> Result[String, InstalledLocalRuntimeIssue] {
  self.binding
  .lookup_saved_delivery_wire_in_original_read(
    self.original,
    self.store,
    self.namespace_id,
    self.request,
    at,
    cause => InstalledLocalSavedReadIssue::Native(cause),
  )
  .map_err(issue => SavedRead(Result(issue)))
}

///|
#export_name("clientInstalledLocalDescribeResult")
pub fn client_installed_local_describe_result(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, String] {
  guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err("InvalidResultAccessClock")
  }
  let (journal, runtime, read, parsed) = match lease.begin_saved_read(wire) {
    Ok(scope) => scope
    Err(_) => return Err("ResultDescriptionUnavailable")
  }
  lease.original.describe_original_result(
    journal, runtime, read, parsed, now, at,
  )
}

///|
#export_name("clientInstalledConfiguredHttpsDescribeResult")
pub fn client_installed_configured_https_describe_result(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account_wire : Bytes,
  wire : String,
  now : Double,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err("ResultDescriptionUnavailable")
  }
  let (journal, runtime, read, parsed) = match
    original.begin_saved_read(wire, None) {
    Ok(scope) => scope
    Err(_) => return Err("ResultDescriptionUnavailable")
  }
  original.describe_original_result(
    journal,
    runtime,
    read,
    parsed,
    now,
    at,
    https_subject=Some((authenticated_principal, current_account_wire)),
  )
}

///|
fn InstalledLocalRuntime::describe_original_result(
  original : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  read : InstalledLocalSavedRead,
  parsed : Json,
  now : Double,
  at : String,
  https_subject~ : (String, Bytes)? = None,
) -> Result[String, String] {
  let reply = if parsed is Object(fields) &&
    fields.get("format") is Some(String("json" | "jsonl" | "csv" as format)) &&
    fields.get("maxWireBytes") is Some(Number(bytes, ..)) &&
    fields.get("maxNodes") is Some(Number(nodes, ..)) &&
    fields.get("maxDepth") is Some(Number(depth, ..)) &&
    bytes >= 1.0 &&
    bytes <= 1048576.0 &&
    bytes == bytes.to_int().to_double() &&
    nodes >= 1.0 &&
    nodes <= 10000.0 &&
    nodes == nodes.to_int().to_double() &&
    depth >= 1.0 &&
    depth <= 64.0 &&
    depth == depth.to_int().to_double() {
    let describe = (selected : InstalledLocalSavedReadSelection) => {
      selected.binding.describe_saved_result_in_original_read(
        selected.original,
        selected.store,
        selected.namespace_id,
        selected.request,
        at,
        {
          wire_bytes: bytes.to_int(),
          nodes: nodes.to_int(),
          depth: depth.to_int(),
        },
      )
    }
    let classify = (issue : InstalledLocalRuntimeIssue) => {
      match issue {
        Adoption(
          Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
          | CustodyLost,
        )
        | SavedRead(Binding(AuthorizationDenied | Journal(AuthorizationDenied))) =>
          "ResultAccessDenied"
        _ => "ResultDescriptionUnavailable"
      }
    }
    if https_subject is Some(_) {
      // Keep the admitted HTTPS Account in this live original Read through
      // the description and its Manifest grant use.
      journal
      .with_original_read(_ => {
        original
        .prepare_saved_read_in_original(
          read,
          journal,
          runtime,
          parsed,
          now,
          format~,
          https_subject~,
        )
        .map_err(classify)
        .bind(describe)
      })
      .map_err(_ => "ResultDescriptionUnavailable")
      .bind(value => value)
    } else {
      original
      .prepare_saved_read(read, journal, runtime, parsed, now, format~)
      .map_err(classify)
      .bind(selected => {
        journal
        .with_original_read(
          _ => describe(selected),
          resume_result=Some(selected.binding),
        )
        .map_err(_ => "ResultDescriptionUnavailable")
        .bind(value => value)
      })
    }
  } else {
    Err("InvalidResultAccessRequest")
  }
  let returned = original.return_saved_read(read, Ok(()))
  reply.bind(value => {
    returned.map(_ => value).map_err(_ => "ResultDescriptionUnavailable")
  })
}

///|
#export_name("clientInstalledLocalRead")
pub fn client_installed_local_read(
  lease : InstalledLocalSdkLease,
  wire : String,
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
) -> @js_async.Promise[Result[Unit, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    let scope = lease.begin_saved_read(wire)
    finish_installed_result_read(
      lease.original,
      scope,
      write_chunk,
      finish_sink,
      now,
      cancelled,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsRead")
pub fn client_installed_configured_https_read(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
) -> @js_async.Promise[Result[Unit, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err(("ResultAccessDenied", Adoption(Closed)))
    }
    let scope = original.begin_saved_read(wire, None)
    finish_installed_result_read(
      original,
      scope,
      write_chunk,
      finish_sink,
      now,
      cancelled,
      https=Some((authenticated_principal, current_account)),
    )
  })
}

///|
async fn finish_installed_result_read(
  original : InstalledLocalRuntime,
  scope : Result[
    (
      @installed_host.NativeLocalJournalCapture,
      @installed_host.NativeLocalPackagedRuntime,
      InstalledLocalSavedRead,
      Json,
    ),
    InstalledLocalRuntimeIssue,
  ],
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[Unit, (String, InstalledLocalRuntimeIssue)] noraise {
  let (journal, runtime, read, parsed) = match scope {
    Ok(scope) => scope
    Err(issue) => return Err(("ResultReadFailed", issue))
  }
  let at = now()
  let selected = match https {
    None => original.prepare_saved_read(read, journal, runtime, parsed, at)
    Some((principal, current)) =>
      journal
      .with_original_read(_ => {
        guard current() is Some(account) else {
          return Err(Adoption(Journal(AuthorizationDenied)))
        }
        guard parsed is Object(fields) &&
          fields.get("format")
          is Some(String("csv" | "json" | "jsonl" as format)) else {
          return Err(Adoption(InvalidInput))
        }
        original.prepare_saved_read_in_original(
          read,
          journal,
          runtime,
          parsed,
          at,
          format~,
          https_subject=Some((principal, account)),
          https_download=true,
        )
      })
      .map_err(issue => Adoption(issue))
      .bind(value => value)
  }
  let reply = match selected {
    Ok(selected) =>
      selected.deliver(
        journal,
        read,
        write_chunk,
        finish_sink,
        now,
        cancelled,
        https_account=https.map(subject => subject.1),
      )
    Err(issue) => Err(issue)
  }
  original
  .return_saved_read(read, reply)
  .map_err(issue => {
    let code = match issue {
      Adoption(Journal(AuthorizationDenied))
      | SavedRead(
        Binding(
          AuthorizationDenied
          | Journal(AuthorizationDenied)
          | Adoption(Journal(PublicationObservation(RecoveryRequired))),
        )
        | Result(SavedResultAccessDenied),
      ) => "ResultAccessDenied"
      SavedRead(Result(SavedResultUnavailable)) if https is Some(_) =>
        "ResultUnavailable"
      _ => "ResultReadFailed"
    }
    (code, issue)
  })
}

///|
#export_name("clientCloseInstalledLocalSdk")
pub fn client_close_installed_local_sdk(
  lease : InstalledLocalSdkLease,
) -> @js_async.Promise[Result[Unit, InstalledLocalRuntimeIssue]] {
  @js_async.Promise::from_async(() => {
    let original = lease.original
    lease.connection.seal()
    if original.static_check is Some(check) &&
      physical_equal(check.connection, lease.connection) {
      if check.close() is Err(_) {
        return Err(Adoption(OriginalResourceScopePending))
      }
      original.static_check = None
    }
    if original.checkpoint_answer is Some(answer) &&
      physical_equal(answer.connection, lease.connection) {
      if original.close_checkpoint_answer() is Err(issue) {
        return Err(issue)
      }
    }
    if original.saved_read is Some(read) &&
      read.connection is Some(connection) &&
      physical_equal(connection, lease.connection) {
      match original.close_saved_read(read) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    if original.submission is Some(submission) &&
      physical_equal(submission.connection, lease.connection) {
      let returned = submission.finish_original_model_transport()
      match returned.bind(_ => submission.close()) {
        Err(issue) => return Err(Submission(issue))
        Ok(_) => original.submission = None
      }
    }
    lease.connection.release()
    if lease.owns_runtime {
      original.close_runtime()
    } else {
      Ok(())
    }
  })
}
