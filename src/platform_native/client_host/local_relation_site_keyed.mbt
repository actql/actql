///|
struct NativeLocalSiteKeyedPlan {
  acquisition : @host.ClientKeyedAcquisition
  source : String
  authority : NativeLocalSiteSourceAuthority
  resource : String
  declaration : @rows.RowDeclaration
  site : NativeLocalSiteSources
  limits : @rows.RowInputLimits
}

///|
fn native_local_site_keyed_selection(
  prepared : @host.PreparedClientProgram,
  catalog : NativeLocalInputCatalog,
) -> Result[
  (NativeLocalSiteKeyedPlan, NativeLocalInputSelection)?,
  NativeClientSourceWorkIssue,
] {
  match @host.select_client_installed_keyed_source(prepared) {
    Ok(None) => Ok(None)
    Err(AmbiguousKeyedJoin) => Err(InstalledRun(Unsupported))
    Err(issue) => Err(KeyedSource(Acquisition(issue)))
    Ok(Some(acquisition)) =>
      catalog.keyed_plan(acquisition).map(value => Some(value))
  }
}

///|
fn NativeLocalInputCatalog::keyed_plan(
  self : Self,
  acquisition : @host.ClientKeyedAcquisition,
) -> Result[
  (NativeLocalSiteKeyedPlan, NativeLocalInputSelection),
  NativeClientSourceWorkIssue,
] {
  match self.keyed_site(@host.client_keyed_acquisition_check(acquisition)) {
    KeyedSiteOpenable({ port: Some(site), .. }, selected) =>
      select_native_local_site_keyed_plan(site, acquisition).map(value => {
        (value, selected)
      })
    KeyedSiteUnsupported => Err(InstalledRun(Unsupported))
    KeyedSiteOpenable(_, _) | KeyedSiteUnresolved => Err(FileWorkSourceBinding)
  }
}

///|
priv enum NativeLocalKeyedSiteSelection[Owner] {
  KeyedSiteOpenable(InstalledView, Owner)
  KeyedSiteUnsupported
  KeyedSiteUnresolved
}

///|
// A description of an exact installed View can be used by Check. Starting
// the plan still needs the live port and its original Read.
fn[Owner] native_local_keyed_site(
  checked : @checked.SourceExecution,
  resolve : (String, String) -> Result[(InstalledView?, Owner), Unit],
) -> NativeLocalKeyedSiteSelection[Owner] {
  let subject = @checked.source_execution_subject(checked)
  guard @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
    return KeyedSiteUnresolved
  }
  match resolve(facts.source_ref, facts.source_contract_cid) {
    Ok((Some(view), owner)) => KeyedSiteOpenable(view, owner)
    Ok((None, _)) => KeyedSiteUnsupported
    Err(_) => KeyedSiteUnresolved
  }
}

///|
fn NativeLocalInputCatalog::keyed_site(
  self : Self,
  checked : @checked.SourceExecution,
) -> NativeLocalKeyedSiteSelection[NativeLocalInputSelection] {
  native_local_keyed_site(checked, (reference, cid) => {
    match self.resolve(reference, cid) {
      Some(selected) => Ok((selected.view, selected))
      None => Err(())
    }
  })
}

///|
/// The same adopted capability used to prepare the physical Source is
/// available to a semantic Check without opening a reader or creating a Run.
pub fn NativeLocalFileRun::checked_keyed_source_availability(
  self : Self,
  adopted : NativeLocalInstalledSources?,
  site : NativeLocalSiteInventory?,
) -> (@checked.CheckedProgram) -> Bool {
  program => {
    let catalog = self.input_catalog(self.declared_sources(), site, adopted)
    for index in 0..<@checked.source_execution_count(program) {
      guard @checked.source_execution_at(program, index) is Some(original) &&
        @checked.source_execution_kind(original) is @checked.KeyedRequest(_) else {
        continue
      }
      if !(catalog.keyed_site(original) is KeyedSiteOpenable(_, _)) {
        return false
      }
    }
    true
  }
}

///|
fn select_native_local_site_keyed_plan(
  site : NativeLocalSiteSources,
  acquisition : @host.ClientKeyedAcquisition,
) -> Result[NativeLocalSiteKeyedPlan, NativeClientSourceWorkIssue] {
  guard @host.client_keyed_acquisition_source_evidence_facts(acquisition)
    is Some(facts) &&
    installed_site_checked_profile(
      site,
      facts.source_ref,
      facts.source_contract_cid,
    )
    is Some(profile) else {
    return Err(FileWorkSourceBinding)
  }
  let subject = @checked.source_execution_subject(
    @host.client_keyed_acquisition_check(acquisition),
  )
  Ok({
    acquisition,
    source: facts.source_ref,
    authority: profile.source_authority(),
    resource: @sourceviews.declaration(subject.source).resource,
    declaration: profile.declaration,
    site,
    limits: profile.input_limits,
  })
}

