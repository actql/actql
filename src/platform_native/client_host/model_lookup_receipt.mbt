///|
/// Both live Lookup writers and cold readers use the ordinal of the
/// acknowledged Run receipt for the private snapshot binding.
fn native_lookup_source_receipt_binding(
  definition : @publication.PublicationContract,
  ordinal : Int32,
) -> String {
  @publication.publication_contract_identity(definition) +
  "/" +
  ordinal.to_string()
}

///|
priv enum NativeLookupEvidenceIssue {
  SourceBinding(String)
  SourceProof(String, @host.ClientKeyedRequestIssue)
}

///|
priv suberror NativeLookupPlanRefusal {
  RequestPlan(String, @host.ClientKeyedRequestIssue)
}

///|
priv enum NativeLookupSchedule {
  ObserveLookup(() -> String)
  ReconstructLookup
}

///|
/// Finish under the caller's original Read. The checked physical SourceView
/// and retained left relation supply the dependency originals.
fn finish_native_model_lookup_publication(
  lookup : @host.ClientKeyedLookupInput,
  clock : () -> String,
  physical_source : (String, String)?,
) -> Result[Unit, @host.ClientKeyedRequestIssue] {
  @host.finish_client_keyed_lookup_publication_input(
    lookup,
    16384,
    1024,
    20,
    retain_body=true,
    native_completion=Some({
      recorded_at: clock(),
      now_ms: native_file_monotonic_now(),
      physical_source,
    }),
  ).map(_ => ())
}

///|
priv struct NativeLookupPreparation {
  lookup : @host.ClientKeyedLookupInput
  request : @host.ClientRequestIdentity
  retention : @publication.PublicationContract
  issuer : String
  bounds : @infer.Limits
  record_bytes : Int32
}

///|
/// The exact Direct Source and its live or saved receipt come from the caller's
/// bound receiver. The caller already holds the original evidence Read.
fn NativeLookupPreparation::prepare_evidence(
  self : Self,
  definition : @publication.PublicationContract,
  source_count : Int32,
  source : (Int32) -> Result[
    (@host.ClientInferSourceOriginal, @host.ClientLookupSourceOrigin, String),
    NativeLookupEvidenceIssue,
  ],
) -> Result[
  (@publication.PublicationContract, String),
  NativeLookupEvidenceIssue,
] {
  let { lookup, request, retention, issuer, bounds: limits, record_bytes, } = self
  guard @publication.run_definition_lifetime(definition) is Some((started, _)) else {
    return Err(SourceBinding("LocalOriginalLookupSourceEvidenceUnavailable"))
  }
  // This lower bound belongs to the checked left input, even after another
  // Task obtains a newer Source in the same Run.
  let mut direct_completed = started
  if @host.prepare_client_keyed_native_left_identity(
      lookup,
      limits.identity.rows,
      limits.output_values,
      limits.identity.wire,
      limits.identity.logical_wire,
      limits.identity.schema,
      limits.identity.work,
      limits.identity.workspace,
    )
    is Err(issue) {
    return Err(SourceProof("LocalOriginalLookupLeftIdentityUnavailable", issue))
  }
  for index in 0..<source_count {
    let (original, received, observed_at) = match source(index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @publication.trusted_clock_not_before(Some(started), observed_at) else {
      return Err(SourceBinding("LocalOriginalLookupSourceEvidenceUnavailable"))
    }
    if observed_at > direct_completed {
      direct_completed = observed_at
    }
    if @host.prepare_client_keyed_native_source_evidence(
        lookup,
        index,
        original,
        received,
        request,
        retention,
        observed_at,
        limits.output_values,
        limits.identity.wire,
        limits.identity.logical_wire,
        limits.identity.schema,
        limits.identity.work,
        limits.identity.workspace,
        record_bytes,
        limits.identity.wire.max_nodes,
        limits.identity.wire.max_depth,
      )
      is Err(issue) {
      return Err(
        SourceProof("LocalOriginalLookupSourceEvidenceUnavailable", issue),
      )
    }
  }
  @host.prepare_client_keyed_native_left_relation(
    lookup,
    request,
    retention,
    issuer,
    record_bytes,
    limits.identity.wire.max_nodes,
    limits.identity.wire.max_depth,
  )
  .map(relation => (relation.response_retention, direct_completed))
  .map_err(issue => {
    SourceProof("LocalOriginalLookupLeftArtifactUnavailable", issue)
  })
}

///|
/// Enter and return the original execution loan at the plan start, each row,
/// and finalization. A refusal to enter or return stops before the next phase.
fn NativeLookupPreparation::prepare_requests(
  self : Self,
  profile : @publication.PublicationContract,
  schedule : NativeLookupSchedule,
  rows : Int32,
  in_execution : (() -> Unit raise Error) -> Unit raise Error,
) -> Unit raise Error {
  let { lookup, issuer, .. } = self
  in_execution(() => {
    let native_start = match schedule {
      ObserveLookup(clock) =>
        Some((clock(), native_file_monotonic_now(), issuer))
      ReconstructLookup => None
    }
    if @host.start_client_keyed_lookup_request_plan(
        lookup,
        native_read_profile=Some(profile),
        native_start~,
      )
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedPlanUnavailable", issue,
      )
    }
  })
  for row in 0..<rows {
    in_execution(() => {
      if @host.prepare_client_keyed_lookup_planned_request(lookup, row)
        is Err(issue) {
        raise NativeLookupPlanRefusal::RequestPlan(
          "LocalOriginalModelKeyedRequestUnavailable", issue,
        )
      }
    })
  }
  in_execution(() => {
    if @host.finish_client_keyed_lookup_request_plan(lookup, 16384, 1024, 20)
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedPlanUnavailable", issue,
      )
    }
    if @host.prepare_client_keyed_native_batch_plan(lookup, 16384, 1024, 20)
      is Err(issue) {
      raise NativeLookupPlanRefusal::RequestPlan(
        "LocalOriginalModelKeyedBatchPlanUnavailable", issue,
      )
    }
  })
}

