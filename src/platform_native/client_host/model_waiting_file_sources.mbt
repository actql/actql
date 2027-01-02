///|
// The original request and every returned page were already recorded. Keep
// the existing Model Lookup snapshot on that occurrence's first receipt.
fn NativeClientRelationFileWork::seal_received_model_lookup(
  self : Self,
  model : NativeClientMockModelWork,
  entry : NativeBoundSourceStart,
  lookup : @host.ClientKeyedLookupInput,
  direct_completed : String,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientSourceWorkIssue,
] {
  guard self.run is Some(run) &&
    self.access.source.managed_file_owner() is Some(managed) &&
    @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) &&
    physical_equal(model.definition, self.definition) &&
    @host.client_keyed_lookup_native_completion(lookup) is Some(done) &&
    @publication.model_lookup_receipt_interval(done.receipt)
    is Some((_, completed)) else {
    return Err(FileWorkSourceBinding)
  }
  let ledger = @strategy.captured_dag_ledger(run)
  guard @resources.prepared_run_native_capacity(
      admission,
      self.prepared,
      ledger,
    )
    is Ok(basis) else {
    return Err(FileWorkControlQuote)
  }
  entry
  .seal_lookup(
    lookup,
    model.request,
    self.definition,
    model.lookup_entries.map(entries => entries[:]).unwrap_or([]),
    0,
    direct_completed,
    completed,
    (retained, working) => {
      guard @execution.execution_capacity(retained, working) is Some(capacity) else {
        return false
      }
      self.grow_publication_identity(0L, capacity, basis=Some(basis)) is Ok(_)
    },
  )
  .map_err(issue => {
    match issue {
      Start(issue) => issue
      Store(issue) => Journal(PublicationObservation(issue))
      _ => FileWorkSourceBinding
    }
  })
}

