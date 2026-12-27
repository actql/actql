///|
/// Immutable approval material, never a new permission or a writer. Both
/// projections use the measurement held by the original input owner.
struct NativeClientTableApplication {
  preview : @publication.EffectPreviewIdentity
  member_index : Int32
  operation : @effect.TableOperation
  outcome : (String, Int32, @checkpoint.WireLimits) -> Result[
    String,
    @host.ClientTableInputIssue,
  ]
}

///|
pub fn NativeClientTableApplication::captured(
  original : @host.ClientTablePreview,
) -> Self {
  {
    preview: @host.client_table_preview_ledger_identity(original),
    member_index: @host.client_table_preview_member_index(original),
    operation: @host.client_table_preview_operation(original),
    outcome: (wire, code, limits) => {
      @host.client_table_preview_commit_outcome(
        original,
        wire,
        code,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
    },
  }
}

///|
pub fn NativeClientTableApplication::recovered(
  original : @host.RecoveredClientTablePreview,
) -> Self {
  {
    preview: @host.recovered_client_table_preview_ledger_identity(original),
    member_index: @host.recovered_client_table_preview_member_index(original),
    operation: @host.recovered_client_table_preview_operation(original),
    outcome: (wire, code, limits) => {
      @host.recovered_client_table_preview_commit_outcome(
        original,
        wire,
        code,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
    },
  }
}

///|
/// A missing or Prepared member still belongs to normal apply. Never refresh
/// a target, open a writer, or turn that remainder into reconciliation work.
fn NativeClientTableApplication::dispatched_set(
  self : Self,
  progress : @host.ClientEffectLedgerProgress,
  request : @host.ClientRequestIdentity,
  members : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]],
) -> Bool {
  let preview = self.preview
  let scope = @host.client_request_logical_scope(request)
  if members.length() != @publication.effect_preview_member_count(preview) {
    return false
  }
  for m, claims in members {
    guard @publication.effect_preview_row_count(preview, m) ==
      Some(claims.length()) &&
      @publication.effect_preview_member_identity(preview, m)
      is Some(member_cid) &&
      @publication.effect_preview_member_kind(preview, m) is Some(kind) else {
      return false
    }
    for i, claim in claims {
      guard progress.head(claim.locator.cid) is Some(head) &&
        !(head.state is @effect.Prepared) &&
        head.original_membership_cid == member_cid &&
        @publication.effect_preview_ordered_row_identity(preview, m, i) ==
        Some(head.intent_fingerprint_cid) &&
        @effect.effect_ledger_entry_matches_basis(head, claim.basis) &&
        head.dispatch_key_cid == claim.key.cid &&
        @effect.admit_effect_single_row(
          preview,
          m,
          i,
          kind,
          scope,
          head.intent_fingerprint_cid,
          claim.locator,
          claim.key,
        )
        is Ok(_) else {
        return false
      }
    }
  }
  true
}

