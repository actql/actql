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
fn native_local_site_keyed_plan(
  prepared : @host.PreparedClientProgram,
  site : NativeLocalSiteSources,
  count : Int32,
) -> Result[NativeLocalSiteKeyedPlan?, NativeClientSourceWorkIssue] {
  match @host.select_client_single_keyed_acquisition(prepared) {
    Ok(None) => Ok(None)
    Ok(Some(acquisition)) => {
      guard count == 1 &&
        @host.client_keyed_pending_dag_input(prepared, acquisition) is Some(_) else {
        return Err(FileWorkSourceBinding)
      }
      select_native_local_site_keyed_plan(site, acquisition).map(plan => {
        Some(plan)
      })
    }
    Err(_) => Err(FileWorkSourceBinding)
  }
}

///|
fn select_native_local_site_keyed_plan(
  site : NativeLocalSiteSources,
  acquisition : @host.ClientKeyedAcquisition,
) -> Result[NativeLocalSiteKeyedPlan, NativeClientSourceWorkIssue] {
  guard @host.client_keyed_acquisition_source_evidence_facts(acquisition)
    is Some(facts) &&
    site.checked_profile(facts.source_ref, facts.source_contract_cid)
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
async fn NativeClientRelationFileWork::receive_site_keyed_input(
  self : Self,
  plan : NativeLocalSiteKeyedPlan,
  publisher : NativeLocalPublisherBinding,
  capture : @rows.RowSourceCapture,
  ledger : @resources.Ledger,
  quantum : Int32,
  current : () -> Bool,
  http_access : NativeLocalHttpSourceAccess,
  yield_turn : async () -> Bool noraise,
  retain_cleanup : (() -> Bool) -> Unit,
) -> Result[@host.ClientKeyedLookupInput, NativeClientSourceWorkIssue] noraise {
  guard physical_equal(publisher.request, self.start.request()) else {
    return Err(FileWorkSourceBinding)
  }
  let source = match @rows.row_capture_source(capture) {
    Ok(value) => value
    Err(issue) => return Err(CaptureIdentity(issue))
  }
  let limits = plan.limits
  let left = match
    @host.prepare_client_keyed_capture_left_read(
      plan.acquisition,
      source,
      100,
      10000,
    ) {
    Ok(value) => value
    Err(issue) => return Err(KeyedSource(issue))
  }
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
  match
    drive_site_keyed_input(
      plan,
      self.compiled,
      publisher,
      capture,
      source,
      lookup,
      ledger,
      quantum,
      current,
      http_access,
      yield_turn,
      retain_cleanup,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.keyed_lookup = Some(lookup)
  Ok(lookup)
}

///|
// Both hosts start and own their own checked lookup. Drive each physical
// request under that lookup's bound response, content custody and return.
async fn drive_site_keyed_input(
  plan : NativeLocalSiteKeyedPlan,
  compiled : @host.ClientCompiledRun,
  publisher : NativeLocalPublisherBinding,
  capture : @rows.RowSourceCapture,
  source : @execution_query.CapturedInputSource,
  lookup : @host.ClientKeyedLookupInput,
  ledger : @resources.Ledger,
  quantum : Int32,
  current : () -> Bool,
  http_access : NativeLocalHttpSourceAccess,
  yield_turn : async () -> Bool noraise,
  retain_cleanup : (() -> Bool) -> Unit,
  current_refusal~ : Ref[NativeClientSourceWorkIssue?]? = None,
) -> Result[Unit, NativeClientSourceWorkIssue] noraise {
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
  // The physical Read and its caller own authority for a new response and
  // the final capture. Assembling or reusing a retained response only
  // borrows that exact Read; it never reopens the connector.
  while true {
    let next = {
      @host.project_file_store_timing("lookup-next-slice", "begin")
      defer @host.project_file_store_timing("lookup-next-slice", "end")
      @host.next_client_keyed_lookup_read(
        lookup,
        quantum,
        max_bytes,
        limits.page.max_nodes,
        limits.page.max_depth,
      )
    }
    match next {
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
        guard @host.client_captured_content_workspace_capacity(max_bytes)
          is Some((retained, execution)) &&
          @resources.reserve_capacity(ledger, retained, execution)
          is Ok(capacity) else {
          return Err(Configuration)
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
            contract.shape is @value_contract.ContentRef(_) &&
            content.accepts(wire)
          },
          _ => current(),
        )
        let observed = (plan.site.read_keyed)({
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
            guard @rows.row_capture_original_read(capture) is Some(read) &&
              @host.start_client_keyed_file_locator(
                lookup, request, source, read,
              )
              is Ok(locator) else {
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
            let charged = @host.charge_client_keyed_lookup_verification(
              lookup, request, bytes,
            )
            if charged is Err(issue) {
              record_project_file_source_failure(
                plan.acquisition,
                request,
                ledger,
                "verify-body-charge",
                () => project_file_lookup_failure_kind(issue),
              )
            }
            charged.map_err(_ => "OriginalKeyedVerificationLimit")
          },
          capture_content: (bytes, mime, cid, subject) => {
            @host.project_file_store_timing("content-seal", "begin")
            defer @host.project_file_store_timing("content-seal", "end")
            content.save(bytes, mime, cid, subject, issuer)
          },
          issuer,
        })
        retain_cleanup(observed.close)
        guard observed.capture is Some(original) else {
          if current_refusal is Some(record) && record.val is Some(issue) {
            record_project_file_source_failure(
              plan.acquisition,
              request,
              ledger,
              "require-original-read-current",
              () => project_file_current_failure_kind(issue),
            )
          }
          return match observed.failure {
            Some(issue) => Err(SiteReadFailure(issue))
            None => Err(Configuration)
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
          let advanced = {
            @host.project_file_store_timing("lookup-response-slice", "begin")
            defer @host.project_file_store_timing(
              "lookup-response-slice", "end",
            )
            @host.advance_client_keyed_lookup_input(lookup, quantum)
          }
          match advanced {
            Err(issue) => return Err(KeyedSource(issue))
            Ok(true) => break
            Ok(false) => if !yield_turn() { return Err(OriginalRunNotCurrent) }
          }
        }
      }
    }
  }
  @host.project_file_store_timing("lookup-responses-complete", "mark")
  Ok(())
}
