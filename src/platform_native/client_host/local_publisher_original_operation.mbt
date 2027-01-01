///|
type NativePublisherJournalRead[T] = (
  NativeLocalHostConnection,
  NativeClientJournalOperationAccess,
) -> Result[T, NativeLocalPublisherBindingIssue]

///|
type NativePublisherJournalWrite[T] = (
  NativeLocalHostConnection,
  NativeClientJournalOperationAccess,
  NativeClientBorrowedJournalWrite,
) -> Result[T, NativeLocalPublisherBindingIssue]

///|
// Only the fixed publisher constructor/current predicates below borrow this
// route. No public callback, raw handle or caller permission is accepted.
fn[T] NativeLocalStoreOperation::with_publisher_read(
  self : NativeLocalStoreOperation,
  call : NativePublisherJournalRead[T],
) -> Result[T, NativeLocalPublisherBindingIssue] {
  self.with_publisher_journal_entries(call, (host, operations, _) => {
    call(host, operations)
  })
}

///|
fn[T] NativeLocalStoreOperation::with_publisher_journal_entries(
  self : NativeLocalStoreOperation,
  independent : NativePublisherJournalRead[T],
  borrowed : NativePublisherJournalWrite[T],
  snapshot~ : Bool = false,
) -> Result[T, NativeLocalPublisherBindingIssue] {
  let receiver = self.receiver
  guard self.bridge is Some(bridge) &&
    receiver.ready &&
    !receiver.closed &&
    !receiver.closing &&
    receiver.primary is None else {
    return Err(OriginalOperation(None, StoreOperationUnavailable))
  }
  let (host, original) = match receiver.originals(receiver.library, false) {
    Ok(value) => value
    Err(issue) => return Err(OriginalOperation(None, issue))
  }
  let (entered, loan) = if original.store_operation is Some(active) {
    if !physical_equal(active, receiver) ||
      receiver.phase != StoreRouteRead ||
      !(original.host.observe_local_host_consuming_read_scope(
        original.pair,
        original.read,
      )
      is Ok(@arena.ReadEntered)) ||
      !(bridge.pending_scope() is Ok(true)) {
      return Err(OriginalOperation(None, StoreOperationUnavailable))
    }
    (false, IndependentJournalRead)
  } else {
    match host.database.enter_store_operation(Some(bridge)) {
      Ok(access) => {
        let loan = if host.database.matches_original_store_operation(bridge) {
          BorrowedJournalWrite({ rows: access, publication_confirmation: None, })
        } else {
          IndependentJournalRead
        }
        (true, loan)
      }
      Err(issue) => {
        let retained = receiver.primary.unwrap_or(StoreOperationSqlite(issue))
        receiver.refuse(retained) |> ignore
        return Err(OriginalOperation(None, retained))
      }
    }
  }
  // The body result is retained before later current/return can fail. A lost
  // metadata COMMIT reply remains the original Journal Unknown, never a retry.
  let output : Ref[Result[T, NativeLocalPublisherBindingIssue]?] = Ref(None)
  let capture = receiver.capture
  let captured = capture.with_original_journal_queries((host, queries) => {
    capture
    .current_original_adoption_material(host, queries)
    .bind(_ => {
      let operations = {
        ..queries.operation_access(),
        publication_read: loan.read_entry(host.database),
      }
      let run = fn() -> Result[Unit, NativeLocalAdoptionIssue] {
        let result : Result[T, NativeLocalPublisherBindingIssue] = match loan {
          IndependentJournalRead => independent(host, operations)
          BorrowedJournalWrite(write) => borrowed(host, operations, write)
        }
        output.val = Some(result)
        match result {
          Err(Journal(issue)) if issue.requires_transaction_reconciliation() =>
            Err(Journal(issue))
          _ => Ok(())
        }
      }
      if snapshot {
        queries.with_original_journal_snapshot(operations.reads, run)
      } else {
        run()
      }
    })
  })
  let body : Result[T, NativeLocalPublisherBindingIssue] = match
    (captured, output.val) {
    (Err(issue), value) => {
      receiver.refuse(StoreOperationCapture(issue)) |> ignore
      Err(
        OriginalOperation(
          match value {
            Some(Err(primary)) => Some(primary)
            _ => None
          },
          StoreOperationCapture(issue),
        ),
      )
    }
    (Ok(_), Some(value)) => value
    (Ok(_), None) => Err(OriginalOperation(None, StoreOperationUnavailable))
  }
  if entered {
    match bridge.leave_store() {
      Err(issue) => {
        let retained = receiver.primary.unwrap_or(StoreOperationSqlite(issue))
        receiver.refuse(retained) |> ignore
        return Err(
          OriginalOperation(
            match body {
              Err(primary) => Some(primary)
              Ok(_) => None
            },
            retained,
          ),
        )
      }
      Ok(_) => ()
    }
  }
  body
}

