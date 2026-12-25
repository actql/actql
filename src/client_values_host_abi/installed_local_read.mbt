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
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  let original = lease.original
  guard lease.connection.is_open() else {
    return Err(("RunStateAccessDenied", Adoption(Closed)))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) else {
    return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  original
  .with_installed_source_control_read(journal => {
    installed_local_adopted_run(journal, run_ref).map(result => {
      let (_, _, _, revision) = result
      installed_local_attach_reply(run_ref, revision)
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
  .map_err(issue => {
    installed_run_read_public_issue(issue, "RunStateAccessDenied")
  })
}

///|
#export_name("clientInstalledConfiguredHttpsAttach")
pub fn client_installed_configured_https_attach(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account_wire : Bytes,
  wire : String,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  guard original.configured_https_scope is Some(_) else {
    return Err(("RunStateAccessDenied", Adoption(Closed)))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  guard installed_local_run_ref(parsed) is Some(run_ref) else {
    return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  original
  .with_installed_source_control_read(journal => {
    journal
    .select_configured_https_saved_run_in_original_read(
      authenticated_principal,
      current_account_wire,
      run_ref.namespace_id,
      run_ref.scope,
      run_ref.definition_cid,
    )
    .map(value => installed_local_attach_reply(run_ref, value.2))
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Adoption(issue)))
  .map_err(issue => {
    installed_run_read_public_issue(issue, "RunStateAccessDenied")
  })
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
  mut metadata : @installed_host.NativeLocalReadMetadata?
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
  describe~ : Bool = false,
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
      journal
      .select_configured_https_result_run_in_original_read(
        principal,
        account,
        run_ref.namespace_id,
        run_ref.scope,
        run_ref.definition_cid,
        name,
      )
      .map_err(issue => Adoption(issue))
  }
  selected.bind(selected => {
    let (policy, installation, original, https_authority) = selected
    let (principal, _) = policy.subjects()
    let download = if https_download {
      Some(self.request_limits.transfer_bytes)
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
    // Reuse the saved Read's open Store. A fresh Read can borrow the
    // stopped Graph's Store while its physical return is pending.
    let retained = self
      .retained_carrier_bound_store()
      .bind(access => access.store)
    let store = match (read.publication_store.store, retained) {
      (Some(store), _) | (_, Some(store)) => Ok(store)
      (None, None) =>
        read.publication_store
        .open(runtime, journal, installation, self.root_primitives)
        .map_err(issue => Submission(issue))
    }
    store.bind(store => {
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
        describe~,
      )
      .map_err(issue => SavedRead(Binding(issue)))
      .bind(binding => {
        binding
        .saved_result_delivery_request(principal, name, _ => attempt, format)
        .map_err(issue => SavedRead(Binding(issue)))
        .map(projected => {
          let (request, row_bytes) = projected
          {
            original,
            binding,
            store,
            namespace_id: run_ref.namespace_id,
            request,
            row_bytes,
          }
        })
      })
    })
  })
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
  match self.return_saved_read_custody(read) {
    Ok(_) => reply
    Err(issue) => reply.bind(_ => Err(issue))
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
  Ok(())
}

///|
fn InstalledLocalRuntime::return_saved_read_custody(
  self : Self,
  read : InstalledLocalSavedRead,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  read.publication_store
  .close()
  .map_err(issue => Submission(issue))
  .bind(_ => {
    if read.metadata is Some(metadata) {
      guard self.journal is Some(journal) &&
        journal.return_original_read_metadata(metadata) else {
        return Err(SavedRead(ReadPending))
      }
      read.metadata = None
    }
    self.saved_read = None
    Ok(())
  })
}

///|
async fn InstalledLocalRuntime::close_saved_read(
  self : Self,
  read : InstalledLocalSavedRead,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  read.close().bind(_ => self.return_saved_read_custody(read))
}

///|
fn InstalledLocalRuntime::saved_read_input(
  self : Self,
  wire : String,
  connection : @host.ClientLocalConnectionLease?,
) -> Result[
  (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalPackagedRuntime,
    Json,
  ),
  InstalledLocalRuntimeIssue,
] {
  guard !(connection is Some(lease) && !lease.is_open()) &&
    self.journal is Some(journal) &&
    self.runtime is Some(runtime) else {
    return Err(SavedRead(ReadPending))
  }
  // An active Work lends its Read for control only. A Result grant needs an
  // independent saved Read, which cannot open while the Work owns the scope.
  if self.foreground_submission() is Some(_) {
    return Err(SavedRead(Result(SavedResultUnavailable)))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  Ok((journal, runtime, parsed))
}

///|
fn InstalledLocalRuntime::own_saved_read(
  self : Self,
  connection : @host.ClientLocalConnectionLease?,
) -> InstalledLocalSavedRead {
  let read = InstalledLocalSavedRead::{
    connection,
    publication_store: local_store_access(),
    running: true,
    terminal: None,
    metadata: None,
  }
  self.saved_read = Some(read)
  read
}

///|
fn InstalledLocalRuntime::acquire_saved_read(
  self : Self,
  connection : @host.ClientLocalConnectionLease?,
  permitted : (InstalledLocalSavedRead) -> Bool,
) -> Result[(InstalledLocalSavedRead, Bool), InstalledLocalRuntimeIssue] {
  match self.saved_read {
    None => Ok((self.own_saved_read(connection), true))
    Some(read) if read.publication_store.store is Some(_) && permitted(read) =>
      Ok((read, false))
    Some(_) => Err(SavedRead(ReadPending))
  }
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
  guard self.saved_read is None else { return Err(SavedRead(ReadPending)) }
  self
  .saved_read_input(wire, connection)
  .map(input => {
    let (journal, runtime, parsed) = input
    (journal, runtime, self.own_saved_read(connection), parsed)
  })
}

///|
#export_name("clientInstalledLocalDeliveryAttempt")
pub fn client_installed_local_delivery_attempt(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  lease.original
  .lookup_original_delivery_attempt(wire, now, Some(lease.connection))
  .map_err(installed_delivery_attempt_issue)
}

///|
#export_name("clientInstalledConfiguredHttpsDeliveryAttempt")
pub fn client_installed_configured_https_delivery_attempt(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  now : Double,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  guard original.configured_https_scope is Some(_) else {
    return Err(installed_delivery_attempt_issue(Adoption(Closed)))
  }
  original
  .lookup_original_delivery_attempt(
    wire,
    now,
    None,
    https=Some((authenticated_principal, current_account)),
  )
  .map_err(installed_delivery_attempt_issue)
}

///|
fn InstalledLocalRuntime::lookup_original_delivery_attempt(
  original : Self,
  wire : String,
  now : Double,
  connection : @host.ClientLocalConnectionLease?,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
    return Err(SavedRead(Clock))
  }
  let (journal, runtime, parsed) = match
    original.saved_read_input(wire, connection) {
    Ok(scope) => scope
    Err(issue) => return Err(issue)
  }
  // Delivery owns the Store until its payload and terminal write return.
  // Metadata lookup takes a fresh authorized Journal Read against that Store.
  let (read, owned) = match original.acquire_saved_read(connection, _ => true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reply = journal
    .with_original_read(_ => {
      let https_subject = match https {
        None => None
        Some((principal, current_account)) => {
          guard current_account() is Some(account) else {
            return Err(Adoption(Journal(AuthorizationDenied)))
          }
          Some((principal, account))
        }
      }
      original
      .prepare_saved_read_in_original(
        read,
        journal,
        runtime,
        parsed,
        now,
        lookup=true,
        https_subject~,
        https_download=https_subject is Some(_),
      )
      .bind(selected => selected.lookup_delivery_in_original_read(at))
    })
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  if owned {
    original.return_saved_read(read, reply)
  } else {
    reply
  }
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
  let (journal, runtime, read, parsed) = match
    lease.original.begin_saved_read(wire, Some(lease.connection)) {
    Ok(scope) => scope
    Err(issue) =>
      return Err(installed_saved_result_public_code(issue, DescribeResult))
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
    Err(issue) =>
      return Err(installed_saved_result_public_code(issue, DescribeResult))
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
priv enum InstalledSavedResultOperation {
  DescribeResult
  ReadResult
  LookupDeliveryAttempt
}

///|
fn installed_saved_result_public_code(
  issue : InstalledLocalRuntimeIssue,
  operation : InstalledSavedResultOperation,
) -> String {
  match issue {
    Adoption(
      Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
      | CustodyLost
      | AccountChangedInPlace,
    )
    | SavedRead(
      Binding(
        AuthorizationDenied
        | Journal(AuthorizationDenied)
        | Adoption(AccountChangedInPlace),
      )
      | Result(
        SavedResultAccessDenied
        | SavedResultStorageFailure(Storage(AccountChangedInPlace)),
      ),
    ) => "ResultAccessDenied"
    SavedRead(Result(SavedResultStorageFailure(Storage(Journal(CustodyLost))))) =>
      "ClientHostFailure"
    _ if operation is DescribeResult => "ResultDescriptionUnavailable"
    SavedRead(
      Result(SavedResultUnavailable)
      | Binding(Adoption(Journal(PublicationObservation(RecoveryRequired)))),
    ) => "ResultUnavailable"
    SavedRead(
      Result(
        SavedResultAttemptMismatch
        | SavedResultAttemptUnresolved
        | SavedResultAttemptClosed,
      ),
    ) => "ClientHostFailure"
    _ if operation is LookupDeliveryAttempt => "ClientHostFailure"
    _ => "ResultReadFailed"
  }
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
    // The selection and description are synchronous and share the same
    // admitted Run row. The Manifest use still checks its write snapshot.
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
        describe=true,
      )
      .map_err(issue => {
        installed_saved_result_public_code(issue, DescribeResult)
      })
      .bind(describe)
    })
    .map_err(_ => "ResultDescriptionUnavailable")
    .bind(value => value)
  } else {
    Err("InvalidResultAccessRequest")
  }
  let returned = original.return_saved_read(read, Ok(()))
  reply.bind(value => {
    returned.map(_ => value).map_err(_ => "ResultDescriptionUnavailable")
  })
}

///|
extern "js" fn installed_result_read_aborted(
  signal : @js_async.AbortSignal,
) -> Bool =
  #| signal => signal.aborted

///|
#export_name("clientInstalledLocalRead")
pub fn client_installed_local_read(
  lease : InstalledLocalSdkLease,
  wire : String,
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[Result[Unit, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(
    () => {
      read_installed_result(
        lease.original,
        Some(lease.connection),
        wire,
        write_chunk,
        finish_sink,
        now,
        () => installed_result_read_aborted(signal),
      )
    },
    abort_signal=signal,
  )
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
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[Result[Unit, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(
    () => {
      guard original.configured_https_scope is Some(_) else {
        return Err(("ResultAccessDenied", Adoption(Closed)))
      }
      read_installed_result(
        original,
        None,
        wire,
        write_chunk,
        finish_sink,
        now,
        () => installed_result_read_aborted(signal),
        https=Some((authenticated_principal, current_account)),
      )
    },
    abort_signal=signal,
  )
}

///|
async fn read_installed_result(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease?,
  wire : String,
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[Unit, (String, InstalledLocalRuntimeIssue)] {
  guard original.journal is Some(journal) else {
    return Err(("ResultReadFailed", Adoption(Closed)))
  }
  journal.with_original_delivery_turn(() => {
    guard !(connection is Some(lease) && !lease.is_open()) && !cancelled() else {
      return Err(("ResultReadFailed", Adoption(Closed)))
    }
    finish_installed_result_read(
      original,
      original.begin_saved_read(wire, connection),
      write_chunk,
      finish_sink,
      now,
      cancelled,
      https~,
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
    Err(issue) => return Err(installed_result_delivery_issue(issue))
  }
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return original
      .return_saved_read(read, Err(SavedRead(ReadPending)))
      .map_err(installed_result_delivery_issue)
  }
  read.metadata = Some(metadata)
  let at = now()
  let selected = journal
    .with_original_read(
      _ => {
        let (https_subject, format) = match https {
          None => (None, "jsonl")
          Some((principal, current)) => {
            guard current() is Some(account) else {
              return Err(Adoption(Journal(AuthorizationDenied)))
            }
            guard parsed is Object(fields) &&
              fields.get("format")
              is Some(String("csv" | "json" | "jsonl" as format)) else {
              return Err(Adoption(InvalidInput))
            }
            (Some((principal, account)), format)
          }
        }
        original.prepare_saved_read_in_original(
          read,
          journal,
          runtime,
          parsed,
          at,
          format~,
          https_subject~,
          https_download=https_subject is Some(_),
        )
      },
      retained_metadata=metadata,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value)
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
  .map_err(installed_result_delivery_issue)
}

///|
fn installed_result_delivery_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  (installed_saved_result_public_code(issue, ReadResult), issue)
}

///|
fn installed_delivery_attempt_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  (installed_saved_result_public_code(issue, LookupDeliveryAttempt), issue)
}

///|
#export_name("clientCloseInstalledLocalSdk")
pub fn client_close_installed_local_sdk(
  lease : InstalledLocalSdkLease,
) -> @js_async.Promise[Result[Unit, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    let original = lease.original
    lease.connection.seal()
    if original.static_check is Some(check) &&
      check.connection is Some(connection) &&
      physical_equal(connection, lease.connection) {
      if original.return_static_check(check) is Err(_) {
        return Err(
          installed_close_public_issue(Adoption(OriginalResourceScopePending)),
        )
      }
    }
    if original.checkpoint_answer is Some(answer) &&
      answer.connection is Some(connection) &&
      physical_equal(connection, lease.connection) {
      if original.close_checkpoint_answer() is Err(issue) {
        return Err(installed_close_public_issue(issue))
      }
    }
    if original.saved_read is Some(read) &&
      read.connection is Some(connection) &&
      physical_equal(connection, lease.connection) {
      match original.close_saved_read(read) {
        Ok(_) => ()
        Err(issue) => return Err(installed_close_public_issue(issue))
      }
    }
    for slot in original.submissions.copy() {
      let submission = slot.work
      if physical_equal(submission.connection, lease.connection) {
        match submission.close_after_physical_children() {
          Err(issue) =>
            return Err(installed_close_public_issue(Submission(issue)))
          Ok(_) => original.forget_submission(submission)
        }
      }
    }
    lease.connection.release()
    if lease.owns_runtime {
      original.close_runtime().map_err(installed_close_public_issue)
    } else {
      Ok(())
    }
  })
}

///|
fn installed_close_public_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  ("ClientDispatchCleanupPending", issue)
}
