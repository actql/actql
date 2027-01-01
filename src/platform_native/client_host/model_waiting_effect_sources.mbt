///|
/// Retain the same installed acquisitions on the Model checkpoint's
/// existing Source holdings. This read never enters a provider or reads a new
/// Result. Source and logical evidence remain bound to the checked occurrence.
fn NativeLocalFileEffectWork::capture_waiting_effect_query_sources(
  self : Self,
  work : NativeClientMockModelWork,
  run : @local.ClientInstalledManagedRun,
  direct : @host.ClientDirectAcquisitionOccurrences,
  started : String,
  completed : String,
) -> Result[
  Array[@publication_store.NativeModelWaitingSourceCapture],
  NativeClientMockModelIssue,
] {
  let journal = work.capture
  let prepared = self._retained_prepared
  let request = self.first.request
  let originals = self.acquisition.input_originals
  let rows = self.acquisition.captured_inputs
  let count = rows.length()
  let plan = self._retained_plan
  guard self.model_read is Some(held) &&
    originals.length() == count &&
    count == held.captures.length() &&
    count == held.identities.length() &&
    count == held.observations.length() &&
    count == held.logicals.length() &&
    @host.client_direct_acquisition_occurrence_count(direct) == count &&
    self.read_lifetime.is_live() &&
    @local.installed_effect_source_acquisition_ledger(run, prepared, request)
    is Ok(ledger) else {
    return Err(ForeignOriginal)
  }
  let total = count + self.model_lookups.length()
  guard @execution.preparation_array_representation(1L, total.to_int64(), true)
    is Some(array) &&
    @execution.preparation_representation_cost(array) is Some(controls) &&
    journal.fund_saved_result_read_metadata(controls, controls) else {
    return Err(Start(FileWorkControlQuote))
  }
  let captures = Array(capacity=total)
  let domain = @publication.publication_contract_identity(self.first.definition)
  for index, source in held.captures {
    guard @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((_, _, task)) &&
      @rows.row_captured_input_source(rows[index]) is Some(physical) &&
      physical_equal(physical, source) &&
      @execution_query.captured_source_relation_identity_matches_source(
        held.identities[index],
        source,
      ) else {
      return Err(ForeignOriginal)
    }
    match
      prepare_effect_waiting_source_capture(
        journal,
        run,
        prepared,
        request,
        plan,
        ledger,
        index,
        task,
        rows[index],
        originals[index],
        source,
        domain + "/" + index.to_string(),
        held.observations[index],
        held.logicals[index],
        started,
        completed,
      ) {
      Ok(capture) => captures.push(capture)
      Err(issue) => return Err(issue)
    }
  }
  let mut previous = 0
  for offset, item in self.model_lookups {
    guard item.holding.val is Some(lookup) &&
      item.entries is Some((owner, start, end)) &&
      physical_equal(owner.capture, work.capture) &&
      physical_equal(owner.definition, work.definition) &&
      owner.request == work.request &&
      owner.first_start is Some(_) &&
      owner.lookup_entries is Some(entries) &&
      (offset + 1 < self.model_lookups.length() || end == entries.length()) &&
      start == previous &&
      end >= start else {
      return Err(ForeignOriginal)
    }
    match
      owner.prepare_waiting_lookup_capture(
        lookup,
        start,
        end,
        domain + "/" + (count + offset).to_string(),
        completed,
        held.completed_at,
        (retained, execution) => {
          journal.fund_saved_result_read_metadata(retained, execution)
        },
      ) {
      Ok(capture) => captures.push(capture)
      Err(issue) => return Err(issue)
    }
    previous = end
  }
  Ok(captures)
}