///|
pub fn NativeLocalSiteKeyedRequest::row_acquisition(
  input : Self,
) -> Result[@rows.RowKeyedAcquisition, @rows.RowHostIssue] {
  guard @host.client_keyed_request_value(input.request, input.acquisition)
    is Some(original) else {
    return Err(InvalidState)
  }
  @rows.prepare_keyed_row_acquisition(
    @host.client_keyed_acquisition_owner(input.acquisition),
    @host.client_keyed_acquisition_facts(input.acquisition),
    original,
    input.declaration,
    @local.installed_keyed_row_limits(
      input.page_bytes,
      input.page_bytes,
      1000000,
    ),
    input_available=Some(() => {
      @host.client_keyed_request_matches_acquisition(
        input.request,
        input.acquisition,
      )
    }),
  )
}

///|
priv struct NativeLocalSiteContentCapture {
  publisher : NativeLocalPublisherBinding
  compiled : @host.ClientCompiledRun
  keyed : @host.ClientKeyedAcquisition
  request : @host.ClientKeyedRequest
  ledger : @resources.Ledger
  capacity : @resources.CapacityReservation
  limits : @values.ReferenceLimits
  current : () -> Bool
  mut custody : @publication_store.CapturedContentCustody?
  mut verified : @host.ClientCapturedContent?
}

///|
fn NativeLocalSiteContentCapture::close(self : Self) -> Bool {
  self.verified = None
  if self.custody is Some(original) {
    guard original.retry_cleanup() is Ok(true) else { return false }
    self.custody = None
  }
  !@resources.capacity_reservation_open(self.capacity) ||
  @resources.settle_capacity(self.ledger, self.capacity) is Ok(_)
}

///|
fn NativeLocalSiteContentCapture::accepts(self : Self, wire : String) -> Bool {
  guard self.verified is Some(candidate) && self.custody is Some(custody) else {
    return false
  }
  wire == @host.client_captured_content_wire(candidate) &&
  custody.matches_confirmed(@host.client_captured_content_candidate(candidate))
}

