///|
/// The owned result returned after the original Read, before the separately
/// acknowledged resume Write. Only the claim acknowledgement admits Entry.
priv struct NativeModelCheckpointResumeInput {
  request : @host.ClientRequestIdentity
  grant : @checkpoint.ModelInvocationGrant
  input : @host.ClientModelResumeInputOriginal
  source_captures : NativeModelSourceInventory
  inventory : NativeModelRecoveryInventory
  preceding : Array[NativeCompletedModelScope]
  approval : @host.ClientModelPredecessorApproval
}

///|
priv struct NativeModelSourceBody {
  ordinal : Int32
  source : NativeRunSourceReference
  body : Bytes
}

///|
/// Keep the authenticated inventory beside its materialized bodies. An
/// absent body does not by itself prove that the Source never started.
priv struct NativeModelSourceInventory {
  progress : @host.ClientRunSourceProgress
  received : Array[NativeModelSourceBody]
}

///|
priv enum NativeRestoredSourceOccurrence {
  UnopenedSource
  SavedSourceBody(NativeModelSourceBody)
}

///|
fn NativeModelSourceInventory::observe_source(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
) -> Result[NativeRestoredSourceOccurrence, NativeClientRunJournalIssue] {
  match self.progress.observe(address) {
    Ok(@host.NotStarted) => Ok(UnopenedSource)
    Ok(@host.Received(cid)) => {
      guard self.received
        .iter()
        .find_first(capture => {
          capture.source.address == address && capture.source.cid == cid
        })
        is Some(original) else {
        return Err(CustodyLost)
      }
      Ok(SavedSourceBody(original))
    }
    _ => Err(CustodyLost)
  }
}

///|
priv struct NativeCompletedModelScope {
  previous_approval : @host.ClientModelPredecessorApproval?
  provider_failure : @publication.BoundModelHttpFailure?
  input : @host.ClientModelResumeInputOriginal
  inventory : NativeModelRecoveryInventory
}

///|
fn empty_model_scope_completion_key(
  receipt : @host.ClientModelCapturedInputReceipt,
  scope : String,
) -> @host.ClientJournalPhysicalKey {
  {
    namespace_name: "client_model_empty_scope_originals",
    key: receipt.run_definition_cid + ":" + scope,
  }
}

