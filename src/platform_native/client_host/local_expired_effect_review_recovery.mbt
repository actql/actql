///|
const NATIVE_EXPIRED_REVIEW_CURSOR : String = "native_expired_review_cursor"

///|
const NATIVE_OPEN_HOST_EXPIRED_REVIEW_CURSOR_PREFIX : String = "open-host/"

///|
const NATIVE_EXPIRED_REVIEW_PAGE_SIZE : Int32 = 16

///|
fn checkpoint_review_holding(
  reads : NativeClientJournalReadAccess,
  namespace_name : String,
) -> Result[Bool, NativeClientRunJournalIssue] {
  match (reads.observe_scan_body_extent)(namespace_name, "") {
    Ok(_) => Ok(true)
    Err(@sqlite.NotFound) => Ok(false)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Check whether the adopted Store has review work before borrowing it.
pub fn NativeLocalJournalCapture::has_checkpoint_review_holdings_in_original_read(
  self : Self,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((_, queries) => {
    has_checkpoint_review_holdings(queries.access()).map_err(issue => {
      Journal(issue)
    })
  })
}

///|
fn has_checkpoint_review_holdings(
  reads : NativeClientJournalReadAccess,
) -> Result[Bool, NativeClientRunJournalIssue] {
  checkpoint_review_holding(reads, "effect_review_custody").bind(has_model_review => {
    if has_model_review {
      Ok(true)
    } else {
      checkpoint_review_holding(reads, "effect_preview_custody")
    }
  })
}

///|
fn NativeClientRunJournal::expired_open_host_review(
  self : Self,
  original : NativeClientOriginalRunSelection,
  now : String,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientCheckpointRecord?, NativeClientRunJournalIssue] {
  self
  .retained(original.request, reads=Some(reads))
  .bind(run => {
    guard run is Some(run) &&
      @publication.publication_contract_identity(run.definition) ==
      @publication.publication_contract_identity(original.definition) else {
      return Err(CustodyLost)
    }
    open_host_expired_review(run, now, reads)
  })
}

///|
fn open_host_expired_review(
  run : NativeClientRunRecord,
  now : String,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientCheckpointRecord?, NativeClientRunJournalIssue] {
  guard run.checkpoint is Some(checkpoint) &&
    checkpoint.resolution_cid is None &&
    @checkpoint.checkpoint_expired_at(checkpoint.artifact, now) == Ok(true) else {
    return Ok(None)
  }
  let artifact = checkpoint.artifact
  match checkpoint.state.status {
    @publication.WaitingCheckpoint if !run.cancellation_requested() &&
      (
        artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
        @host.client_effect_run_checkpoint(artifact)
      ) => Ok(Some(checkpoint))
    @publication.Cancelled if run.cancellation_requested() &&
      artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
      checkpoint.verified_wire is None =>
      native_expired_effect_review_marker(reads.database, Some(reads), artifact).map(retired => {
          if retired {
            None
          } else {
            Some(checkpoint)
          }
        },
      )
    _ => Ok(None)
  }
}

///|
/// Check the selected Run before opening a maintenance Store. No other Run
/// can become eligible through this selection.
pub fn NativeLocalJournalCapture::has_expired_open_host_review_in_original_read(
  self : Self,
  original : NativeClientOriginalRunSelection,
  now_ms : Int64,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(now) else {
    return Err(Encoding)
  }
  self.with_original_journal_queries((host, queries) => {
    host.journal
    .expired_open_host_review(original, now, queries.access())
    .map(checkpoint => checkpoint is Some(_))
    .map_err(issue => Journal(issue))
  })
}

///|
/// Retire the selected Run's expired Checkpoint using the same transaction
/// and custody checks as bounded maintenance, without advancing its cursor.
pub fn NativeLocalJournalCapture::recover_selected_expired_review_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  original : NativeClientOriginalRunSelection,
  policy : NativeLocalRunPolicyBinding,
  authority : NativeLocalPolicyAuthority,
  now_ms : Int64,
  current_peer : () -> Bool,
) -> Result[Bool, NativeLocalAdoptionIssue] {
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(now) else {
    return Err(Encoding)
  }
  self
  .retain_effect_journal_route_controls()
  .bind(_ => {
    self.with_borrowed_journal_queries(
      () => Err(OriginalResourceScopePending),
      (host, _, queries, borrowed) => {
        let operations = queries.operation_access()
        let current = () => {
          current_peer() &&
          authority.current_for(host.journal, original.request)
        }
        guard current() else { return Err(Journal(AuthorizationDenied)) }
        let (authority_id, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let binding = match
          installed_publication_binding(
            namespace_id, authority_id, device, inode,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        let checkpoint = match
          host.journal.expired_open_host_review(original, now, operations.reads) {
          Ok(Some(checkpoint)) => checkpoint
          Ok(None) => return Ok(false)
          Err(issue) => return Err(Journal(issue))
        }
        let artifact = checkpoint.artifact
        let checkpoint_id = artifact.checkpoint.checkpoint_id
        let key = @host.client_checkpoint_locator_key(
          original.scope,
          checkpoint_id,
        )
        let row = match
          (operations.reads.read_bounded)(
            "client_checkpoint_id_index",
            key,
            @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(Physical(issue)))
        }
        let locator : @host.ClientJournalPhysicalRow = {
          key,
          body: row.body,
          revision: row.revision,
        }
        guard @host.decode_client_checkpoint_locator(locator) is Ok(location) &&
          location.state is @host.ActiveCheckpointLocator &&
          location.checkpoint_cid == artifact.checkpoint_cid &&
          @host.client_request_identity_relation(
            location.request,
            original.request,
          ) ==
          @host.SameRequest else {
          return Err(Journal(CustodyLost))
        }
        let expired = if artifact.checkpoint.kind == @checkpoint.ModelInvocation {
          host
          .expire_model_review(
            self,
            store,
            namespace_id,
            binding,
            policy,
            location,
            locator,
            now,
            queries,
            None,
            borrowed.rows,
            selected_current=Some(current),
          )
          .map(_ => true)
        } else {
          host
          .expire_original_effect_review(
            self,
            store,
            binding,
            authority_id,
            original.request,
            checkpoint_id,
            location.checkpoint_cid,
            now,
            operations,
            borrowed.rows,
            current~,
          )
          .bind(expired => {
            if !expired {
              return Ok(false)
            }
            guard current() else { return Err(AuthorizationDenied) }
            host
            .retire_terminal_effect_review(
              self,
              store,
              binding,
              authority_id,
              namespace_id,
              location,
              row.body,
              operations,
              borrowed.rows,
            )
            .map(_ => true)
          })
        }
        expired.map_err(issue => Journal(issue))
      },
    )
  })
}

///|
/// Continue a bounded maintenance pass while the existing private Result
/// recovery still owns the original Store and Journal.
pub fn NativeLocalJournalCapture::recover_unselected_expired_reviews_in_original_read(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  now_ms : Int64,
  model_policy~ : NativeLocalRunPolicyBinding? = None,
  pending_effect~ : (NativeLocalStoreOperation, (String, Bytes)?)? = None,
  open_host_only~ : Bool = false,
) -> Unit {
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(now) &&
    self.retain_effect_journal_route_controls() is Ok(_) else {
    return
  }
  let model_policy = match model_policy {
    Some(_) => model_policy
    None =>
      match
        self.with_original_journal_queries((_, queries) => {
          checkpoint_review_holding(queries.access(), "effect_review_custody").map_err(issue => {
              Journal(issue)
            },
          )
        }) {
        Ok(true) =>
          self.bind_adopted_sdk_run_policy_in_original_read().to_option()
        _ => None
      }
  }
  let _ = self.with_borrowed_journal_queries(
    () => Err(OriginalResourceScopePending),
    (host, _, queries, borrowed) => {
      let operations = queries.operation_access()
      let (authority, device, inode) = match store.custody_location() {
        Ok(value) => value
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
      let binding = match
        installed_publication_binding(namespace_id, authority, device, inode) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let reads = operations.reads
      // Connection recovery keeps its bare Store authority CID. The prefix
      // belongs to submission maintenance and cannot begin a Store CID.
      let cursor_key = if open_host_only {
        NATIVE_OPEN_HOST_EXPIRED_REVIEW_CURSOR_PREFIX + authority
      } else {
        authority
      }
      // Without Review ciphertext there is no expiry work. Reset any old
      // position even if its last pass ended on an exactly full page.
      let has_reviews = match
        checkpoint_review_holding(reads, "effect_preview_custody") {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let (previous, after) = match
        (reads.read_bounded)(NATIVE_EXPIRED_REVIEW_CURSOR, cursor_key, 512L) {
        Ok(row) => {
          let key = @utf8.decode(row.body) catch {
            _ => return Err(Journal(CustodyLost))
          }
          if key.is_empty() {
            return Err(Journal(CustodyLost))
          }
          (Some(row), key)
        }
        Err(@sqlite.NotFound) => (None, "")
        Err(issue) => return Err(Journal(Physical(issue)))
      }
      let next = if has_reviews || model_policy is Some(_) {
        host.recover_expired_review_page(
          self,
          store,
          binding,
          authority,
          namespace_id,
          model_policy,
          pending_effect,
          open_host_only,
          now,
          after,
          queries,
          borrowed.rows,
        )
      } else {
        Ok(None)
      }
      next
      .bind(next => {
        host.journal.save_expired_review_position(
          cursor_key, previous, next, operations,
        )
      })
      .map_err(issue => Journal(issue))
    },
  )
}

///|
fn NativeLocalHostConnection::recover_expired_review_page(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  binding : String,
  authority : String,
  namespace_id : String,
  model_policy : NativeLocalRunPolicyBinding?,
  pending_effect : (NativeLocalStoreOperation, (String, Bytes)?)?,
  open_host_only : Bool,
  now : String,
  after : String,
  queries : NativeLocalJournalReadQueries,
  write : @sqlite.NativeStoreWrite,
) -> Result[String?, NativeClientRunJournalIssue] {
  let operations = queries.operation_access()
  let reads = operations.reads
  let maximum = @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64()
  let mut cursor = after
  for _ in 0..<NATIVE_EXPIRED_REVIEW_PAGE_SIZE {
    let (key, header) = match
      (reads.observe_scan_body_extent)("client_checkpoint_id_index", cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => return Ok(None)
      Err(issue) => return Err(Physical(issue))
    }
    cursor = key
    // The locator writer uses this existing ceiling. Observe the key first
    // so a damaged or oversized body cannot pin the page on its own row.
    guard header.body_bytes <= maximum &&
      (reads.read_bounded)("client_checkpoint_id_index", key, maximum)
      is Ok(row) &&
      row.revision == header.revision else {
      continue
    }
    // A known refusal leaves that original intact. The cursor still advances.
    let locator : @host.ClientJournalPhysicalRow = {
      key,
      body: row.body,
      revision: row.revision,
    }
    let decoded = @host.decode_client_checkpoint_locator(locator)
    let current = if open_host_only {
      guard decoded is Ok(location) &&
        location.state is @host.ActiveCheckpointLocator &&
        model_policy is Some(policy) &&
        policy.scope ==
        @host.client_request_authority_scope_cid(location.request) &&
        self.journal.retained(location.request, reads=Some(reads))
        is Ok(Some(run)) &&
        open_host_expired_review(run, now, reads) is Ok(Some(checkpoint)) &&
        checkpoint.artifact.checkpoint_cid == location.checkpoint_cid else {
        continue
      }
      Some(() => {
        policy.current_in_original_read(capture, Some(location.request), true)
      })
    } else {
      None
    }
    match decoded {
      Ok(location) if location.checkpoint_id.has_prefix("model-") =>
        if model_policy is Some(policy) {
          let _ = self.expire_model_review(
            capture,
            store,
            namespace_id,
            binding,
            policy,
            location,
            locator,
            now,
            queries,
            pending_effect.bind(value => value.1),
            write,
            selected_current=current,
          )
        }
      Ok(location) if location.state is @host.ActiveCheckpointLocator => {
        if !open_host_only &&
          model_policy is Some(policy) &&
          pending_effect is Some((operation, subject)) &&
          policy.scope ==
          @host.client_request_authority_scope_cid(location.request) {
          let _ = self.settle_cold_effect_stop(
            capture, store, operation, binding, namespace_id, policy, subject, location,
            now, reads,
          )
        }
        let _ = self
          .expire_original_effect_review(
            capture,
            store,
            binding,
            authority,
            location.request,
            location.checkpoint_id,
            location.checkpoint_cid,
            now,
            operations,
            write,
            current=current.unwrap_or(() => true),
          )
          .bind(expired => {
            if current is Some(check) && (!expired || !check()) {
              return Ok(())
            }
            let previous = queries.optional_placement
            queries.optional_placement = true
            defer {
              queries.optional_placement = previous
            }
            self.retire_terminal_effect_review(
              capture,
              store,
              binding,
              authority,
              namespace_id,
              location,
              row.body,
              operations,
              write,
              optional_limit=true,
            )
          })
      }
      _ => ()
    }
    match self.journal.check_transaction_context(reads=Some(reads)) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(Some(cursor))
}

///|
// Discover a generation-zero cancellation or a timed-out entered read.
// That Write still proves the approved locator, stopped producer, untouched
// ledger and absence of publication using the same physical Store.
fn NativeLocalHostConnection::settle_cold_effect_stop(
  self : Self,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  operation : NativeLocalStoreOperation,
  binding : String,
  namespace_id : String,
  policy : NativeLocalRunPolicyBinding,
  subject : (String, Bytes)?,
  location : @host.ClientCheckpointLocator,
  now : String,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientSavedRunState?, NativeLocalAdoptionIssue] {
  self.journal
  .retained(location.request, reads=Some(reads))
  .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  .bind(selected => {
    guard selected is Some(run) &&
      run.publication_binding == Some(binding) &&
      (
        cancelled_effect_before_original_resume_claim(run) ||
        run.expired_entered_target(location.checkpoint_cid, now) is Some(_)
      ) else {
      return Ok(None)
    }
    if subject is Some((peer, account)) &&
      !capture.configured_checkpoint_resolution_current(
        peer,
        policy.scope,
        account,
      ) {
      return Ok(None)
    }
    capture.recover_unpublished_effect_stop_in_original_read(
      policy.principal,
      policy.connection,
      policy.scope,
      @publication.publication_contract_identity(run.definition),
      namespace_id,
      {
        clock: () => now,
        bind_publisher: (request, definition) => {
          self
          .bind_original_run_publisher(
            operation,
            policy.principal,
            policy.connection,
            request,
            definition,
            policy.run_installation_name(),
            store,
            journal_operation=Some(operation),
            sdk_policy=Some(policy),
          )
          .map_err(_ => NativeLocalAdoptionIssue::CustodyLost)
        },
        read_error: issue => issue,
        save_error: issue => issue,
      },
      pending_only=true,
    )
  })
}

///|
fn NativeClientRunJournal::save_expired_review_position(
  self : Self,
  cursor_key : String,
  previous : @sqlite.NativeJournalValue?,
  next : String?,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if previous is None && next is None {
    return Ok(())
  }
  self.transaction_with_reads(
    () => {
      let result = match (previous, next) {
        (Some(original), Some(key)) =>
          (operations.compare_exchange)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            cursor_key,
            original.revision,
            @utf8.encode(key),
          ).map(_ => ())
        (Some(original), None) =>
          (operations.remove_exact)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            cursor_key,
            original.revision,
            original.body,
          )
        (None, Some(key)) =>
          (operations.insert)(
            NATIVE_EXPIRED_REVIEW_CURSOR,
            cursor_key,
            @utf8.encode(key),
          ).map(_ => ())
        (None, None) => Ok(())
      }
      result.map_err(issue => Physical(issue))
    },
    reads=Some(operations.reads),
  )
}