///|
/// Persist the actual acquired Source before waiting. Model approval and
/// Source approval use the same original receipt and capacity-backed codec.
fn prepare_effect_waiting_source_capture(
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientEffectComputation,
  request : @host.ClientRequestIdentity,
  plan : @local.ClientInstalledEffectManagedPlan,
  ledger : @resources.Ledger,
  index : Int32,
  task : Int32,
  row : @rows.RowCapturedInput,
  original : NativeLocalFileEffectSourceOriginal,
  source : @execution_query.CapturedInputSource,
  binding : String,
  observation : @publication.RunEvidenceValue,
  logical : @publication.RunEvidenceValue,
  started : String,
  completed : String,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientMockModelIssue,
] {
  let requirement = match original {
    BorrowedQueryEffectInput(_, requirement) => {
      guard @rows.row_captured_query_matches(row, ledger, task, requirement) &&
        @local.installed_effect_managed_registered_query_capture(
          run, prepared, request, index,
        )
        is Ok((selected, _)) &&
        physical_equal(selected, requirement) else {
        return Err(ForeignOriginal)
      }
      requirement
    }
    WholeEffectInput(_, _) => {
      guard @local.prepared_installed_effect_managed_whole_source(plan, index)
        is Ok((_, _, capacity)) else {
        return Err(ForeignOriginal)
      }
      return prepare_whole_model_waiting_source_capture(
        source,
        capacity,
        binding,
        observation,
        logical,
        started,
        completed,
        bytes => journal.fund_saved_result_read_metadata(0L, bytes),
        bytes => {
          journal.fund_saved_result_read_metadata(
            bytes,
            bytes,
            retain_output=true,
          )
        },
      )
    }
    QueryEffectInput(_, _) => {
      guard @local.prepared_installed_effect_managed_source(plan, index)
        is Ok((_, requirement, _, _)) else {
        return Err(ForeignOriginal)
      }
      requirement
    }
  }
  prepare_query_model_waiting_source_capture(
    source,
    requirement,
    binding,
    observation,
    logical,
    started,
    completed,
    fund_export=(retained, working) => {
      journal.fund_saved_result_read_metadata(
        retained,
        working,
        retain_output=retained > 0L,
      )
    },
    fund_wire=(retained, working) => {
      journal.fund_saved_result_read_metadata(retained, working)
    },
  )
}

///|
/// Store the existing Query export and the original evidence bytes together in
/// one private Source holding. The model continuation signs the holding CID.
fn prepare_query_model_waiting_source_capture(
  source : @execution_query.CapturedInputSource,
  requirement : @planning.QueryRequirement,
  binding : String,
  evidence : @publication.RunEvidenceValue,
  logical : @publication.RunEvidenceValue,
  started : String,
  completed : String,
  fund_export~ : (Int64, Int64) -> Bool,
  fund_wire~ : (Int64, Int64) -> Bool,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientMockModelIssue,
] {
  let original = match
    @local.export_client_source_capture(
      source,
      requirement,
      binding,
      fund=Some(fund_export),
    ) {
    Ok(original) => original
    Err(issue) => return Err(SourceCapture(issue))
  }
  let rows = @local.client_source_capture_export_rows(original)
  let emit = fn(writer) raise {
    @encode.begin_object(writer)
    for
      (key, value) in [
        ("binding", @local.client_source_capture_export_binding(original)),
        ("completed_at", completed),
        ("descriptor", @local.client_source_capture_export_descriptor(original)),
        ("input_logical", @publication.run_evidence_value_json(logical)),
        (
          "requirement_cid",
          @local.client_source_capture_export_requirement(original),
        ),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "rows")
    @encode.begin_array(writer)
    for row in rows {
      @encode.string_value(writer, row)
    }
    @encode.end_array(writer)
    for
      (key, value) in [
        ("source_evidence", @publication.run_evidence_value_json(evidence)),
        ("started_at", started),
        ("version", @local.MODEL_QUERY_SOURCE_STORAGE_VERSION),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
  }
  let limit = @publication.SourceCapture.limit()
  let nodes = limit.min(20 + rows.length())
  try {
    let meter = @encode.measuring_writer(limit, nodes, 2)
    emit(meter)
    let bytes = @encode.finish_measurement(meter).to_int64()
    // The live exported rows and descriptor are already funded in this Read.
    if !fund_wire(bytes * 2L, bytes * 6L) {
      return Err(Start(FileWorkControlQuote))
    }
    let writer = @encode.writer(limit, nodes, 2)
    emit(writer)
    @publication_store.prepare_native_model_waiting_source_capture(
      @utf8.encode(@encode.finish(writer)),
    ).map_err(issue => Store(issue))
  } catch {
    _ => Err(Start(FileWorkControlQuote))
  }
}

///|
/// The authenticated holding from the waiting Model. Its row receiver and
/// checked Query must still be bound before it can supply Model input.
priv struct NativeWaitingModelQuerySource {
  binding : String
  requirement_cid : String
  descriptor : String
  rows : Array[String]
  evidence : String
  logical : String
  started : String
  completed : String
}

///|
fn read_waiting_model_query_source(
  body : Bytes,
  binding : String,
  max_rows : Int32,
  fund : (Int32, Int32, Int32) -> Result[Unit, @local.ClientSourceCaptureIssue],
) -> Result[NativeWaitingModelQuerySource, @local.ClientSourceCaptureIssue] {
  let maximum = @publication.SourceCapture.limit()
  guard max_rows >= 0 && body.length() > 0 && body.length() <= maximum else {
    return Err(BindingMismatch)
  }
  let nodes = Int64::min(max_rows.to_int64() + 20L, body.length().to_int64()).to_int()
  if fund(body.length(), nodes, 2) is Err(issue) {
    return Err(issue)
  }
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: maximum,
      max_nodes: nodes,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: nodes,
      max_depth: 2,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "binding", "completed_at", "descriptor", "input_logical", "requirement_cid",
      "rows", "source_evidence", "started_at", "version",
    ])
    is Ok(fields) &&
    epoch_text(fields, "version") ==
    Some(@local.MODEL_QUERY_SOURCE_STORAGE_VERSION) &&
    epoch_text(fields, "binding") == Some(binding) &&
    epoch_text(fields, "requirement_cid") is Some(requirement_cid) &&
    epoch_text(fields, "descriptor") is Some(descriptor) &&
    epoch_text(fields, "source_evidence") is Some(evidence) &&
    epoch_text(fields, "input_logical") is Some(logical) &&
    epoch_text(fields, "started_at") is Some(started) &&
    epoch_text(fields, "completed_at") is Some(completed) &&
    @values.timestamp_epoch_milliseconds(started) is Some(started_ms) &&
    @values.timestamp_epoch_milliseconds(completed) is Some(completed_ms) &&
    completed_ms >= started_ms &&
    @decode.lookup(fields, "rows") is Some(items) &&
    @decode.elements(items) is Ok(items) &&
    items.length() <= max_rows else {
    return Err(BindingMismatch)
  }
  let rows = Array(capacity=items.length())
  for item in items {
    guard @decode.text(item) is Ok(row) else { return Err(BindingMismatch) }
    rows.push(row)
  }
  Ok({
    binding,
    requirement_cid,
    descriptor,
    rows,
    evidence,
    logical,
    started,
    completed,
  })
}