///|
fn NativeLocalPublisherBinding::selected_original(
  self : NativeLocalPublisherBinding,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  match self.authority.capture {
    None => self.authority.host.selected_configuration(self.file.name)
    Some(capture) =>
      capture.selected_configuration_in_original_read(self.file.name)
  }
}

///|
// The Store and Host Journal keep separate Database bindings. Select only the
// already retained Journal original from this same capture/Library/runtime;
// neither a foreign carrier nor a Store route can stand in for that binding.
fn NativeLocalHostConnection::publisher_read_original(
  self : Self,
  operation : NativeLocalStoreOperation,
  journal_operation : NativeLocalStoreOperation?,
) -> Result[NativeLocalStoreOperation, NativeLocalPublisherBindingIssue] {
  match journal_operation {
    None => Ok(operation)
    Some(journal) => {
      guard physical_equal(journal.receiver.capture, operation.receiver.capture) &&
        physical_equal(journal.receiver.library, operation.receiver.library) &&
        physical_equal(journal.receiver.runtime, operation.receiver.runtime) &&
        journal.receiver.domain is StoreRunObservationDomain &&
        journal.bridge is Some(original) &&
        self.database.matches_original_store_operation(original) else {
        return Err(SelectionMismatch)
      }
      Ok(journal)
    }
  }
}

///|
fn[T] NativeLocalPublisherBinding::with_original_journal_read(
  self : Self,
  call : NativePublisherJournalRead[T],
) -> Result[T, NativeLocalPublisherBindingIssue] {
  self
  .original_publisher_journal_operation()
  .bind(operation => operation.with_publisher_read(call))
}

///|
fn[T] NativeLocalPublisherBinding::with_original_borrowed_journal(
  self : Self,
  call : NativePublisherJournalWrite[T],
  snapshot~ : Bool = false,
) -> Result[T, NativeLocalPublisherBindingIssue] {
  self
  .original_publisher_journal_operation()
  .bind(operation => {
    operation.with_publisher_journal_entries(
      (_, _) => Err(SelectionMismatch),
      call,
      snapshot~,
    )
  })
}

///|
fn NativeLocalPublisherBinding::original_publisher_journal_operation(
  self : Self,
) -> Result[NativeLocalStoreOperation, NativeLocalPublisherBindingIssue] {
  guard self.operation is Some(operation) &&
    operation.bridge is Some(original) &&
    self.store.matches_original_operation(original) else {
    return Err(SelectionMismatch)
  }
  self.authority.host.publisher_read_original(operation, self.journal_operation)
}

///|
// Pure original association; no current callback, grant or scope is issued.
fn NativeLocalPublisherBinding::matches_owned_journal(
  self : Self,
  journal : NativeClientRunJournal,
  scope : String,
) -> Bool {
  physical_equal(self.authority.host.journal, journal) &&
  self.authority.scope == scope &&
  @host.client_request_authority_scope_cid(self.request) == scope &&
  self.journal_operation is Some(operation) &&
  operation.bridge is Some(original) &&
  journal.database.matches_original_store_operation(original)
}

///|
fn NativeLocalPublisherBinding::current_checked_in_mode(
  self : NativeLocalPublisherBinding,
  join_owned_transaction : Bool,
) -> Bool {
  match self.operation {
    None => self.current_in_mode(join_owned_transaction)
    Some(operation) => {
      guard operation.bridge is Some(original) &&
        self.store.matches_original_operation(original) else {
        return false
      }
      self.with_original_journal_read((host, operations) => {
        if !physical_equal(host, self.authority.host) {
          return Err(AuthorizationDenied)
        }
        Ok(
          self.current_in_mode(
            join_owned_transaction,
            reads=Some(operations.reads),
          ),
        )
      })
      is Ok(true)
    }
  }
}