///|
priv struct NativeSavedLookupReceipt {
  lookup : @host.ClientKeyedLookupInput
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  max_depth : Int32
  store : @publication_store.Store
  namespace_id : String
  authority : String
  receipt : NativeModelSourceBody
  direct_completed : String
  clock : () -> String
}

///|
priv suberror NativeSavedLookupRefusal {
  LookupBinding
  LookupCapacity
  LookupMetadata(@host.ClientKeyedRequestIssue)
  LookupJournal(NativeLocalAdoptionIssue)
  LookupAssembly(@host.ClientKeyedRequestIssue)
}

///|
priv enum NativeSavedLookupStep {
  PreparedLookup(@host.ClientLookupReconstruction)
  RestoredLookup
}

///|
type NativeSavedLookupPageRead = (
  @host.ClientLookupReconstruction,
  @execution.RetainedRowDecodeLimits,
) -> Result[Array[@host.ClientLookupOriginalPage], NativeLocalAdoptionIssue]

///|
/// Reconstruct the same signed holding and read its Journal pages once. Local
/// preparation can hold a Business loan, but reading pages must use the
/// caller's original Journal Read between the two preparation operations.
fn NativeSavedLookupReceipt::restore(
  self : Self,
  in_execution : (() -> NativeSavedLookupStep raise Error) -> NativeSavedLookupStep raise Error,
  read_pages : NativeSavedLookupPageRead,
  current : () -> Bool,
  resource : @values.ReferenceIssuer,
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> Unit raise Error {
  let { lookup, request, max_depth, receipt, direct_completed, clock, .. } = self
  let limits = native_saved_lookup_limits(max_depth)
  let fund = native_saved_lookup_funding(fund_capacity)
  let binding = self.require_binding(limits)
  let prepared = in_execution(() => {
    let wire = read_saved_lookup_wire(receipt.body, fund)
    match
      @host.prepare_client_model_lookup_reconstruction(
        lookup,
        binding,
        wire,
        request,
        direct_completed,
        clock(),
        limits,
        current,
        fund,
      ) {
      Ok(snapshot) => PreparedLookup(snapshot)
      Err(issue) => raise NativeSavedLookupRefusal::LookupMetadata(issue)
    }
  })
  guard prepared is PreparedLookup(snapshot) else {
    raise NativeSavedLookupRefusal::LookupBinding
  }
  let pages = match read_pages(snapshot, limits) {
    Ok(originals) => originals
    Err(issue) => raise NativeSavedLookupRefusal::LookupJournal(issue)
  }
  guard in_execution(() => {
      let content = self.content_issuer(limits, current, fund_capacity, retain)
      match
        @host.restore_client_model_lookup_capture(
          snapshot,
          pages,
          limits,
          @values.bind_reference_domains(resource, content),
          current,
          fund,
        ) {
        Ok(_) => RestoredLookup
        Err(issue) => raise NativeSavedLookupRefusal::LookupAssembly(issue)
      }
    })
    is RestoredLookup else {
    raise NativeSavedLookupRefusal::LookupBinding
  }
}

///|
fn native_saved_lookup_limits(
  max_depth : Int32,
) -> @execution.RetainedRowDecodeLimits {
  let limit = @publication.SourceCapture.limit()
  { max_bytes: limit, max_nodes: limit, max_text_bytes: limit, max_depth, }
}

///|
fn native_saved_lookup_funding(
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
) -> (Int32, Int32, Int32) -> Bool {
  (bytes, nodes, depth) => {
    @local.model_recovery_snapshot_capacity(bytes, nodes, depth) is Some(quote) &&
    fund_capacity(quote)
  }
}

///|
fn NativeSavedLookupReceipt::require_binding(
  self : Self,
  limits : @execution.RetainedRowDecodeLimits,
) -> String raise NativeSavedLookupRefusal {
  guard self.receipt.body.length() <= limits.max_bytes &&
    @strategy_view.checked_source_occurrence_address(
      @host.client_keyed_acquisition_check(
        @host.client_keyed_lookup_acquisition(self.lookup),
      ),
    ) ==
    Some(self.receipt.source.address) else {
    raise LookupBinding
  }
  native_lookup_source_receipt_binding(self.definition, self.receipt.ordinal)
}

///|
fn read_saved_lookup_wire(
  body : Bytes,
  fund : (Int32, Int32, Int32) -> Bool,
) -> String raise NativeSavedLookupRefusal {
  guard fund(body.length(), 1, 1) else { raise LookupCapacity }
  @utf8.decode(body) catch {
    _ => raise LookupBinding
  }
}

///|
fn NativeSavedLookupReceipt::content_issuer(
  self : Self,
  limits : @execution.RetainedRowDecodeLimits,
  current : () -> Bool,
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> @values.ReferenceIssuer {
  native_recovered_lookup_content_issuer(
    self.store,
    self.definition,
    self.namespace_id,
    self.authority,
    @host.client_request_authority_scope_cid(self.request),
    limits,
    current,
    fund_capacity,
    retain,
  )
}

///|
/// The saved installed Row capture carries the completed right relation.
/// Its Content is borrowed from the same Store as Native Lookup replay.
fn NativeSavedLookupReceipt::restore_effect(
  self : Self,
  current : () -> Bool,
  fund_capacity : (@execution.ExecutionCapacity) -> Bool,
  retain : (() -> Bool) -> Unit,
) -> Unit raise NativeSavedLookupRefusal {
  let limits = native_saved_lookup_limits(self.max_depth)
  let binding = self.require_binding(limits)
  let fund = native_saved_lookup_funding(fund_capacity)
  let wire = read_saved_lookup_wire(self.receipt.body, fund)
  let content = self.content_issuer(limits, current, fund_capacity, retain)
  match
    @host.restore_client_effect_keyed_source_capture(
      self.lookup,
      binding,
      wire,
      self.request,
      self.direct_completed,
      (self.clock)(),
      limits,
      content,
      current,
      fund,
    ) {
    Ok(_) => ()
    Err(issue) => raise LookupAssembly(issue)
  }
}