///|
fn NativeLocalFileEffectWork::checked_model_effect_acquisitions(
  self : Self,
  run : @local.ClientInstalledManagedRun,
) -> Result[
  @host.ClientDirectAcquisitionOccurrences?,
  NativeClientMockModelIssue,
] {
  let prepared = self._retained_prepared
  let request = self.first.request
  guard @local.installed_effect_managed_operation_plan(run, prepared, request)
    is Ok(plan) &&
    physical_equal(plan, self._retained_plan) &&
    @local.prepared_installed_effect_source_occurrences(plan, prepared, request)
    is Ok(occurrences) else {
    return Err(ForeignOriginal)
  }
  if occurrences is None && !native_effect_has_no_source_acquisitions(prepared) {
    return Err(ForeignOriginal)
  }
  Ok(occurrences)
}

///|
fn NativeLocalFileEffectWork::save_effect_model_waiting(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  accepted : NativeClientSubmittedIntentRecord,
  policy : NativeLocalRunPolicyBinding,
  approval : NativeLocalModelApproval,
  started : String,
  completed : String,
  report : (Error) -> Unit,
  occurrences : @host.ClientDirectAcquisitionOccurrences?,
  previous~ : NativeClaimedModelResume? = None,
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  guard work.awaiting_model_approval() &&
    self.first._retained_models.any(selected => {
      physical_equal(selected.graph, work.graph)
    }) &&
    (match (self.resumed_model, previous) {
      (None, None) => work.resumption is None
      (Some((_, continuation)), Some(claim)) =>
        work.resumption
        is Some(
          { mode: WaitingSuccessor, owner: CheckpointOwner(original), .. },
        ) &&
        physical_equal(original, claim) &&
        continuation.works
        .iter()
        .drop(continuation.active + 1)
        .any(candidate => physical_equal(candidate, work))
      _ => false
    }) &&
    physical_equal(work.definition, self.first.definition) &&
    work.request == self.first.request &&
    operation.receiver.run_stop_after_return is None &&
    run_observation_store_binding(store, work.namespace_id) is Ok(store_binding) else {
    return Err(@local.Fenced)
  }
  // Only a delegated invocation needs a replayable holding. The direct
  // acquisition list cannot attest a keyed lookup on a subsequent Read.
  guard effect_model_resume_inputs_match(self.first.materials, work.compiled) else {
    return Err(@local.UnsupportedGraph)
  }
  let model_issue = issue => {
    report(
      NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelExecutionUnavailable", issue,
      ),
    )
    @local.Fenced
  }
  let journal_issue = issue => {
    report(NativeLocalFileEffectModelIssue::Retention(issue))
    @local.Fenced
  }
  let (_, connection) = policy.subjects()
  let journal = work.capture
  work
  .save_scheduled_model_waiting(
    operation,
    store,
    accepted,
    connection,
    approval,
    () => {
      guard self.read_lifetime.is_live() else {
        return Err(model_issue(ForeignOriginal))
      }
      if previous is Some(claim) {
        let count = match occurrences {
          None => 0
          Some(direct) =>
            @host.client_direct_acquisition_occurrence_count(direct)
        }
        let total = claim.source_captures().length()
        guard self.acquisition.restored_queries.length() == count &&
          effect_model_capture_count_matches(self.first.materials, count, total) else {
          return Err(model_issue(ForeignOriginal))
        }
        if total == 0 {
          return Ok([])
        }
        guard @execution.preparation_array_representation(
            1L,
            total.to_int64(),
            true,
          )
          is Some(array) &&
          @execution.preparation_representation_cost(array) is Some(controls) &&
          journal.fund_saved_result_read_metadata(controls, controls) else {
          return Err(model_issue(Start(FileWorkControlQuote)))
        }
        return prepare_restored_model_waiting_source_captures(
          claim.source_captures(),
          total,
        ).map_err(model_issue)
      }
      match occurrences {
        None => Ok([])
        Some(direct) =>
          self
          .capture_waiting_effect_query_sources(
            work, run, direct, started, completed,
          )
          .map_err(model_issue)
      }
    },
    model_issue,
    issue => {
      report(NativeLocalDirectFileEffectIssue::Store(issue))
      @local.Fenced
    },
    journal_issue,
    in_original_read=true,
    previous~,
  )
  .bind(waiting => {
    operation.receiver.run_stop_after_return = Some(() => {
      journal.retain_waiting_checkpoint_stop_after_return(
        accepted.reference,
        {
          request: work.request,
          definition_cid: @publication.publication_contract_identity(
            work.definition,
          ),
          store_binding,
          revision: waiting.revision,
          checkpoint_cid: waiting.projection.0,
          state_wire: waiting.projection.2.wire,
          kind: @checkpoint.ModelInvocation,
          prior_waiting_revision: waiting.prior_waiting_revision,
        },
        policy.subjects(),
        policy.configured_https_write().map(pair => pair.1),
        self.acquisition.returned_source_credentials,
        configured_model_reviewer=work.waiting_model_reviewer(),
      )
    })
    Err(@local.ModelApprovalPending(waiting.projection.2.wire))
  })
}