///|
/// Bind the existing publisher only to this actual Host/operation/Store and
/// current publish Account tuple. Store association is metadata, not a grant;
/// all original current, Journal, selection and request checks remain active.
pub fn NativeLocalHostConnection::bind_original_run_publisher(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  installation_file : String,
  store : @publication_store.Store,
  journal_operation~ : NativeLocalStoreOperation? = None,
  sdk_policy~ : NativeLocalRunPolicyBinding? = None,
) -> Result[NativeLocalPublisherBinding, NativeLocalPublisherBindingIssue] {
  guard operation.bridge is Some(original) &&
    store.matches_original_operation(original) else {
    return Err(SelectionMismatch)
  }
  let selected = match
    self.publisher_read_original(operation, journal_operation) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  selected.with_publisher_read((host, operations) => {
    if !physical_equal(host, self) {
      return Err(SelectionMismatch)
    }
    self.bind_run_publisher_with_operations(
      operation.receiver.capture.crypto,
      principal,
      connection,
      request,
      definition,
      installation_file,
      store,
      operations~,
      capture=Some(operation.receiver.capture),
      operation=Some(operation),
      journal_operation~,
      sdk_policy~,
    )
  })
}

///|
// Select the existing Store for the original Effect Work's private stop
// record. Its authority cannot publish, send, or read the reply. The normal
// publication binder is still required for those operations.
fn NativeLocalStoreOperation::bind_returned_effect_failure_store(
  self : Self,
  start : NativeValuesWorkStart,
  effect : NativeLocalEffectCompilation,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
) -> Result[NativeLocalPublisherBinding, NativeLocalPublisherBindingIssue] {
  let capture = self.receiver.capture
  let request = start.request()
  guard self.bridge is Some(original) &&
    store.matches_original_operation(original) &&
    @host.client_request_identity_relation(request, effect.request)
    is SameRequest &&
    policy.scope == @host.client_request_authority_scope_cid(request) &&
    !(start is FirstValuesStart({ origin: ObservedModelTerminal, .. })) else {
    return Err(SelectionMismatch)
  }
  self.with_publisher_read((host, operations) => {
    guard physical_equal(host, policy.host) &&
      physical_equal(host.journal, start.journal()) else {
      return Err(SelectionMismatch)
    }
    let reads = Some(operations.reads)
    let record = match host.journal.retained(request, reads~) {
      Ok(Some(record)) if record.physical_start_claimed &&
        record.dispatch_reserved => record
      Ok(_) => return Err(Journal(CustodyLost))
      Err(issue) => return Err(Journal(issue))
    }
    if start is FirstValuesStart(first) && !first.owns_execution(record) {
      return Err(Journal(CustodyLost))
    }
    let reader = match policy.https_write {
      None => AdoptedRunReader
      Some(
        {
          authority: {
            purpose: WriteConfiguredHttps(principal, _, account),
            ..
          },
          ..
        },
      ) => ConfiguredRunReader(principal, account)
      Some(_) => return Err(SelectionMismatch)
    }
    let authority : NativeLocalPolicyAuthority = {
      host,
      crypto: capture.crypto,
      principal: policy.principal,
      connection: policy.connection,
      scope: policy.scope,
      purpose: RetainReturnedWork(reader),
      capture: Some(capture),
      material: None,
      transfer: None,
      configured_read_account: None,
    }
    host
    .select_original_run_publisher(
      authority,
      request,
      effect.definition,
      policy.run_installation_name(),
      store,
      Some(self),
      None,
      policy.sdk_publication_store().map(_ => policy),
    )
    .bind(binding => {
      binding.require_original_publisher_run(record).map(_ => binding)
    })
  })
}

///|
/// Sample one material/fence correlation using the selected publisher's same
/// original Library and current Read. The digest retains the existing SHA-256
/// preimage; it is DATA, never a publication grant or a replacement attempt.
pub fn NativeLocalPublisherBinding::sample_original_generation_cid(
  self : NativeLocalPublisherBinding,
) -> Result[String, NativeLocalPublisherBindingIssue] {
  self.with_original_journal_read((host, operations) => {
    if !physical_equal(host, self.authority.host) ||
      !self.current_in_mode(false, reads=Some(operations.reads)) {
      return Err(AuthorizationDenied)
    }
    let nonce = match self.authority.crypto.random_bytes(32) {
      Ok(bytes) => bytes
      Err(issue) => return Err(Adoption(Crypto(issue)))
    }
    // The existing bounded pure digest has no physical Hasher child to lose
    // when a later current/return fence refuses. The actual random sample is
    // still obtained only through this Library's selected physical component.
    let generation = "sha256:" + @sha.hex(nonce)
    if !self.current_in_mode(false, reads=Some(operations.reads)) {
      return Err(AuthorizationDenied)
    }
    Ok(generation)
  })
}