///|
// Seal the actual source at its checked receiving slot while that Read is
// still retained by the Work. Reuse the normal Whole/Query evidence and
// snapshot issuers so the body can later be decoded by the same receiver.
fn NativeClientRelationFileWork::seal_received_file_source(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  slot : @local.ClientInstalledPendingSourceSlot,
  opened : NativeRelationSourceCapture,
  started : String,
  completed : String,
  model_source_bindings~ : Int32,
) -> Result[
  (
    @publication_store.NativeModelWaitingSourceCapture,
    @host.ClientInferSourceReceipt,
  ),
  NativeClientSourceWorkIssue,
] {
  let request = self.start.request()
  let index = slot.occurrence
  guard self.run is Some(run) &&
    @local.installed_managed_capture_plan(managed, self.prepared, request)
    is Ok(plan) &&
    @local.installed_managed_source_occurrence(
      managed,
      self.prepared,
      request,
      index,
    )
    is Ok((_, _, task)) &&
    task == slot.task &&
    !self.source_receipts.contains(index) else {
    return Err(FileWorkSourceBinding)
  }
  let ledger = @strategy.captured_dag_ledger(run)
  let input = match opened.original_input(ledger) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let max_wire_bytes = 65536
  guard @host.client_protocol_metadata_construction_bytes(
      max_wire_bytes,
      8192L,
      copies=6,
    )
    is Some((metadata, _)) &&
    @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      request,
    )
    is Some(admission) &&
    @resources.prepared_run_native_capacity(admission, self.prepared, ledger)
    is Ok(basis) else {
    return Err(FileWorkControlQuote)
  }
  let scope = @host.client_request_authority_scope_cid(request)
  let binding = @publication.publication_contract_identity(self.definition) +
    "/" +
    index.to_string()
  let mut retained = 0L
  let keep = (additional, working) => {
    guard @execution.checked_preparation_add_product(retained, additional, 1L)
      is Some(total) &&
      @execution.checked_preparation_add_product(retained, working, 1L)
      is Some(peak) &&
      @execution.execution_capacity(total, peak) is Some(capacity) &&
      self.grow_publication_identity(metadata, capacity, basis=Some(basis))
      is Ok(_) else {
      return false
    }
    retained = total
    true
  }
  let (captured, proof) = if @local.prepared_installed_managed_whole_source_capacity(
      plan, index,
    )
    is Some(capacity) {
    guard opened is RowCapture(captured) else {
      return Err(FileWorkSourceBinding)
    }
    let acquisition = @local.installed_whole_source_acquisition(capacity)
    let original = @local.installed_whole_source_original(capacity)
    let (identity, logical) = match
      self.whole_input_identity(
        input,
        metadata,
        acquisition,
        original,
        task,
        @local.installed_whole_source_dependency_body_limit(capacity),
        model_source_bindings~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let observed = match
      issue_live_whole_file_source_evidence(
        acquisition, captured, identity, logical, scope, completed,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    (
      prepare_whole_model_waiting_source_capture(
        input,
        capacity,
        binding,
        observed,
        logical,
        started,
        completed,
        bytes => keep(0L, bytes),
        bytes => keep(bytes, bytes),
      ),
      @host.ClientInferSourceReceipt::{
        source: input,
        identity,
        original: @host.Whole(original),
        logical,
        evidence: observed,
      },
    )
  } else {
    guard @local.installed_managed_publication_limits(
        managed,
        self.prepared,
        max_wire_bytes,
      )
      is Some(limits) else {
      return Err(FileWorkSourceBinding)
    }
    let (identity, requirement, logical, observed) = match
      self.query_file_source_evidence(
        plan,
        run,
        index,
        task,
        opened,
        input,
        metadata,
        scope,
        completed,
        limits,
        model_source_bindings~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    (
      prepare_query_model_waiting_source_capture(
        input,
        requirement,
        binding,
        observed,
        logical,
        started,
        completed,
        fund_export=keep,
        fund_wire=keep,
      ),
      @host.ClientInferSourceReceipt::{
        source: input,
        identity,
        original: @host.Query(requirement),
        logical,
        evidence: observed,
      },
    )
  }
  let saved = captured.map_err(issue => {
    match issue {
      Start(issue) => issue
      SourceCapture(issue) => RestoredSourceCapture(issue)
      Store(issue) => Journal(PublicationObservation(issue))
      _ => FileWorkSourceBinding
    }
  })
  saved.bind(body => {
    self.retain_file_source_receipt_geometry(proof).map(_ => (body, proof))
  })
}

///|
// The body writer has finished. Only the actual identity and both evidence
// objects stay live for the receiving Tasks, before the journal can ACK them.
fn NativeClientRelationFileWork::retain_file_source_receipt_geometry(
  self : Self,
  receipt : @host.ClientInferSourceReceipt,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  let count = self.source_receipts.length().to_int64()
  guard @execution_query.captured_source_relation_identity_retained_capacity(
      receipt.identity,
    )
    is Some(identity) &&
    @publication.run_evidence_value_wire_usage(receipt.evidence)
    is Some((source_bytes, source_nodes, _)) &&
    @publication.run_evidence_value_wire_usage(receipt.logical)
    is Some((logical_bytes, logical_nodes, _)) &&
    @host.client_protocol_metadata_construction_bytes(
      source_bytes,
      source_nodes.to_int64(),
    )
    is Some((source, _)) &&
    @host.client_protocol_metadata_construction_bytes(
      logical_bytes,
      logical_nodes.to_int64(),
    )
    is Some((logical, _)) &&
    @host.client_source_receipt_inventory_controls(count + 1L).bind(
      @execution.preparation_representation_cost,
    )
    is Some(next) &&
    @host.client_source_receipt_inventory_controls(count).bind(
      @execution.preparation_representation_cost,
    )
    is Some(previous) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(identity),
      source,
      1L,
    )
    is Some(data) &&
    @execution.checked_preparation_add_product(data, logical, 1L) is Some(data) &&
    @execution.checked_preparation_add_product(
      data,
      if count == 0L {
        next
      } else {
        next - previous
      },
      1L,
    )
    is Some(bytes) else {
    return Err(FileWorkControlQuote)
  }
  self.reserve_source_growth(bytes)
}

///|
fn prepare_whole_model_waiting_source_capture(
  source : @execution_query.CapturedInputSource,
  capacity : @local.ClientInstalledWholeSourceCapacity,
  binding : String,
  observation : @publication.RunEvidenceValue,
  logical : @publication.RunEvidenceValue,
  started : String,
  completed : String,
  fund_construction : (Int64) -> Bool,
  fund_retention : (Int64) -> Bool,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientMockModelIssue,
] {
  match
    @local.capture_client_whole_source_snapshot(
      source, capacity, binding, observation, logical, started, completed, fund_construction,
    ) {
    Err(issue) => Err(SourceCapture(issue))
    Ok(body) => {
      guard fund_retention(body.length().to_int64()) else {
        return Err(Start(FileWorkControlQuote))
      }
      @publication_store.prepare_native_model_waiting_source_capture(body).map_err(issue => {
          NativeClientMockModelIssue::Store(issue)
        },
      )
    }
  }
}
