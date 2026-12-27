///|
#derive(Eq)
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
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    attach_installed_original(LocalStatus(lease, None), wire, None, decide)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsAttach")
pub fn client_installed_configured_https_attach(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  realization : String,
  current_account : () -> Bytes?,
  wire : String,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    attach_installed_original(
      ConfiguredHttpsStatus(
        original,
        authenticated_principal,
        current_account,
        None,
      ),
      wire,
      Some(realization),
      decide,
    )
  })
}

///|
async fn attach_installed_original(
  owner : InstalledPublicationStatusOwner,
  wire : String,
  realization : String?,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, (String, InstalledLocalRuntimeIssue)] {
  guard owner.current() else {
    return Err(("RunStateAccessDenied", Adoption(Closed)))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  guard installed_local_run_ref(parsed) is Some(reference) else {
    return Err(("RunStateAccessDenied", Adoption(InvalidInput)))
  }
  let denied = issue => {
    installed_run_read_public_issue(issue, "RunStateAccessDenied")
  }
  owner.with_authorized_run(reference, decide, denied, owner => {
    let revision = Ref(0L)
    let select = () => {
      owner.with_saved_run(
        reference,
        (journal, _, selected, _) => {
          guard journal.journal_durability() is Some(durability) else {
            return Err(Adoption(CustodyLost))
          }
          Ok((selected, durability))
        },
        observe_revision=value => revision.val = value,
      )
    }
    let (selected, durability) = match select() {
      Ok(value) => value
      Err(issue) => return Err(denied(issue))
    }
    match owner.complete_observed_model(selected, realization) {
      Ok(true) => if select() is Err(issue) { return Err(denied(issue)) }
      Ok(false) => ()
      Err(issue) => return Err(denied(issue))
    }
    reference.attach_reply(revision.val, durability).map_err(denied)
  })
}

///|
fn InstalledLocalRunRef::attach_reply(
  self : Self,
  revision : Int64,
  durability : @host.ClientJournalDurability,
) -> Result[String, InstalledLocalRuntimeIssue] {
  @host.client_run_admission(
    self.namespace_id,
    self.scope,
    self.definition_cid,
    revision,
    durability~,
  )
  .map(value => value.stringify())
  .map_err(_ => Adoption(CustodyLost))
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
  transfer~ : @installed_host.NativeLocalReadTransfer?,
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
        transfer~,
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
priv struct InstalledResultInput {
  journal : @installed_host.NativeLocalJournalCapture
  runtime : @installed_host.NativeLocalPackagedRuntime
  parsed : Json
  transfer : @installed_host.NativeLocalReadTransfer?
}

///|
async fn[T, E] InstalledLocalRuntime::with_saved_read_input(
  self : Self,
  wire : String,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  decide : NodeConfiguredSourceDecision,
  refuse : (InstalledLocalRuntimeIssue) -> E,
  observe : async (InstalledResultInput) -> Result[T, E],
) -> Result[T, E] {
  guard !(connection is Some(lease) && !lease.is_open()) &&
    self.journal is Some(journal) &&
    self.runtime is Some(runtime) else {
    return Err(refuse(SavedRead(ReadPending)))
  }
  // An active Work lends its Read for control only. A Result grant needs an
  // independent saved Read, which cannot open while the Work owns the scope.
  if self.foreground_submission() is Some(_) {
    return Err(refuse(SavedRead(Result(SavedResultUnavailable))))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(refuse(Adoption(InvalidInput)))
  }
  guard installed_local_run_ref(parsed) is Some(reference) &&
    parsed is Object(fields) &&
    fields.get("resultName") is Some(String(name)) &&
    !name.is_empty() else {
    return Err(refuse(Adoption(InvalidInput)))
  }
  self.with_read_transfer(
    connection,
    https,
    reference.definition_cid,
    Some(reference.scope),
    Some(name),
    decide,
    refuse,
    transfer => observe({ journal, runtime, parsed, transfer, }),
  )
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
  input : InstalledResultInput,
  connection : @host.ClientLocalConnectionLease?,
) -> Result[InstalledLocalSavedRead, InstalledLocalRuntimeIssue] {
  guard self.saved_read is None &&
    self.foreground_submission() is None &&
    self.journal is Some(journal) &&
    physical_equal(journal, input.journal) &&
    self.runtime is Some(runtime) &&
    physical_equal(runtime, input.runtime) &&
    !(connection is Some(lease) && !lease.is_open()) else {
    return Err(SavedRead(ReadPending))
  }
  Ok(self.own_saved_read(connection))
}

///|
#export_name("clientInstalledLocalDeliveryAttempt")
pub fn client_installed_local_delivery_attempt(
  lease : InstalledLocalSdkLease,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    lease.original
    .lookup_original_delivery_attempt(
      wire,
      clock,
      Some(lease.connection),
      decide,
    )
    .map_err(installed_delivery_attempt_issue)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsDeliveryAttempt")
pub fn client_installed_configured_https_delivery_attempt(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err(installed_delivery_attempt_issue(Adoption(Closed)))
    }
    original
    .lookup_original_delivery_attempt(
      wire,
      clock,
      None,
      decide,
      https=Some((authenticated_principal, current_account)),
    )
    .map_err(installed_delivery_attempt_issue)
  })
}