///|
fn NativeLocalSiteContentCapture::save(
  self : Self,
  bytes : Bytes,
  media : String,
  digest : String,
  subject : String,
  issuer : @values.ReferenceIssuer,
) -> Result[String, NativeLocalSourceReadFailure] {
  guard self.custody is None && (self.current)() else {
    return Err(SourceUnavailable)
  }
  let publisher = self.publisher
  let binding = match
    @host.local_keyed_captured_content_binding(
      publisher.definition,
      self.keyed,
      publisher.namespace_id,
      publisher.target_cid,
      @host.client_request_authority_scope_cid(publisher.request),
      subject,
    ) {
    Ok(value) => value
    Err(_) => return Err(SourceUnavailable)
  }
  let candidate = match
    @host.prepare_client_run_captured_content_with_binding(
      self.compiled,
      publisher.definition,
      self.keyed,
      self.request,
      binding,
      media,
      digest,
      bytes.length(),
      self.limits,
    ) {
    Ok(value) => value
    Err(_) => return Err(SourceUnavailable)
  }
  let original = @host.client_captured_content_candidate(candidate)
  let wire = @host.client_captured_content_wire(candidate)
  let chunk_bytes = Int32::min(65536, self.limits.max_bytes)
  guard @host.client_captured_content_holding_cid(candidate) is Some(holding) &&
    publisher.store.captured_content_custody_construction_inventory(
      chunk_bytes,
      candidate=Some(original),
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(store_bytes) &&
    @host.client_captured_content_workspace_capacity(
      self.limits.max_bytes,
      inventory_count=1,
      inventory_wire_units=Some(wire.length().to_int64()),
    )
    is Some((retained, execution)) &&
    @execution.checked_preparation_add_product(retained, store_bytes, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(execution, store_bytes, 1L)
    is Some(execution) &&
    @resources.grow_capacity_reservation(
      self.ledger,
      self.capacity,
      retained,
      execution,
    )
    is Ok(_) else {
    return Err(SourceUnavailable)
  }
  let custody = match
    publisher.store.prepare_captured_content_custody(original, holding) {
    Ok(value) => value
    Err(_) => return Err(SourceUnavailable)
  }
  // Own the exact child before persist. An uncertain return never writes or
  // confirms again through a replacement child.
  self.custody = Some(custody)
  match custody.persist(bytes) {
    Ok(_) => ()
    Err(issue) => return Err(keyed_content_persist_failure(issue))
  }
  guard custody.confirm(chunk_bytes) is Ok(_) &&
    custody.retry_cleanup() is Ok(true) else {
    return Err(SourceUnavailable)
  }
  guard custody.retained_inventory() is Some(storage) &&
    @execution.preparation_representation_cost(storage) is Some(store_retained) &&
    @host.client_captured_content_workspace_capacity(
      Int32::max(1, wire.length()),
      inventory_count=1,
    )
    is Some((reference_retained, reference_execution)) &&
    @execution.checked_preparation_add_product(
      reference_retained, store_retained, 1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      reference_execution, store_retained, 1L,
    )
    is Some(execution) &&
    @resources.shrink_capacity_reservation(
      self.ledger,
      self.capacity,
      retained,
      execution,
    )
    is Ok(_) else {
    return Err(SourceUnavailable)
  }
  self.verified = Some(candidate)
  match @host.issue_client_captured_content(candidate, issuer, self.limits) {
    Ok(_) => Ok(wire)
    Err(_) => Err(SourceUnavailable)
  }
}

///|
fn keyed_content_persist_failure(
  issue : @publication_store.NativePublicationStoreIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    Database(CapacityExceeded) => FileContentStoreCapacity
    _ => SourceUnavailable
  }
}

///|
priv enum NativeLocalModelLookupReceipt {
  LiveLookupReceipt
  SavedLookupReceipt(NativeRecoveredWholeModelFiles, NativeClientMockModelWork)
}

///|
priv struct NativeLocalModelLookupOriginal {
  work : NativeClientMockModelWork
  retention : @publication.PublicationContract
  issuer : String
  plan : @local.ClientInstalledManagedCapturePlan
  receipt : NativeLocalModelLookupReceipt
}

///|
fn NativeLocalModelLookupOriginal::prepare(
  self : Self,
  lookup : @host.ClientKeyedLookupInput,
  captures : Array[@rows.RowCapturedInput],
  left_rows : Int32,
  publisher : NativeLocalPublisherBinding,
  file : NativeClientRelationFileWork,
) -> Result[NativeLocalModelLookupJournal, NativeClientSourceWorkIssue] {
  let work = self.work
  guard publisher.store.publication_record_byte_limit() is Some(record_bytes) &&
    @host.client_infer_plan_native_keyed_read_profile(work.graph)
    is Some(profile) &&
    @host.client_infer_plan_native_keyed_acquisition(work.graph) is Some(keyed) &&
    native_lookup_content_binding(
      work.definition,
      work.request,
      publisher.namespace_id,
      publisher.target_cid,
      keyed,
    )
    is Some(binding) else {
    return Err(FileWorkSourceBinding)
  }
  let preparation = NativeLookupPreparation::{
    lookup,
    request: work.request,
    retention: self.retention,
    issuer: self.issuer,
    bounds: work._retained_limits,
    record_bytes,
  }
  let schedule = match self.receipt {
    LiveLookupReceipt => ObserveLookup(work.current_time)
    SavedLookupReceipt(_, _) => ReconstructLookup
  }
  let binding_refusal : NativeLookupEvidenceIssue = SourceBinding(
    "LocalOriginalSourceCaptureUnavailable",
  )
  let result = preparation.prepare_evidence(
    work.definition,
    captures.length(),
    rank => {
      guard captures.get(rank) is Some(row) &&
        @host.client_keyed_native_source_index(lookup, rank) is Some(index) else {
        return Err(binding_refusal)
      }
      let (original, capture, observed_at) = match
        (file.source.capture)(index) {
        Ok(RowCapture(actual)) => {
          guard @rows.row_captured_input_live_capture(row) is Some(from_port) &&
            physical_equal(from_port, actual) &&
            file.source_receipts.get(index) is Some(proof) &&
            @rows.row_capture_source(actual) is Ok(source) &&
            physical_equal(source, proof.source) &&
            @canonical.object_field(
              @publication.run_evidence_value_data(proof.evidence),
              "observed_at",
            )
            is Some(@canonical.String(observed_at)) else {
            return Err(binding_refusal)
          }
          if @local.prepared_installed_managed_whole_source_capacity(
              self.plan,
              index,
            )
            is Some(whole) {
            (
              @host.Whole(@local.installed_whole_source_original(whole)),
              @host.LiveWhole(
                actual,
                @local.installed_whole_source_acquisition(whole),
              ),
              observed_at,
            )
          } else {
            guard @local.prepared_installed_managed_capture_acquisition(
                self.plan,
                index,
              )
              is Some(query) else {
              return Err(binding_refusal)
            }
            (
              @host.Query(@rows.row_acquisition_requirement(query)),
              @host.LiveQuery(actual, query),
              observed_at,
            )
          }
        }
        Ok(RestoredCapture(actual, saved)) => {
          let (evidence, logical, started, completed) = saved.wires()
          // Reborrowing creates a fresh RowCapturedInput wrapper over the same
          // live receiver. Match its nominal Source, which owns the original read.
          guard @local.accounted_client_source_capture_source(actual)
            is Some(original_source) &&
            @rows.row_captured_input_source(row) is Some(received_source) &&
            physical_equal(original_source, received_source) else {
            return Err(binding_refusal)
          }
          (
            saved.original(),
            @host.SavedInput(row, started, logical, evidence),
            completed,
          )
        }
        _ => return Err(binding_refusal)
      }
      Ok((original, capture, observed_at))
    },
  )
  let (response_retention, direct_completed) = match result {
    Err(SourceBinding(_)) => return Err(FileWorkSourceBinding)
    Err(SourceProof(_, issue)) => return Err(KeyedSource(issue))
    Ok(retention) => retention
  }
  preparation.prepare_requests(profile, schedule, left_rows, step => step()) catch {
    NativeLookupPlanRefusal::RequestPlan(_, issue) =>
      return Err(KeyedSource(issue))
    _ => return Err(FileWorkSourceBinding)
  }
  Ok({
    work,
    retention: response_retention,
    binding,
    protection: None,
    record_bytes,
    issuer: self.issuer,
    direct_completed,
  })
}

///|
priv struct NativeLocalModelLookupJournal {
  work : NativeClientMockModelWork
  retention : @publication.PublicationContract
  binding : String
  mut protection : @publication_store.NativeLookupRawProtection?
  record_bytes : Int32
  issuer : String
  direct_completed : String
}

///|
// A durable Lookup record must be made and handed back under the same
// checked Run Read. The connector itself runs outside this synchronous loan.
fn retain_lookup_journal_original(
  with_response_read : (() -> Unit) -> Bool,
  persist : () -> Result[Unit, NativeClientMockModelIssue],
) -> Bool {
  let mut persisted = false
  with_response_read(() => persisted = persist() is Ok(_)) && persisted
}

///|
async fn NativeClientRelationFileWork::receive_site_keyed_input(
  self : Self,
  plan : NativeLocalSiteKeyedPlan,
  publisher : NativeLocalPublisherBinding,
  left : @host.ClientKeyedLeftRead,
  captures : Array[@rows.RowCapturedInput],
  ledger : @resources.Ledger,
  quantum : Int32,
  current : () -> Bool,
  http_access : NativeLocalHttpSourceAccess,
  yield_turn : async () -> Bool noraise,
  retain_cleanup : (() -> Bool) -> Unit,
  model : NativeLocalModelLookupOriginal?,
  with_response_read : (() -> Unit) -> Bool,
) -> Result[@host.ClientKeyedLookupInput, NativeClientSourceWorkIssue] noraise {
  guard physical_equal(publisher.request, self.start.request()) &&
    self.run is Some(run) else {
    return Err(FileWorkSourceBinding)
  }
  let graph = @strategy.captured_dag_graph(run)
  guard @host.bound_client_keyed_source_port(plan.acquisition, graph)
    is Some((ordinal, _, decisions)) &&
    graph.source_receipt_requires_body(ordinal) is Ok(seal_body) else {
    return Err(FileWorkSourceBinding)
  }
  let sources = []
  for capture in captures {
    guard @rows.row_captured_input_source(capture) is Some(source) else {
      return Err(FileWorkSourceBinding)
    }
    sources.push(source)
  }
  let (lookup, left_rows) = match
    start_native_site_keyed_input(
      plan.limits,
      left,
      ledger,
      quantum,
      retain_cleanup,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let journal = if seal_body {
    guard model is Some(original) else { return Err(FileWorkSourceBinding) }
    match original.prepare(lookup, captures, left_rows, publisher, self) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  if journal is Some(original) && left_rows > 0 {
    let mut protection = None
    guard with_response_read(() => {
        let work = original.work
        if work.lookup_raw_key_in_original_read(publisher.store, self.start)
          is Ok(key) &&
          publisher.store.prepare_lookup_raw_protection(
            work.capture.crypto,
            key,
          )
          is Ok(value) {
          protection = Some(value)
        }
      }) &&
      protection is Some(value) else {
      return Err(FileWorkSourceBinding)
    }
    original.protection = Some(value)
  }
  // Every checked occurrence acknowledges entry before the physical read,
  // including a read-only Lookup whose receipt needs no retained body.
  guard current() else { return Err(FileWorkSourceBinding) }
  let entry = match
    self.access.enter_source_acquisition(self.start, decisions, ordinal) {
    Ok(value) => value
    Err(issue) => return Err(OriginalOperation(issue))
  }
  let bound_writer = journal.map(original => {
    (original, NativeLookupSourceWrite::{ start: self.start, entry, })
  })
  match
    drive_site_keyed_input(
      plan,
      self.compiled,
      publisher,
      captures.map(@rows.row_captured_input_original_read),
      sources,
      lookup,
      ledger,
      quantum,
      current,
      http_access,
      yield_turn,
      retain_cleanup,
      bound_writer,
      with_response_read~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @host.bind_client_keyed_response_read(
    plan.acquisition,
    lookup,
    with_response_read,
  ) else {
    return Err(FileWorkSourceBinding)
  }
  let capture = match journal {
    None => None
    Some(original) => {
      let physical_source = @host.client_keyed_acquisition_source_evidence_facts(
        plan.acquisition,
      ).bind(facts => {
        guard registered_native_model_content_origin(
            plan.declaration,
            plan.source,
            facts.source_contract_cid,
          )
          is Some((origin, _)) &&
          @host.client_infer_plan_native_keyed_read_profile(original.work.graph)
          is Some(profile) else {
          return None
        }
        origin.resolve_read_profile(profile).map(value => value.1)
      })
      if finish_native_model_lookup_publication(
          lookup,
          original.work.current_time,
          physical_source,
        )
        is Err(issue) {
        return Err(KeyedSource(issue))
      }
      match
        self.seal_received_model_lookup(
          original.work,
          entry,
          lookup,
          original.direct_completed,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
  }
  if self.access.save_source_receipt(
      self.start,
      decisions,
      { entry, capture, },
      publisher.store,
    )
    is Err(issue) {
    return Err(issue)
  }
  self.keyed_lookup = Some(lookup)
  Ok(lookup)
}

///|
fn start_native_site_keyed_input(
  limits : @rows.RowInputLimits,
  left : @host.ClientKeyedLeftRead,
  ledger : @resources.Ledger,
  quantum : Int32,
  retain_cleanup : (() -> Bool) -> Unit,
) -> Result[(@host.ClientKeyedLookupInput, Int32), NativeClientSourceWorkIssue] {
  let max_bytes = limits.page.max_bytes
  let left_rows = @host.client_keyed_left_read_rows(left).unwrap_or(0)
  let lookup = match
    @host.start_client_keyed_lookup_input(
      left,
      ledger,
      max_bytes,
      limits.retention.max_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(KeyedSource(issue))
  }
  retain_cleanup(() => {
    // Each retained cell was already charged by this lookup. The original
    // row count also covers the row containers and distinct response index.
    let work = @host.client_keyed_lookup_input_work(lookup) +
      left_rows.to_int64()
    let cleanup_quantum = Int64::min(
      2147483647L,
      Int64::max(quantum.to_int64(), work),
    ).to_int()
    @host.cleanup_client_keyed_lookup_input(lookup, cleanup_quantum) is Ok(true)
  })
  Ok((lookup, left_rows))
}

///|
fn native_lookup_resume_owner_matches(
  expected : NativeModelCompletionOwner,
  actual : NativeModelCompletionOwner,
) -> Bool {
  match (expected, actual) {
    (CheckpointOwner(a), CheckpointOwner(b)) => physical_equal(a, b)
    (SettledOwner(a), SettledOwner(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
/// The acquisition Work retains the checked Lookup. Only the uniquely
/// claimed Work on the same original Run can lend its Journal Read.
fn native_saved_lookup_read_work(
  acquisition : NativeClientMockModelWork,
  works : ArrayView[NativeClientMockModelWork],
  owner : NativeModelCompletionOwner,
  connection : String,
) -> NativeClientMockModelWork? {
  guard acquisition.resumption is Some(original) &&
    original.connection == connection &&
    native_lookup_resume_owner_matches(owner, original.owner) &&
    @host.client_request_identity_relation(acquisition.request, owner.request())
    is SameRequest else {
    return None
  }
  let mut selected = None
  for work in works {
    guard work.resumption
      is Some(
        { owner: current, mode: ClaimedModel, connection: active_connection, },
      ) &&
      native_lookup_resume_owner_matches(owner, current) else {
      continue
    }
    guard selected is None &&
      active_connection == connection &&
      physical_equal(work.capture, acquisition.capture) &&
      physical_equal(work.request, acquisition.request) &&
      physical_equal(work.definition, acquisition.definition) &&
      physical_equal(work.compiled, acquisition.compiled) &&
      work.principal == acquisition.principal &&
      work.namespace_id == acquisition.namespace_id else {
      return None
    }
    selected = Some(work)
  }
  selected
}

///|
fn NativeClientRelationFileWork::receive_saved_keyed_input(
  self : Self,
  plan : NativeLocalSiteKeyedPlan,
  publisher : NativeLocalPublisherBinding,
  left : @host.ClientKeyedLeftRead,
  captures : Array[@rows.RowCapturedInput],
  ledger : @resources.Ledger,
  quantum : Int32,
  model : NativeLocalModelLookupOriginal,
  current : () -> Bool,
  retain_cleanup : (() -> Bool) -> Unit,
) -> Result[@host.ClientKeyedLookupInput, NativeClientSourceWorkIssue] {
  let work = model.work
  guard model.receipt is SavedLookupReceipt(recovery, read_work) &&
    recovery.lookup is Some(saved) &&
    @strategy_view.checked_source_occurrence_address(
      @host.client_keyed_acquisition_check(plan.acquisition),
    ) ==
    Some(saved.source.address) &&
    physical_equal(publisher.request, self.start.request()) &&
    current() else {
    return Err(FileWorkSourceBinding)
  }
  let (lookup, left_rows) = match
    start_native_site_keyed_input(
      plan.limits,
      left,
      ledger,
      quantum,
      retain_cleanup,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let receipt = match
    model.prepare(lookup, captures, left_rows, publisher, self) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @host.client_keyed_acquisition_source_evidence_facts(plan.acquisition)
    is Some(facts) &&
    recovery.listings.content_origin(plan.source, facts.source_contract_cid)
    is Some(origin) &&
    physical_equal(origin.declaration, plan.declaration) else {
    return Err(FileWorkSourceBinding)
  }
  guard recovery.listings.select_lookup_listing(
      origin,
      @strategy.host_task_steps(0, captures.length()).map(rank => {
        @host.client_keyed_native_source_index(lookup, rank)
      }),
      index => {
        guard recovery.snapshots
          .get(index)
          .bind(saved => saved)
          .bind(saved => saved.source_view())
          is Some(view) else {
          return Err(())
        }
        Ok(Some(view))
      },
      work.request,
      current,
    )
    is Some((_, _, resource)) else {
    return Err(FileWorkSourceBinding)
  }
  guard self.access.source.managed_file_owner() is Some(managed) &&
    @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      work.request,
    )
    is Some(admission) &&
    @resources.prepared_run_native_dependency_funding(
      admission,
      self.prepared,
      ledger,
    )
    is Ok(backing) else {
    return Err(FileWorkControlQuote)
  }
  let original : NativeSavedLookupReceipt = {
    lookup,
    request: work.request,
    definition: work.definition,
    max_depth: work._retained_limits.identity.wire.max_depth,
    store: publisher.store,
    namespace_id: publisher.namespace_id,
    authority: publisher.target_cid,
    receipt: saved,
    direct_completed: receipt.direct_completed,
    clock: work.current_time,
  }
  original.restore(
    receive => receive(),
    (snapshot, limits) => {
      read_work.with_scheduled_model_original_read(
        self.access.base.operation,
        () => {
          read_work.read_model_lookup_pages(
            self.access.base.connection,
            snapshot,
            limits,
          )
        },
        journal_store_operation_issue,
      )
    },
    current,
    resource,
    quote => {
      backing.reserve(
        @execution.execution_capacity_retained_bytes(quote),
        @execution.execution_capacity_execution_bytes(quote),
      )
      is Ok(_)
    },
    retain_cleanup,
  ) catch {
    NativeSavedLookupRefusal::LookupMetadata(issue)
    | NativeSavedLookupRefusal::LookupAssembly(issue) =>
      return Err(KeyedSource(issue))
    NativeSavedLookupRefusal::LookupCapacity => return Err(FileWorkControlQuote)
    NativeSavedLookupRefusal::LookupJournal(issue) =>
      return Err(
        OriginalOperation(OriginalOperation(None, StoreOperationCapture(issue))),
      )
    _ => return Err(FileWorkSourceBinding)
  }
  self.keyed_lookup = Some(lookup)
  Ok(lookup)
}

///|
fn keyed_run_window_current(
  started : Int64,
  remaining : Int64,
  now : Int64,
) -> Bool {
  started >= 0L && now >= started && now - started < remaining
}

///|
fn keyed_run_window(
  definition : @publication.PublicationContract,
) -> () -> Bool {
  // Use one elapsed clock for the complete lookup. Opening the next body
  // does not renew the original Run's wall-clock deadline.
  let started = native_file_monotonic_now()
  guard @publication.run_definition_lifetime(definition) is Some((_, until)) &&
    @values.timestamp_epoch_milliseconds(until) is Some(run_until) &&
    @clock.read(false) is Ok(clock) &&
    clock.milliseconds() is Some(opened_at) &&
    opened_at >= 0L &&
    opened_at < run_until else {
    return () => false
  }
  let remaining = run_until - opened_at
  () => {
    keyed_run_window_current(started, remaining, native_file_monotonic_now())
  }
}

///|
async fn read_site_keyed_within_run(
  inside_run : () -> Bool,
  read : async () -> NativeLocalSiteKeyedOutcome noraise,
  retain_cleanup : (() -> Bool) -> Unit,
) -> Result[@rows.RowKeyedSourceCapture, NativeClientSourceWorkIssue] noraise {
  guard inside_run() else { return Err(SiteReadFailure(HttpDurationLimit)) }
  let observed = read()
  // A late response still belongs to this Read until its physical return.
  retain_cleanup(observed.close)
  let inside_run = inside_run()
  match (observed.capture, observed.failure) {
    (Some(original), _) if inside_run => Ok(original)
    (None, Some(issue)) if inside_run || !(issue is SourceUnavailable) =>
      Err(SiteReadFailure(issue))
    _ if !inside_run => Err(SiteReadFailure(HttpDurationLimit))
    _ => Err(Configuration)
  }
}

///|
// Both hosts start and own their own checked lookup. Drive each physical
// request under that lookup's bound response, content custody and return.
async fn drive_site_keyed_input(
  plan : NativeLocalSiteKeyedPlan,
  compiled : @host.ClientCompiledRun,
  publisher : NativeLocalPublisherBinding,
  reads : Array[@execution.SuppliedRelationRead?],
  sources : Array[@execution_query.CapturedInputSource],
  lookup : @host.ClientKeyedLookupInput,
  ledger : @resources.Ledger,
  quantum : Int32,
  current : () -> Bool,
  http_access : NativeLocalHttpSourceAccess,
  yield_turn : async () -> Bool noraise,
  retain_cleanup : (() -> Bool) -> Unit,
  journal : (NativeLocalModelLookupJournal, NativeLookupSourceWrite)?,
  with_response_read~ : (() -> Unit) -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] noraise {
  let limits = plan.limits
  let max_bytes = limits.page.max_bytes
  // The physical Read and its caller own authority for a new response and
  // the final capture. Assembling or reusing a retained response only
  // borrows that exact Read; it never reopens the connector.
  let inside_run = keyed_run_window(publisher.definition)
  while true {
    match
      @host.next_client_keyed_lookup_read(
        lookup,
        quantum,
        max_bytes,
        limits.page.max_nodes,
        limits.page.max_depth,
      ) {
      Ok(LookupFinished) => break
      Ok(LookupPlanProgress | LookupYield) =>
        if !yield_turn() {
          return Err(OriginalRunNotCurrent)
        }
      Err(issue) | Ok(LookupRequestFailed(issue)) =>
        return Err(KeyedSource(issue))
      Ok(LookupRead(request, index)) if index >= 0 =>
        match @host.reuse_client_keyed_lookup_response(lookup, request, index) {
          Ok(_) => ()
          Err(issue) => return Err(KeyedSource(issue))
        }
      Ok(LookupRead(request, _)) => {
        let raw = match journal {
          None => None
          Some((journal, source)) => {
            guard journal.protection is Some(protection) else {
              return Err(FileWorkSourceBinding)
            }
            let work = journal.work
            let clock = work.current_time
            let activation = match
              @host.prepare_client_keyed_native_activation(
                lookup,
                request,
                publisher.request,
                journal.issuer,
                clock(),
                native_file_monotonic_now(),
                16384,
                1024,
                20,
              ) {
              Ok(value) => value
              Err(issue) => return Err(KeyedSource(issue))
            }
            guard retain_lookup_journal_original(with_response_read, () => {
              work.persist_lookup_activation_for_graph(
                activation,
                work.graph,
                source,
              )
            }) else {
              return Err(FileWorkSourceBinding)
            }
            Some(NativeLocalLookupResponseOriginal::{
              work,
              source,
              request,
              retention: journal.retention,
              binding: journal.binding,
              store: publisher.store,
              protection,
              ledger,
              current,
              retain: retain_cleanup,
              clock,
              original: None,
            })
          }
        }
        let original = match
          read_site_keyed_response(
            plan,
            compiled,
            publisher,
            sources,
            reads,
            lookup,
            request,
            ledger,
            quantum,
            current,
            http_access,
            yield_turn,
            retain_cleanup,
            inside_run,
            raw.map(raw => {
              (bytes, digest, limits) => raw.record(bytes, digest, limits)
            }),
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if (journal, raw) is (Some((journal, _)), Some(raw)) {
          let page = match
            raw.prepare_page(
              original,
              journal.work._retained_limits,
              journal.record_bytes,
            ) {
            Ok(value) => value
            Err(issue) => return Err(KeyedSource(issue))
          }
          guard retain_lookup_journal_original(with_response_read, () => {
            raw.persist_page(page, journal.work.graph)
          }) else {
            return Err(FileWorkSourceBinding)
          }
        }
        match
          @local.begin_client_original_keyed_lookup_response(
            plan.acquisition,
            lookup,
            request,
            original,
          ) {
          Err(Lookup(issue)) => return Err(KeyedSource(issue))
          Err(Acquisition(issue)) => return Err(SourceEvidence(issue))
          Ok(_) => ()
        }
        while true {
          match @host.advance_client_keyed_lookup_input(lookup, quantum) {
            Err(issue) => return Err(KeyedSource(issue))
            Ok(true) => break
            Ok(false) => if !yield_turn() { return Err(OriginalRunNotCurrent) }
          }
        }
      }
    }
  }
  Ok(())
}

///|
// The same Read owns the retained Raw response and its physical return
// until the Journal acknowledges the corresponding Lookup page.
priv struct NativeLocalLookupResponseOriginal {
  work : NativeClientMockModelWork
  source : NativeLookupSourceWrite
  request : @host.ClientKeyedRequest
  retention : @publication.PublicationContract
  binding : String
  store : @publication_store.Store
  protection : @publication_store.NativeLookupRawProtection
  ledger : @resources.Ledger
  current : () -> Bool
  retain : (() -> Bool) -> Unit
  clock : () -> String
  mut original : (
    @host.ClientKeyedNativeRawResponse,
    @publication_store.CapturedContentCustody,
  )?
}

///|
fn NativeLocalLookupResponseOriginal::record(
  self : Self,
  bytes : Bytes,
  digest : String,
  bounds : @values.ReferenceLimits,
) -> Result[Unit, NativeLocalSourceReadFailure] {
  guard self.original is None &&
    (self.current)() &&
    @host.prepare_client_keyed_native_raw_response(
      self.work.compiled,
      self.work.definition,
      self.request,
      self.retention,
      self.binding,
      digest,
      bytes.length(),
      (self.clock)(),
      native_file_monotonic_now(),
      bounds,
    )
    is Ok(original) else {
    return Err(NativeLocalSourceReadFailure::SourceUnavailable)
  }
  let chunk = Int32::min(65536, bounds.max_bytes)
  guard self.store.lookup_raw_custody_construction_inventory(
      chunk,
      original.metadata,
    )
    is Some(cost) &&
    @execution.preparation_representation_cost(cost) is Some(size) &&
    @resources.reserve_capacity(self.ledger, size, size) is Ok(ticket) else {
    return Err(SourceUnavailable)
  }
  (self.retain)(() => {
    !@resources.capacity_reservation_open(ticket) ||
    @resources.settle_capacity(self.ledger, ticket) is Ok(_)
  })
  guard self.store.prepare_lookup_raw_custody(
      original.metadata,
      original.holding,
      self.protection,
    )
    is Ok(child) else {
    return Err(SourceUnavailable)
  }
  (self.retain)(() => child.retry_cleanup() is Ok(true))
  guard (self.current)() &&
    child.persist(bytes) is Ok(_) &&
    child.confirm(chunk) is Ok(_) &&
    child.retry_cleanup() is Ok(true) &&
    child.matches_lookup_raw_confirmed(original.metadata) &&
    (self.current)() else {
    return Err(SourceUnavailable)
  }
  self.original = Some((original, child))
  Ok(())
}

///|
fn NativeLocalLookupResponseOriginal::prepare_page(
  self : Self,
  captured : @rows.RowKeyedSourceCapture,
  limits : @infer.Limits,
  record_bytes : Int32,
) -> Result[@host.ClientKeyedNativeCapturedPage, @host.ClientKeyedRequestIssue] {
  guard self.original is Some((original, _)) && (self.current)() else {
    return Err(Assembly("original_lookup_raw_unavailable"))
  }
  @host.prepare_client_keyed_native_captured_page(
    self.request,
    captured,
    original,
    (self.clock)(),
    limits.identity.rows,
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
}

///|
fn NativeLocalLookupResponseOriginal::persist_page(
  self : Self,
  page : @host.ClientKeyedNativeCapturedPage,
  graph : @host.ClientInferPlanGraph,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.original is Some((original, child)) else {
    return Err(ForeignOriginal)
  }
  let work = self.work
  work.persist_original_lookup_page(page, self.source, () => {
    child.matches_lookup_raw_confirmed(original.metadata) &&
    @host.client_keyed_native_captured_page_matches(
      page,
      self.request,
      work.request,
      work.compiled,
      work.definition,
      graph,
    )
  })
}

///|
/// One physical response. Model-bearing occurrences additionally retain the
/// original received bytes before the existing content projection.
async fn read_site_keyed_response(
  plan : NativeLocalSiteKeyedPlan,
  compiled : @host.ClientCompiledRun,
  publisher : NativeLocalPublisherBinding,
  sources : Array[@execution_query.CapturedInputSource],
  reads : Array[@execution.SuppliedRelationRead?],
  lookup : @host.ClientKeyedLookupInput,
  request : @host.ClientKeyedRequest,
  ledger : @resources.Ledger,
  quantum : Int32,
  current : () -> Bool,
  http_access : NativeLocalHttpSourceAccess,
  yield_turn : async () -> Bool noraise,
  retain_cleanup : (() -> Bool) -> Unit,
  inside_run : () -> Bool,
  record_raw : ((Bytes, String, @values.ReferenceLimits) -> Result[
    Unit,
    NativeLocalSourceReadFailure,
  ])?,
) -> Result[@rows.RowKeyedSourceCapture, NativeClientSourceWorkIssue] noraise {
  let limits = plan.limits
  let max_bytes = limits.page.max_bytes
  let reference_limits : @values.ReferenceLimits = {
    max_bytes,
    max_nodes: Int32::min(
      limits.page.max_nodes,
      @host.client_captured_content_reference_node_limit(),
    ),
    max_depth: limits.page.max_depth,
    max_text_units: max_bytes,
  }
  guard @host.client_captured_content_workspace_capacity(max_bytes)
    is Some((retained, execution)) &&
    @resources.reserve_capacity(ledger, retained, execution) is Ok(capacity) else {
    return if inside_run() {
      Err(Configuration)
    } else {
      Err(SiteReadFailure(HttpDurationLimit))
    }
  }
  let content : NativeLocalSiteContentCapture = {
    publisher,
    compiled,
    keyed: plan.acquisition,
    request,
    ledger,
    capacity,
    limits: reference_limits,
    current,
    custody: None,
    verified: None,
  }
  retain_cleanup(() => content.close())
  let issuer = @values.bind_reference_issuer(
    (contract, wire) => {
      contract.shape is @value_contract.ContentRef(_) && content.accepts(wire)
    },
    _ => current(),
  )
  let keyed_request : NativeLocalSiteKeyedRequest = {
    source: plan.source,
    acquisition: plan.acquisition,
    request,
    request_identity: publisher.request,
    declaration: plan.declaration,
    page_bytes: max_bytes,
    http_access,
    ledger,
    current,
    locate: async fn() noraise {
      let selected = @host.start_client_keyed_file_locator(
        lookup, request, sources, reads,
      )
      guard selected is Ok(locator) else {
        return Err("OriginalKeyedLocatorUnavailable")
      }
      defer @host.cancel_client_keyed_file_locator(locator)
      while true {
        for _ in 0..<quantum {
          match @host.advance_client_keyed_file_locator(locator) {
            Ok(Some(path)) => return Ok(path)
            Ok(None) => ()
            Err(_) => return Err("OriginalKeyedLocatorUnavailable")
          }
        }
        if !yield_turn() {
          break
        }
      }
      Err("OriginalKeyedLocatorUnavailable")
    },
    charge_verification: bytes => {
      @host.charge_client_keyed_lookup_verification(lookup, request, bytes).map_err(_ => {
          "OriginalKeyedVerificationLimit"
        },
      )
    },
    capture_content: (bytes, mime, cid, subject) => {
      guard inside_run() else { return Err(HttpDurationLimit) }
      if record_raw is Some(record) {
        if record(bytes, cid, reference_limits) is Err(issue) {
          return Err(issue)
        }
      }
      content.save(bytes, mime, cid, subject, issuer)
    },
    issuer,
  }
  let original = match
    read_site_keyed_within_run(
      inside_run,
      async fn() noraise { (plan.site.read_keyed)(keyed_request) },
      retain_cleanup,
    ) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  Ok(original)
}