///|
/// Read the authenticated prefix and the selected original together. This
/// transaction ends before any Catalog I/O. A missing or altered saved pair
/// fails the existing custody witness before an absent reply can be reported.
fn NativeClientRunJournal::table_attempt(
  self : Self,
  request : @host.ClientRequestIdentity,
  table : NativeClientTableApplication,
  claim : @host.ClientEffectDispatchClaim,
  members : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]],
  max_bytes : Int32,
) -> Result[
  (NativeClientEffectDispatchClaim, @journal.NativeEffectSavedResponse?),
  NativeClientRunJournalIssue,
] {
  let operations = standalone_journal_access(self.database)
  let reads = Some(operations.reads)
  let tip = Ref(None)
  self.with_effect_ledger_write(tip, claim.locator.cid, operations, write => {
    let record = match
      self.retained(request, reads~, ledger_write=Some(write)) {
      Ok(Some(record)) => record
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    guard record.checkpoint is Some(checkpoint) &&
      checkpoint.verified_wire is Some(_) &&
      checkpoint.resume_intent_id is Some(_) &&
      write.progress is Some(progress) &&
      table.dispatched_set(progress, request, members) else {
      return Err(Checkpoint(NeedsOriginalContinuation))
    }
    let dispatch = match
      self.effect_row_observation_from_retained(
        record,
        claim.locator.cid,
        progress~,
      ) {
      Ok(Some(original)) => { ..original, ledger_tip: tip, }
      Ok(None) => return Err(Checkpoint(NeedsOriginalContinuation))
      Err(issue) => return Err(issue)
    }
    match
      require_client_effect_receipt_binding(
        record,
        dispatch,
        table.preview,
        table.member_index,
        0,
        claim.locator,
        claim.key,
        table.operation.cid,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let saved = match
      read_client_effect_response_record(
        self.database,
        request,
        dispatch.dispatching.cid,
        reads~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match saved {
      Some(response) => {
        guard progress.confirms_response(
          dispatch.dispatching,
          response.metadata,
        ) else {
          return Err(CustodyLost)
        }
        if response.body.length() > max_bytes {
          return Err(Physical(@sqlite.BodyTooLarge))
        }
        client_effect_saved_http_response(response).map(value => {
          (dispatch, Some(value))
        })
      }
      None => {
        guard progress.response_pending(dispatch.dispatching) &&
          progress.head(claim.locator.cid) is Some(head) &&
          (head.state is @effect.Dispatching || head.state is @effect.Unknown) else {
          return Err(CustodyLost)
        }
        Ok((dispatch, None))
      }
    }
  })
}

///|
/// Reconcile one complete operation, including a typed empty input. Only the
/// immutable request is lent to the reader. A missing original stays unknown.
/// The connector decodes the physical response before common receipt admission.
/// Only a newly observed, authorized, validated response can enter the Journal.
pub async fn NativeClientRunJournal::reconcile_table_operation(
  self : Self,
  request : @host.ClientRequestIdentity,
  table : NativeClientTableApplication,
  members : FixedArray[FixedArray[@host.ClientEffectDispatchClaim]],
  installed_catalog_cid : String,
  limits : @checkpoint.WireLimits,
  current : (@effect.TableOperation) -> Bool,
  lookup : async (@effect.TableOperation) -> Result[
    @journal.NativeEffectSavedResponse?,
    NativeClientRunJournalIssue,
  ] noraise,
  project : (@journal.NativeEffectSavedResponse) -> Result[
    String,
    NativeClientRunJournalIssue,
  ],
) -> Result[
  (@publication.PublicationContract, @effect.EffectLedgerEntry)?,
  NativeClientRunJournalIssue,
] noraise {
  let operation = table.operation
  guard operation.catalog_cid == installed_catalog_cid &&
    operation.scope_cid == @host.client_request_scope_cid(request) &&
    members.get(table.member_index) is Some([claim]) &&
    claim.basis.canonical_request_cid == operation.cid else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let bound = limits.max_wire_bytes
  if bound > native_client_effect_storage_profile.response_bytes ||
    !@effect.valid_table_commit_limits(
      bound,
      limits.max_nodes,
      limits.max_depth,
    ) {
    return Err(CapacityExceeded)
  }
  if !current(operation) {
    return Err(AuthorizationDenied)
  }
  let (dispatch, saved) = match
    self.table_attempt(request, table, claim, members, bound) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current(operation) {
    return Err(AuthorizationDenied)
  }
  let response = match saved {
    Some(response) => response
    None => {
      let observed = lookup(operation)
      if !current(operation) {
        return Err(AuthorizationDenied)
      }
      match observed {
        Ok(Some(value)) => value
        Ok(None) => return Ok(None)
        Err(issue) => return Err(issue)
      }
    }
  }
  if response.body.length() > bound {
    return Err(CapacityExceeded)
  }
  let logical = match project(response) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let outcome = match (table.outcome)(logical, response.status_code, limits) {
    Ok(value) => value
    Err(_) => return Err(Checkpoint(InvalidMaterial))
  }
  if saved is None {
    if !current(operation) {
      return Err(AuthorizationDenied)
    }
    match self.record_effect_row_response(dispatch, response, bound) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  self
  .record_effect_row_receipt(
    dispatch,
    table.preview,
    table.member_index,
    0,
    claim.locator,
    claim.key,
    operation.cid,
    outcome,
    () => current(operation),
    bound,
  )
  .map(value => Some(value))
}
