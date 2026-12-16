///|
const NATIVE_EXPIRED_PUBLICATION_CURSOR : String = "native_expired_publication_cursor"

///|
/// Walk one page of the original Store's existing public index. The persisted
/// position only affects the order in which exact originals are considered.
pub fn Store::recover_expired_published_results_in_original_read(
  self : Store,
  borrowed : @sqlite.NativeStoreWrite,
  original_store : @run_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_at : String,
  page_size : Int32,
  quote : (@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.uses_combined_publication() &&
    page_size > 0 &&
    @run_host.admit_client_publication_clock_sample(observed_at) is Some(_) else {
    return Err(InvalidConfiguration)
  }
  self
  .require_original_publication_database_file()
  .bind(_ => {
    self.with_borrowed_journal_write(borrowed, write => {
      let prior = match
        self.read_expired_publication_position(write.read_access()) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let mut after = prior.1
      let mut next = None
      let limits : @publication.CommittedPublicationLimits = {
        wire_bytes: self.max_record_bytes,
        nodes: 65536,
        depth: 64,
      }
      for _ in 0..<page_size {
        let key = match
          self.database.observe_scan_body_extent(
            @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
            after,
          ) {
          Ok((key, _)) => key
          Err(@sqlite.NotFound) => {
            next = None
            break
          }
          Err(issue) => return Err(Database(issue))
        }
        after = key
        if !@publication.valid_contract_cid("sha256:" + key) {
          continue
        }
        next = Some(key)
        ignore(
          self.recover_expired_publication_entry(
            write, original_store, namespace_id, key, observed_at, limits, quote,
          ),
        )
        if !(self.database.transaction_state()
          is Ok(@sqlite.NoActiveSqliteTransaction)) {
          return Err(CleanupPending)
        }
      }
      self.save_expired_publication_position(write, prior.0, next)
    })
  })
}

///|
fn Store::read_expired_publication_position(
  self : Store,
  read : @sqlite.NativeStoreRead,
) -> Result[(Int64?, String), NativePublicationStoreIssue] {
  let cursor = NATIVE_EXPIRED_PUBLICATION_CURSOR
  let authority = self.authority_cid
  let original = match read.read_header(cursor, authority) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok((None, ""))
    Err(issue) => return Err(Database(issue))
  }
  let revision = Some(original.revision)
  if original.body_bytes != 64L {
    return Ok((revision, ""))
  }
  let key = match read.read_exact_body_extent(cursor, authority, original) {
    Ok(row) => @utf8.decode(row.body) catch { _ => "" }
    Err(issue) => return Err(Database(issue))
  }
  if !@publication.valid_contract_cid("sha256:" + key) {
    return Ok((revision, ""))
  }
  match read.read_header(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key) {
    Ok(_) => Ok((revision, key))
    Err(@sqlite.NotFound) => Ok((revision, ""))
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::save_expired_publication_position(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  prior : Int64?,
  next : String?,
) -> Result[Unit, NativePublicationStoreIssue] {
  let namespace_name = NATIVE_EXPIRED_PUBLICATION_CURSOR
  let key = self.authority_cid
  match (prior, next) {
    (None, None) => Ok(())
    (None, Some(next)) =>
      database(write.insert(namespace_name, key, @utf8.encode(next))).map(_ => {
        ()
      })
    (Some(revision), Some(next)) =>
      database(
        write.compare_exchange(
          namespace_name,
          key,
          revision,
          @utf8.encode(next),
        ),
      ).map(_ => ())
    (Some(revision), None) =>
      // Normalize even an oversized or malformed position without reading
      // its body. The reset and exact removal share the existing Write.
      self.with_payload_admission_transaction(() => {
        database(write.compare_exchange(namespace_name, key, revision, b"")).bind(reset => {
            database(write.remove_exact(namespace_name, key, reset, b""))
          },
        )
      })
  }
}

///|
fn Store::recover_expired_publication_entry(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  original_store : @run_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  key : String,
  observed_at : String,
  limits : @publication.CommittedPublicationLimits,
  quote : (@run_host.ClientRunJournalConstruction) -> (Int64, Int64, Int64)?,
) -> Result[Unit, NativePublicationStoreIssue] {
  match self.prepare_combined_result_construction() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let read = write.read_access()
  let (head, exact_head) = match
    self.read_combined_publication_head(read, key, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard head.maintenance_locator(key, namespace_id, limits)
    is Some((scope, definition)) else {
    return Err(StateCollision)
  }
  self
  .require_publication_delivery_available(read, namespace_id, scope, definition)
  .bind(_ => {
    // The existing Run Definition locator requires an active SQLite Read.
    // Return it before the exact physical reclamation enters its own Write.
    let (run, original_policy) = match
      self.with_canonical_publication_snapshot(() => {
        database(self.database.client_run_definition_key(definition)).bind(key => {
          guard key is Some(key) else { return Err(StateCollision) }
          database(
            read_publication_bounded_row(
              read,
              "client_runs",
              key,
              self.max_record_bytes.to_int64(),
            ),
          ).bind(row => {
            decode_store_recovery_run(self, read, row, Some(quote)).bind(decoded => {
              if @run_host.client_request_scope_cid(decoded.0.request) == key {
                Ok(decoded)
              } else {
                Err(StateCollision)
              }
            })
          })
        })
      }) {
      Ok(run) => run
      Err(issue) => return Err(issue)
    }
    if !head.has_results() {
      return Ok(())
    }
    let point = (namespace_name, key) => {
      self.read_publication_point(read, {
        key: { namespace_name, key, },
        max_body_bytes: limits.wire_bytes.to_int64(),
      })
    }
    let body = (namespace_name, key) => {
      point(namespace_name, key).map(row => row.map(row => row.body))
    }
    let invalid = _ => StateCollision
    guard original_policy is Some(original_policy) &&
      @publication.publication_contract_identity(run.definition) == definition &&
      @run_host.client_request_authority_scope_cid(run.request) == scope &&
      @publication.read_committed_publication_request(head, body, limits)
      is Ok(request) &&
      @run_host.bind_client_committed_run_write_context(
        original_store,
        run.request,
        run.definition,
        original_policy,
        run.publication_binding,
        request,
        limits,
      )
      is Ok(context) &&
      @publication.read_committed_publication_result_names(head, body, limits)
      is Ok(names) else {
      return Err(StateCollision)
    }
    for name in names {
      let result_namespace = @publication.COMMITTED_RESULT_RECORD_NAMESPACE
      guard @publication.committed_result_record_key(
          head.index_cid(),
          name,
          limits,
        )
        is Ok(result_key) &&
        point(result_namespace, result_key) is Ok(Some(row)) &&
        row.revision == 0L &&
        context.select_maintenance_result(
          head,
          name,
          row.body,
          body,
          limits,
          invalid,
        )
        is Ok(selected) else {
        continue
      }
      ignore(
        self.reclaim_selected_committed_payload(
          write,
          exact_head,
          { namespace_name: result_namespace, row, },
          head.attempt_cid(),
          selected,
          observed_at,
        ),
      )
      if !(self.database.transaction_state()
        is Ok(@sqlite.NoActiveSqliteTransaction)) {
        return Err(CleanupPending)
      }
    }
    Ok(())
  })
}
