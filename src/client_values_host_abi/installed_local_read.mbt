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
    original.configured_https_policy is Some(_) &&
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
    let authority = match
      journal.admit_configured_https_run_read_in_original_read(
        authenticated_principal, current_account_wire,
      ) {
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
    .map(value => installed_local_attach_reply(run_ref, value.1))
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Adoption(issue)))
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
  connection : @host.ClientLocalConnectionLease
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
  guard installed_local_run_ref(input) is Some(run_ref) &&
    input is Object(fields) &&
    fields.get("resultName") is Some(String(name)) &&
    fields.get("attemptId") is Some(String(attempt)) &&
    (lookup || fields.get("format") == Some(Json::string(format))) else {
    return Err(Adoption(InvalidInput))
  }
  journal
  .with_original_read(_ => {
    installed_local_adopted_run(journal, run_ref).bind(selected => {
      let (policy, installation, original, _) = selected
      let (principal, _) = policy.subjects()
      read.publication_store
      .open(runtime, journal, installation, self.root_primitives)
      .map_err(issue => Submission(issue))
      .bind(store => {
        journal
        .bind_requested_original_result_read_in_original_read(
          policy,
          original,
          if lookup {
            Some(store)
          } else {
            None
          },
          run_ref.namespace_id,
          name,
          now,
          (r, e) => journal.fund_saved_result_read_metadata(r, e),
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
              chunk_bytes: 16384,
              max_output_bytes: None,
              limits: { wire_bytes: 65536, nodes: 8192, depth: 64, },
            },
            row_bytes: Int64::min(parameters.max_output_bytes, 2147483647L).to_int(),
          })
        })
      })
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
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
          self.binding.read_saved_result_in_original_read(
            self.original,
            self.store,
            self.namespace_id,
            self.request,
            at,
            cause => Native(cause),
          )
        },
        resume_result=Some(self.binding),
      )
      .map_err(scope_failure)
      .bind(observed => observed.reply)
    },
    write => {
      capture
      .with_original_read(_ => write(capture), resume_result=Some(self.binding))
      .map_err(scope_failure)
      .bind(reply => reply.map_err(scope_failure))
    },
    () => Ok(()),
    cause => Native(cause),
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
  let original = self.original
  guard self.connection.is_open() &&
    original.journal is Some(journal) &&
    original.runtime is Some(runtime) &&
    original.submission is None &&
    original.saved_read is None else {
    return Err(SavedRead(ReadPending))
  }
  let parsed = @json.parse(wire) catch {
    _ => return Err(Adoption(InvalidInput))
  }
  let read : InstalledLocalSavedRead = {
    connection: self.connection,
    publication_store: local_store_access(),
    running: true,
    terminal: None,
  }
  original.saved_read = Some(read)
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
        _ => {
          selected.binding
          .lookup_saved_delivery_wire_in_original_read(
            selected.original,
            selected.store,
            selected.namespace_id,
            selected.request,
            at,
            cause => InstalledLocalSavedReadIssue::Native(cause),
          )
          .map_err(issue => SavedRead(Result(issue)))
        },
        resume_result=Some(selected.binding),
      )
      .map_err(issue => Adoption(issue))
      .bind(value => value)
    })
  original.return_saved_read(read, reply)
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
  let original = lease.original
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
    original
    .prepare_saved_read(read, journal, runtime, parsed, now, format~)
    .map_err(issue => {
      match issue {
        Adoption(
          Journal(AuthorizationDenied | ForeignRun | ChangedIntent)
          | CustodyLost,
        )
        | SavedRead(Binding(AuthorizationDenied | Journal(AuthorizationDenied))) =>
          "ResultAccessDenied"
        _ => "ResultDescriptionUnavailable"
      }
    })
    .bind(selected => {
      journal
      .with_original_read(
        _ => {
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
        },
        resume_result=Some(selected.binding),
      )
      .map_err(_ => "ResultDescriptionUnavailable")
      .bind(value => value)
    })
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
    let original = lease.original
    let (journal, runtime, read, parsed) = match lease.begin_saved_read(wire) {
      Ok(scope) => scope
      Err(issue) => return Err(("ResultReadFailed", issue))
    }
    let reply = match
      original.prepare_saved_read(read, journal, runtime, parsed, now()) {
      Ok(selected) =>
        selected.deliver(
          journal, read, write_chunk, finish_sink, now, cancelled,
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
        _ => "ResultReadFailed"
      }
      (code, issue)
    })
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
      physical_equal(read.connection, lease.connection) {
      if read.running {
        return Err(SavedRead(ReadPending))
      }
      if read.terminal is Some(release) {
        if !release() {
          return Err(SavedRead(ReadPending))
        }
        read.terminal = None
      }
      match read.publication_store.close() {
        Err(issue) => return Err(Submission(issue))
        Ok(_) => original.saved_read = None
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
      client_close_installed_local_runtime(original)
    } else {
      Ok(())
    }
  })
}