///|
async fn InstalledLocalRuntime::lookup_original_delivery_attempt(
  original : Self,
  wire : String,
  clock : () -> Double,
  connection : @host.ClientLocalConnectionLease?,
  decide : NodeConfiguredSourceDecision,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[String, InstalledLocalRuntimeIssue] {
  original.with_saved_read_input(
    wire,
    connection,
    https,
    decide,
    issue => issue,
    input => {
      let { journal, runtime, parsed, transfer, } = input
      let now = clock()
      guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
        return Err(SavedRead(Clock))
      }
      // Delivery owns the Store until its payload and terminal write return.
      // Metadata lookup takes a fresh authorized Journal Read against that Store.
      let (read, owned) = match
        original.acquire_saved_read(connection, _ => true) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let reply = journal
        .with_original_read(
          _ => {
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
          },
          transfer~,
        )
        .map_err(issue => Adoption(issue))
        .bind(value => value)
      if owned {
        original.return_saved_read(read, reply)
      } else {
        reply
      }
    },
  )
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
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    lease.original.describe_original_result(
      wire,
      clock,
      Some(lease.connection),
      None,
      decide,
    )
  })
}

///|
#export_name("clientInstalledConfiguredHttpsDescribeResult")
pub fn client_installed_configured_https_describe_result(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  current_account : () -> Bytes?,
  wire : String,
  clock : () -> Double,
  decide : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, String]] {
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) else {
      return Err("ResultDescriptionUnavailable")
    }
    original.describe_original_result(
      wire,
      clock,
      None,
      Some((authenticated_principal, current_account)),
      decide,
    )
  })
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
async fn InstalledLocalRuntime::describe_original_result(
  original : Self,
  wire : String,
  clock : () -> Double,
  connection : @host.ClientLocalConnectionLease?,
  https : (String, () -> Bytes?)?,
  decide : NodeConfiguredSourceDecision,
) -> Result[String, String] {
  original.with_saved_read_input(
    wire,
    connection,
    https,
    decide,
    issue => installed_saved_result_public_code(issue, DescribeResult),
    input => {
      let { journal, runtime, parsed, transfer, } = input
      let now = clock()
      guard @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) else {
        return Err(
          if https is None {
            "InvalidResultAccessClock"
          } else {
            "ResultDescriptionUnavailable"
          },
        )
      }
      let https_subject = match https {
        None => None
        Some((peer, current)) => {
          guard current() is Some(wire) else {
            return Err("ResultAccessDenied")
          }
          Some((peer, wire))
        }
      }
      let read = match original.begin_saved_read(input, connection) {
        Ok(value) => value
        Err(issue) =>
          return Err(installed_saved_result_public_code(issue, DescribeResult))
      }
      let reply = if parsed is Object(fields) &&
        fields.get("format") is Some(String("json" | "jsonl" | "csv" as format)) &&
        fields.get("maxWireBytes") is Some(Number(bytes, ..)) &&
        fields.get("maxNodes") is Some(Number(nodes, ..)) &&
        fields.get("maxDepth") is Some(Number(depth, ..)) &&
        @wire_policy.request_limits().accepts_description(
          { bytes, nodes, depth, },
          ResultDescription,
        ) {
        let describe = (selected : InstalledLocalSavedReadSelection) => {
          selected.binding.describe_saved_result_in_original_read(
            selected.original,
            selected.store,
            selected.namespace_id,
            selected.request,
            at,
            () => {
              let current = clock()
              if current.is_finite() {
                @values.epoch_milliseconds_timestamp(current.to_int64())
              } else {
                None
              }
            },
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
        .with_original_read(
          _ => {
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
          },
          transfer~,
        )
        .map_err(issue => {
          installed_saved_result_public_code(Adoption(issue), DescribeResult)
        })
        .bind(value => value)
      } else {
        Err("InvalidResultAccessRequest")
      }
      let returned = original.return_saved_read(read, Ok(()))
      reply.bind(value => {
        returned.map(_ => value).map_err(_ => "ResultDescriptionUnavailable")
      })
    },
  )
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
  decide : NodeConfiguredSourceDecision,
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
        decide,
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
  decide : NodeConfiguredSourceDecision,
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
        decide,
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
  decide : NodeConfiguredSourceDecision,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[Unit, (String, InstalledLocalRuntimeIssue)] {
  original.with_saved_read_input(
    wire,
    connection,
    https,
    decide,
    installed_result_delivery_issue,
    input => {
      input.journal.with_original_delivery_turn(() => {
        guard !(connection is Some(lease) && !lease.is_open()) && !cancelled() else {
          return Err(("ResultReadFailed", Adoption(Closed)))
        }
        finish_installed_result_read(
          original,
          input,
          original.begin_saved_read(input, connection),
          write_chunk,
          finish_sink,
          now,
          cancelled,
          https~,
        )
      })
    },
  )
}

///|
async fn finish_installed_result_read(
  original : InstalledLocalRuntime,
  input : InstalledResultInput,
  scope : Result[InstalledLocalSavedRead, InstalledLocalRuntimeIssue],
  write_chunk : (Bytes) -> @js_async.Promise[Bool],
  finish_sink : () -> @js_async.Promise[Bool],
  now : () -> Double,
  cancelled : () -> Bool,
  https~ : (String, () -> Bytes?)? = None,
) -> Result[Unit, (String, InstalledLocalRuntimeIssue)] noraise {
  let { journal, runtime, parsed, transfer, } = input
  let read = match scope {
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
      transfer~,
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
        transfer~,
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
