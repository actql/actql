///|
/// Only the mutation acknowledgement is inserted as a Journal record.
/// Metadata and target reads retain their own independent response bounds.
fn registered_effect_saved_response_limit() -> Int32 {
  Int32::min(
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    native_client_effect_storage_profile.response_bytes,
  )
}

///|
/// Admit the full reachable history once, before the first unsent row can
/// revalidate its physical target. Each later Write retains its own fence.
fn NativeLocalEffectResumeOriginal::preflight_registered_effect_ledger(
  self : Self,
  operation : NativeLocalStoreOperation,
  original : NativeLocalSavedEffectApprovalOriginal,
  rows : Array[NativeRegisteredEffectRow],
  effect_ids : Array[String],
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard self.action is Some(Claimed(claim)) else {
    return Err(HostAttestationUnavailable)
  }
  let response_limit = registered_effect_saved_response_limit()
  if !rows
    .iter()
    .all(row => {
      let bytes = row.response_bytes()
      bytes > 0 && bytes <= response_limit
    }) {
    return Err(HostAttestationJournal(CapacityExceeded))
  }
  let capture = operation.receiver.capture
  self.with_approved_effect_read(
    () => {
      capture
      .with_original_journal_queries((host, queries) => {
        guard physical_equal(host.journal, claim.journal) else {
          return Err(Journal(CustodyLost))
        }
        let operations = queries.operation_access()
        let reads = Some(operations.reads)
        let now = @env.now().reinterpret_as_int64()
        host.journal
        .check_transaction_context(reads~)
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(_ => {
          if !self.authority_current() {
            return Err(Journal(AuthorizationDenied))
          }
          queries.with_original_journal_snapshot(operations.reads, () => {
            host.journal
            .check_registered_effect_ledger_extent(
              claim,
              now,
              original.manifest,
              effect_ids,
              rows.iter().map(row => row.ledger_item()),
              operations,
              (retained, execution, raw) => {
                queries
                .reserve_metadata_construction(
                  retained,
                  execution,
                  raw,
                  retain_output=false,
                )
                .map(_ => ())
              },
            )
            .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
          })
        })
      })
      .map_err(issue => {
        match issue {
          Journal(cause) => HostAttestationJournal(cause)
          _ => HostAttestationOriginal(issue)
        }
      })
    },
    controlled=operation,
  )
}

///|
fn NativeClientRunJournal::check_registered_effect_ledger_extent(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  now : Int64,
  manifest : @publication.PublicationContract,
  effect_ids : Array[String],
  rows : Iter[@host.ClientRegisteredEffectLedgerRow],
  operations : NativeClientJournalOperationAccess,
  fund : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  match self.require_current_effect_resume_fence_locked(claim, now, reads~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let run = match self.retained(claim.request, reads~) {
    Ok(Some(record)) => record
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard run.checkpoint is Some(checkpoint) &&
    checkpoint.unknown_effects.is_empty() else {
    return Err(CustodyLost)
  }
  let growth = match
    @host.client_registered_effect_projected_ledger_entries(
      checkpoint.effect_ledger,
      rows,
    ) {
    Ok(growth) => growth
    Err(EffectDispatchCapacity) => return Err(CapacityExceeded)
    Err(_) => return Err(ChangedIntent)
  }
  confirm_effect_ledger_custody(self.database, run, reads~).bind(_ => {
    check_registered_effect_run_envelope(
      run, checkpoint, manifest, effect_ids, now, growth, fund,
    )
  })
}

///|
fn check_registered_effect_run_envelope(
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  manifest : @publication.PublicationContract,
  effect_ids : Array[String],
  now : Int64,
  growth : Int32,
  fund : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard checkpoint.resume_intent is Some(intent) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(CustodyLost)
  }
  let limits = native_checkpoint_limits()
  // The largest reconciliation partition can name every registered member.
  let mut bytes = 1024L
  for id in effect_ids {
    bytes += 3L + 6L * id.length().to_int64()
  }
  for name in checkpoint.declared_results {
    guard @encode.quoted_string_construction_extent(name) is Some((size, _)) else {
      return Err(Encoding)
    }
    bytes += 128L + 4L * size
  }
  let bytes = Int64::min(bytes, limits.max_wire_bytes.to_int64()).to_int()
  let nodes = 32 +
    12 * checkpoint.declared_results.length() +
    effect_ids.length()
  guard @local.installed_json_effect_response_construction_capacity(
      @execution.execution_capacity(0L, 0L).unwrap(),
      bytes,
      nodes,
      6,
    )
    is Some(construction) else {
    return Err(CapacityExceeded)
  }
  let retained = @execution.execution_capacity_retained_bytes(construction)
  let peak = @execution.execution_capacity_execution_bytes(construction)
  fund(retained, peak, peak).bind(_ => {
    let run_wire : @host.ClientRunJournalEncoding = {
      request: run.request,
      definition: run.definition,
      dispatch_reserved: run.dispatch_reserved,
      physical_start_claimed: run.physical_start_claimed,
      cancellation_head: run.cancellation_head,
      publication_binding: run.publication_binding,
      publication_policy_originals: run.publication_policy_originals,
      effect_material_originals: run.effect_material_originals,
      task_materials_cid: run.task_materials_cid,
      source_progress: run.source_progress,
      checkpoint: None,
      debug_park: run.debug_park,
    }
    // The longest lifecycle state spelling and both maximum admitted decimal
    // widths cover a subsequent cold claim's encoding without claiming it.
    let envelope = {
      ..checkpoint,
      updated_at: at,
      resume_intent: Some({
        ..intent,
        state: @checkpoint.ResumeCompleted,
        generation: 9007199254740991L,
        lease_expires_ms: 9007199254740991L,
      }),
    }
    let check = (candidate : NativeClientCheckpointRecord) => {
      @host.check_client_effect_companion_extent(
        run_wire,
        candidate,
        run.local_run_policy_originals,
        run.run_observation_originals,
        growth,
        (bytes, nodes, depth) => {
          guard native_metadata_string_writer_working(
              bytes,
              bytes.to_int64(),
              nodes,
              depth,
            )
            is Some((r, e, raw)) &&
            fund(r, e + retained, raw) is Ok(_) else {
            return Err(@host.CapacityExceeded)
          }
          Ok(())
        },
      ).map_err(issue => {
        match issue {
          CapacityExceeded => CapacityExceeded
          Encoding => Encoding
        }
      })
    }
    if check(envelope) is Err(issue) {
      return Err(issue)
    }
    // The revalidation envelope also covers Failed, Cancelled and the
    // original NeedsReconciliation state with the full member inventory.
    let unknown = effect_ids
    let revalidation = @checkpoint.issue_revalidation_failed_run_state(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      unknown,
      limits,
    ).bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    guard revalidation is Ok(state) else { return Err(CapacityExceeded) }
    if check({ ..envelope, state, unknown_effects: unknown, }) is Err(issue) {
      return Err(issue)
    }
    let succeeded = @publication.committed_run_state_projection_wire(
      run.definition,
      manifest,
      at,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    guard succeeded is Ok(wire) &&
      @checkpoint.admit_run_state_wire(wire, limits) is Ok(state) else {
      return Err(CapacityExceeded)
    }
    check({ ..envelope, state, })
  })
}