///|
fn require_empty_model_scope_completion(
  receipt : @host.ClientModelCapturedInputReceipt,
  scope : String,
  read : (String, String, Int64) -> Result[
    @sqlite.NativeJournalValue,
    @sqlite.NativeSqliteIssue,
  ],
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let target = empty_model_scope_completion_key(receipt, scope)
  let row = match
    read(
      target.namespace_name,
      target.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    ) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
  guard fund(row.body.length(), 1, 1) else { return Err(CapacityExceeded) }
  guard row.revision == 0L && row.body == @utf8.encode(receipt.cid) else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
/// Reuse the Store receiver borrowed by the authenticated Checkpoint selector.
/// Its fixed input and attempt census both belong to that same Read.
fn read_native_model_checkpoint_resume_input(
  original : @host.ClientClosedModelCheckpointOriginal,
  checkpoint_cid : String,
  definition_cid : String,
  compiled : @host.ClientCompiledRun,
  store : @publication_store.Store,
  queries : NativeLocalJournalReadQueries,
  crypto : @crypto.Library,
  read_key : () -> Result[Bytes, NativeClientRunJournalIssue],
  at : String,
  maximum : Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[NativeModelCheckpointResumeInput, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  guard original.source_run() is Some(run) &&
    original.source_run_revisions() is Some(source_revisions) &&
    @publication.publication_contract_identity(run.definition) == definition_cid &&
    run.source_progress is Some(wire) else {
    return Err(CustodyLost)
  }
  let progress = match
    @host.read_client_run_source_progress_from_graph(
      wire,
      @host.prepared_client_graph(compiled.owner),
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      fund,
    ).map_err(native_source_progress_issue) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let operations = queries.operation_access()
  original
  .read_approved_input(
    checkpoint_cid,
    definition_cid,
    at,
    (artifact, limits) => {
      // Reading epoch custody uses the Journal. Acquire the key before
      // lending the publication Store, then return the Store before census.
      read_key().bind(key => {
        with_saved_model_read(store, operations.publication_read, read => {
          read_native_model_checkpoint_holding(
            read,
            artifact,
            run.definition,
            progress,
            source_revisions,
            limits,
            crypto,
            key,
            at,
            current,
            fund,
            fund_physical,
          ).bind(holding => {
            guard holding is Some(pair) else {
              return Err(PublicationObservation(Database(@sqlite.NotFound)))
            }
            Ok((pair.0, (pair.1.0, pair.1.1, key)))
          })
        })
      })
    },
    CustodyLost,
    issue => {
      match issue {
        @checkpoint.DecisionOutsideWindow =>
          NativeClientRunJournalIssue::Checkpoint(Expired)
        _ => CustodyLost
      }
    },
  )
  .bind(pair => {
    let (grant, (input, source_captures, key)) = pair
    guard current() else { return Err(CustodyLost) }
    let reads = operations.reads
    let approval_bytes = @resources.managed_record_placement(3L, 0L)
    if fund_native_saved_model_construction(
        reads, approval_bytes, approval_bytes, approval_bytes,
      )
      is Err(issue) {
      return Err(issue)
    }
    guard original.model_recovery_approval(grant, compiled) is Ok(approval) else {
      return Err(CustodyLost)
    }
    let boundary = @publication.model_invocation_scope_boundary(input.scope)
    guard @host.client_compiled_run_infers(compiled)
      .iter()
      .find_first(graph => {
        @host.client_infer_occurrence_coordinates(graph.occurrence).0.to_int64() ==
        boundary.task_index &&
        @host.client_infer_plan_graph_barrier_cid(graph) ==
        boundary.inference_barrier_cid
      })
      is Some(graph) &&
      @host.client_infer_occurrence_source_receipts(graph.occurrence)
      is Ok(required) else {
      return Err(CustodyLost)
    }
    match progress.verify_receipts(required) {
      Ok(_) => ()
      Err(issue) => return Err(native_source_progress_issue(issue))
    }
    read_native_model_recovery_inventory(
      input.scope,
      Some(approval.authority_cid),
      queries,
      operations,
      maximum,
      fund,
    ).bind(inventory => {
      read_completed_model_scopes(
        original, compiled, input, store, queries, operations, crypto, key, maximum,
        current, fund, fund_physical,
      ).bind(preceding => {
        if current() {
          Ok({
            request: original.request,
            grant,
            input,
            source_captures,
            inventory,
            preceding,
            approval,
          })
        } else {
          Err(AuthorizationDenied)
        }
      })
    })
  })
}

///|
/// Use the same occurrence coordinates as attachment, before the claim Write.
fn model_predecessor_barriers(
  compiled : @host.ClientCompiledRun,
  active : Int64,
  barrier : String,
) -> Map[Int64, String]? {
  let graphs = @host.client_compiled_run_infers(compiled)
  let preceding = Map([], capacity=graphs.length())
  let mut found = false
  for graph in graphs {
    let task = @host.client_infer_occurrence_coordinates(graph.occurrence).0.to_int64()
    if task == active {
      guard !found &&
        @host.client_infer_plan_graph_barrier_cid(graph) == barrier else {
        return None
      }
      found = true
    } else if task < active {
      guard !preceding.contains(task) else { return None }
      preceding[task] = @host.client_infer_plan_graph_barrier_cid(graph)
    }
  }
  if found {
    Some(preceding)
  } else {
    None
  }
}

///|
/// Restore completed predecessors from the exact Run's captured-input index
/// and its already settled Entry ordinals. This Read cannot grant dispatch.
fn read_completed_model_scopes(
  active_checkpoint : @host.ClientClosedModelCheckpointOriginal,
  compiled : @host.ClientCompiledRun,
  input : @host.ClientModelResumeInputOriginal,
  store : @publication_store.Store,
  queries : NativeLocalJournalReadQueries,
  operations : NativeClientJournalOperationAccess,
  crypto : @crypto.Library,
  key : Bytes,
  maximum : Int64,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[Array[NativeCompletedModelScope], NativeClientRunJournalIssue] {
  let active = @publication.model_invocation_scope_boundary(input.scope)
  guard model_predecessor_barriers(
      compiled,
      active.task_index,
      active.inference_barrier_cid,
    )
    is Some(preceding) else {
    return Err(CustodyLost)
  }
  if preceding.is_empty() {
    return Ok([])
  }
  let receipt = input.receipt
  let reads = operations.reads
  let (_, index) = match
    read_native_model_captured_input_scope_index(
      reads.read_bounded,
      receipt.run_definition_cid,
      (bytes, nodes, depth) => {
        if fund(bytes, nodes, depth) {
          Ok(())
        } else {
          Err(CapacityExceeded)
        }
      },
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Physical(@sqlite.NotFound))
    Err(issue) => return Err(issue)
  }
  let active_scope = @publication.model_invocation_scope_cid(input.scope)
  guard index.length() == preceding.length() + 1 else {
    return Err(CustodyLost)
  }
  let previous = with_saved_model_read(store, operations.publication_read, read => {
    let owned = Array(capacity=preceding.length())
    let mut retained = 0L
    for location in index {
      if location.scope_cid == active_scope {
        if location.input_cid != receipt.cid {
          return Err(CustodyLost)
        }
        continue
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      let original = @host.client_model_captured_input_receipt_from_cid(
        receipt.run_id,
        receipt.run_definition_cid,
        location.input_cid,
      )
      let bytes = match
        read.read_model_captured_input(original, crypto, key, bytes => {
          fund_physical(retained + bytes)
        }) {
        Ok(value) => value
        Err(issue) => return Err(PublicationObservation(issue))
      }
      let size = bytes.length()
      guard fund(size, size.min(100000), 64) &&
        @host.read_client_retained_model_input(
          bytes,
          location.scope_cid,
          original,
          current,
        )
        is Ok(saved) else {
        return Err(CustodyLost)
      }
      let task = @publication.model_invocation_scope_boundary(saved.scope)
      guard preceding.get(task.task_index) == Some(task.inference_barrier_cid) &&
        (
          @publication.model_invocation_scope_slot_count(saved.scope) != 0 ||
          saved.rows.is_empty()
        ) else {
        return Err(CustodyLost)
      }
      preceding.remove(task.task_index)
      retained += size.to_int64()
      owned.push(saved)
    }
    if preceding.is_empty() {
      Ok(owned)
    } else {
      Err(CustodyLost)
    }
  })
  previous.bind(previous => {
    let completed = Array(capacity=previous.length())
    for saved in previous {
      if @publication.model_invocation_scope_slot_count(saved.scope) == 0 {
        if require_empty_model_scope_completion(
            saved.receipt,
            @publication.model_invocation_scope_cid(saved.scope),
            reads.read_bounded,
            fund,
          )
          is Err(issue) {
          return Err(issue)
        }
      }
      match
        read_native_model_recovery_inventory(
          saved.scope,
          None,
          queries,
          operations,
          maximum,
          fund,
        ) {
        Ok(inventory) if inventory.is_complete() => {
          let previous_approval = match
            active_checkpoint.read_predecessor_approval(
              compiled,
              saved.scope,
              (table, key) => {
                client_journal_read(
                  queries.database,
                  table,
                  key,
                  reads=Some(reads),
                )
              },
              (bytes, nodes, depth) => {
                if fund(bytes, nodes, depth) {
                  Ok(())
                } else {
                  Err(NativeClientRunJournalIssue::CapacityExceeded)
                }
              },
              CustodyLost,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          completed.push({
            input: saved,
            inventory,
            provider_failure: None,
            previous_approval,
          })
        }
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
    }
    Ok(completed)
  })
}

///|
fn read_native_model_checkpoint_holding(
  read : @publication_store.NativePublicationRead,
  artifact : @checkpoint.SealedCheckpoint,
  definition : @publication.PublicationContract,
  progress : @host.ClientRunSourceProgress,
  source_revisions : (Int64, Int64),
  limits : @checkpoint.WireLimits,
  crypto : @crypto.Library,
  key : Bytes,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_physical : (Int64) -> Bool,
) -> Result[
  (
    @checkpoint.ModelCheckpointBinding,
    (@host.ClientModelResumeInputOriginal, NativeModelSourceInventory),
  )?,
  NativeClientRunJournalIssue,
] {
  read
  .read_invocation_waiting_holdings(artifact, crypto, key, fund_physical)
  .map_err(issue => PublicationObservation(issue))
  .bind(pair => {
    let (continuation, review) = pair
    let mut failed = None
    match
      @host.read_client_model_resume_input(
        artifact,
        continuation,
        review,
        limits,
        at,
        current,
        fund,
        (receipt, _) => {
          match
            read.read_model_captured_input(receipt, crypto, key, fund_physical) {
            Ok(bytes) => Ok(bytes)
            Err(issue) => {
              failed = Some(issue)
              Err(@host.InvalidMaterial)
            }
          }
        },
      ) {
      Ok((binding, input, source_original)) =>
        read_native_waiting_source_bodies(
          read,
          definition,
          progress,
          source_revisions,
          source_original.source_captures(),
          crypto,
          key,
          fund_physical,
        ).map(bodies => Some((binding, (input, bodies))))
      // Only the captured input named by this waiting continuation may be absent.
      Err(_) if failed is Some(Database(@sqlite.NotFound)) => Ok(None)
      Err(_) =>
        Err(
          failed
          .map(issue => PublicationObservation(issue))
          .unwrap_or(CustodyLost),
        )
    }
  })
}

///|
/// The continuation commits to exactly the receipts at the original waiting
/// cut, in checked order. Later committed Sources still need their own bodies.
fn read_native_waiting_source_bodies(
  read : @publication_store.NativePublicationRead,
  definition : @publication.PublicationContract,
  progress : @host.ClientRunSourceProgress,
  revisions : (Int64, Int64),
  signed : ArrayView[String],
  crypto : @crypto.Library,
  key : Bytes,
  fund_physical : (Int64) -> Bool,
) -> Result[NativeModelSourceInventory, NativeClientRunJournalIssue] {
  let (waiting_revision, current_revision) = revisions
  guard progress.checkpoint_source_captures(waiting_revision, current_revision)
    is Ok(original) &&
    signed == original[:] else {
    return Err(CustodyLost)
  }
  read_native_run_source_bodies(
    read, definition, progress, crypto, key, fund_physical,
  )
}

///|
/// Restore the exact original positions. An unopened position cannot have
/// acquired a body or a reservation, and uncertainty never opens a reader.
fn read_native_run_source_bodies(
  read : @publication_store.NativePublicationRead,
  definition : @publication.PublicationContract,
  progress : @host.ClientRunSourceProgress,
  crypto : @crypto.Library,
  key : Bytes,
  fund_physical : (Int64) -> Bool,
) -> Result[NativeModelSourceInventory, NativeClientRunJournalIssue] {
  let mut retained = 0L
  let bodies = []
  for ordinal, entry in progress.occurrences() {
    let (address, position) = entry
    match position {
      @host.NotStarted | @host.ReceivedWithoutBody =>
        match read.require_unopened_source_slot(definition, ordinal) {
          Ok(_) => ()
          Err(issue) => return Err(PublicationObservation(issue))
        }
      @host.StartedUnconfirmed(_) => return Err(CustodyLost)
      @host.Received(cid) =>
        match
          read.read_captured_model_source(
            definition,
            ordinal,
            cid,
            crypto,
            key,
            bytes => fund_physical(retained + bytes),
          ) {
          Ok(body) => {
            retained += body.length().to_int64()
            bodies.push({ ordinal, source: { address, cid, }, body, })
          }
          Err(issue) => return Err(PublicationObservation(issue))
        }
    }
  }
  progress
  .verify_receipt_bodies(
    bodies.iter().map(capture => (capture.source.address, capture.source.cid)),
  )
  .map_err(native_source_progress_issue)
  .map(_ => { progress, received: bodies, })
}

///|
/// Only a complete predecessor can borrow a recorded answer. The active
/// scope continues to use its own grant and Entry fence.
fn NativeCompletedModelScope::check_predecessor(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.inventory.is_complete() else { return Err(CustodyLost) }
  let current = match self.previous_approval {
    Some(previous) => previous.matches_account(self.input.scope, account, at)
    None => self.allows_initial_account(account, at)
  }
  if current {
    Ok(())
  } else {
    Err(AuthorizationDenied)
  }
}