///|
/// The last holding of a keyed prefix is signed with the Direct holdings.
/// Journal acknowledgements authorize no I/O. Require the actual original
/// slot for every receipt row, including the empty table.
fn NativeClientMockModelWork::prepare_waiting_lookup_capture(
  self : Self,
  lookup : @host.ClientKeyedLookupInput,
  start : Int32,
  end : Int32,
  binding : String,
  direct_completed : String,
  model_completed : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientMockModelIssue,
] {
  let entries = self.lookup_entries.map(entries => entries[:]).unwrap_or([])
  guard start >= 0 &&
    start <= end &&
    end <= entries.length() &&
    @host.client_keyed_lookup_native_completion(lookup) is Some(done) &&
    done.authority_scope_cid ==
    @host.client_request_authority_scope_cid(self.request) &&
    @publication.model_lookup_receipt_interval(done.receipt)
    is Some((started, recorded)) &&
    @publication.trusted_clock_not_before(Some(direct_completed), started) &&
    @publication.trusted_clock_not_before(Some(recorded), model_completed) &&
    @publication.model_lookup_attempt_original(done.receipt, end - start)
    is None else {
    return Err(ForeignOriginal)
  }
  for index in 0..<(end - start) {
    guard entries.get(start + index) is Some(entry) &&
      entry.activation is Recorded(_) &&
      entry.page_recorded &&
      entry.activation_revision is Some(_) &&
      @publication.model_lookup_attempt_original(done.receipt, index)
      is Some((slot, _, _)) &&
      slot == entry.slot_cid else {
      return Err(ForeignOriginal)
    }
  }
  let limit = @publication.SourceCapture.limit()
  try {
    let meter = @encode.measuring_writer(limit, limit, 3)
    guard @host.emit_client_model_lookup_capture(
      lookup, binding, model_completed, meter,
    ) else {
      return Err(ForeignOriginal)
    }
    let bytes = @encode.finish_measurement(meter)
    guard fund(bytes.to_int64(), 6L * bytes.to_int64()) else {
      return Err(Start(FileWorkControlQuote))
    }
    let writer = @encode.writer(limit, limit, 3)
    guard @host.emit_client_model_lookup_capture(
      lookup, binding, model_completed, writer,
    ) else {
      return Err(ForeignOriginal)
    }
    let body = @utf8.encode(@encode.finish(writer))
    guard body.length() == bytes else { return Err(ForeignOriginal) }
    @publication_store.prepare_native_model_waiting_source_capture(body).map_err(issue => {
        Store(issue)
      },
    )
  } catch {
    _ => Err(Start(FileWorkControlQuote))
  }
}
