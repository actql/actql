///|
pub(all) enum NativeLocalSavedEffectPublicationIssue {
  Original(NativeLocalInitialHostAttestationIssue)
  Journal(NativeClientRunJournalIssue)
  Service(@native_publication.NativeRunPublicationIssue)
  Observation(NativeLocalObservedRunStateIssue)
  Completion(NativeFileEffectCompletionIssue)
  Construction
  Publisher(NativeLocalPublisherBindingIssue)
}

///|
// Before physical writes, the final outcome/receipt fields are not yet
// available. Only that extension retains its original complete wire upper
// bound. The already admitted Receipt and schemas have their own key census.
fn saved_effect_publication_extension_bytes(
  rows : Int64,
  members : Int32,
  results : Int32,
) -> Int64? {
  guard @execution.checked_preparation_add_product(1024L, rows, 800L)
    is Some(bytes) &&
    @execution.checked_preparation_add_product(bytes, members.to_int64(), 512L)
    is Some(bytes) else {
    return None
  }
  @execution.checked_preparation_add_product(bytes, results.to_int64(), 4096L)
}

///|
// Closed receipt emitters add scalar CID/ordinal/state fields, not arbitrary
// provider JSON. Preserve the original receipt's encoder usage and count the
// appended member/row/final controls separately from their wire bytes.
fn saved_effect_publication_geometry(
  receipt_usage : (Int32, Int32, Int32),
  schema_usage : (Int64, Int64, Int32, Int64),
  rows : Int64,
  members : Int32,
  results : Int32,
  limits : @checkpoint.WireLimits,
) -> (Int32, Int32, Int32)? {
  let (receipt_bytes, receipt_nodes, receipt_depth) = receipt_usage
  let (schema_wire_bytes, schema_nodes, schema_depth, schema_fields) = schema_usage
  if receipt_bytes < 1 ||
    receipt_nodes < 1 ||
    receipt_depth < 1 ||
    schema_wire_bytes < 0L ||
    schema_nodes < 0L ||
    schema_depth < 0 ||
    schema_fields < 0L ||
    rows < 0L ||
    members < 1 ||
    results < 0 {
    return None
  }
  // A member row has at most six scalar fields (including its ordinal),
  // beneath the rows array. Thirty-two nodes covers object/key/value controls
  // and the enclosing sealed identity. Set member records have five scalar
  // fields. Final Run receipt adds three scalar CID fields to the SAME old
  // receipt. The extra result/control allowance covers publication bindings.
  // The byte envelope also includes escaping and the existing result wires.
  guard saved_effect_publication_extension_bytes(rows, members, results)
    is Some(bytes) &&
    @execution.checked_preparation_add_product(
      bytes,
      receipt_bytes.to_int64(),
      1L,
    )
    is Some(bytes) &&
    @execution.checked_preparation_add_product(bytes, schema_wire_bytes, 1L)
    is Some(bytes) &&
    @execution.checked_preparation_add_product(128L, rows, 32L) is Some(nodes) &&
    @execution.checked_preparation_add_product(nodes, members.to_int64(), 32L)
    is Some(nodes) &&
    @execution.checked_preparation_add_product(nodes, results.to_int64(), 64L)
    is Some(nodes) &&
    @execution.checked_preparation_add_product(
      nodes,
      receipt_nodes.to_int64(),
      1L,
    )
    is Some(nodes) &&
    @execution.checked_preparation_add_product(nodes, schema_nodes, 1L)
    is Some(nodes) &&
    @execution.checked_preparation_add_product(nodes, schema_fields, 2L)
    is Some(nodes) else {
    return None
  }
  if bytes > limits.max_wire_bytes.to_int64() ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    receipt_nodes > limits.max_nodes ||
    receipt_depth > limits.max_depth {
    return None
  }
  // Every successful existing encoder is also bounded by this SAME policy.
  // A conservative coholding quote must not impose stricter admission on a
  // small but sufficient node/depth limit. The same final encoder already
  // counted escaping: encoded document bytes are not escaped a second time.
  Some(
    (
      bytes.to_int(),
      Int64::min(nodes, limits.max_nodes.to_int64()).to_int(),
      Int32::min(
        limits.max_depth,
        Int32::max(4, Int32::max(receipt_depth, schema_depth)),
      ),
    ),
  )
}

///|
fn NativeLocalEffectResumeOriginal::saved_publication_service(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  recover_prepared~ : Bool = false,
  restore_unstaged~ : Bool = false,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeLocalSavedEffectPublicationIssue,
] {
  let store = publisher.store
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  guard self.subject is Some(SavedSigningSubject(read)) &&
    physical_equal(publisher.authority.host, self.host) &&
    publisher.authority.capture is Some(capture) &&
    physical_equal(capture, read.owner.capture) &&
    publisher.journal_operation is Some(_) &&
    publisher.request == self.request &&
    @publication.publication_contract_identity(publisher.definition) ==
    @publication.publication_contract_identity(
      original.materials.run_definition,
    ) else {
    return Err(Construction)
  }
  let live = () => {
    self
    .application_original_in_original_read()
    .map(_ => ())
    .map_err(issue => NativeLocalSavedEffectPublicationIssue::Original(issue))
  }
  let current = () => {
    publisher.with_original_journal_read((host, _) => {
      if !physical_equal(host, self.host) {
        return Err(SelectionMismatch)
      }
      Ok(self.authority_current(publication=Some(publisher)))
    })
    is Ok(true)
  }
  install_native_client_work_publication_service(
    self.host.journal,
    self.request,
    original.materials.run_definition,
    current,
    live,
    store,
    publisher.namespace_id,
    _ => publisher.current(),
    original.wire_limits.max_wire_bytes,
    original.wire_limits.max_nodes,
    original.wire_limits.max_depth,
    original_host=Some(self.host),
    original_operation=publisher.operation,
    request_authorize=Some((context, facts) => {
      publisher.authorize_request(context, facts)
    }),
    bind_original=Some(binding => {
      if self.settlement_only() && !restore_unstaged {
        // A prepared recovery observes the existing binding on the original Run.
        if self.record.publication_binding == Some(binding) &&
          publisher.current() {
          return Ok(())
        }
        return Err(Construction)
      }
      publisher
      .with_original_journal_read((host, operations) => {
        if !physical_equal(host, self.host) {
          return Err(SelectionMismatch)
        }
        host.journal
        .bind_publication(self.request, binding, current, operations)
        .map_err(issue => Journal(issue))
      })
      .map_err(issue => NativeLocalSavedEffectPublicationIssue::Publisher(issue))
    }),
    fence_original=Some((binding, _, borrowed) => {
      guard (!self.settlement_only() || recover_prepared) &&
        self.action is Some(Claimed(claim)) else {
        return Err(@native_publication.CommitFenceUnavailable)
      }
      publisher.fence_effect_publication(
        self.host,
        binding,
        current,
        (journal, operations) => {
          journal.require_current_file_effect_settlement_locked(
            claim,
            @env.now().reinterpret_as_int64(),
            reads=Some(operations.reads),
          )
          is Ok(_)
        },
        borrowed,
      )
    }),
  ).map_err(issue => {
    match issue {
      Work(issue) => issue
      Journal(issue) => NativeLocalSavedEffectPublicationIssue::Journal(issue)
      Service(issue) => Service(issue)
    }
  })
}

///|
/// The same acquired Write commits either Effect publication. Its caller
/// proves the approved claim or the direct witness in that transaction.
fn NativeLocalPublisherBinding::fence_effect_publication(
  publisher : Self,
  original_host : NativeLocalHostConnection,
  binding : String,
  current : () -> Bool,
  original_current_locked : (
    NativeClientRunJournal,
    NativeClientJournalOperationAccess,
  ) -> Bool,
  commit : (NativeClientBorrowedJournalWrite) -> Result[
    @native_publication.NativeRunPublicationResult,
    @native_publication.NativeRunPublicationIssue,
  ],
) -> Result[
  @native_publication.NativeRunPublicationResult,
  @native_publication.NativeRunPublicationIssue,
] {
  guard publisher.store.uses_combined_publication() &&
    publisher.operation is Some(operation) &&
    publisher.journal_operation
    .map(journal => physical_equal(operation, journal))
    .unwrap_or(true) else {
    return Err(@native_publication.CommitFenceUnavailable)
  }
  // Keep the physical transaction's result distinct from the original Read
  // return. A missing reply cannot be taken as evidence of rollback.
  let output : Ref[NativeClientPublicationFenceResult?] = Ref(None)
  let captured = publisher.with_original_borrowed_journal((
    host,
    operations,
    write,
  ) => {
    if !physical_equal(host, original_host) {
      return Err(SelectionMismatch)
    }
    match
      host.journal.fence_publication_outcome(
        publisher.request,
        publisher.definition,
        binding,
        () => {
          current() &&
          (
            !host.journal.transaction_active ||
            original_current_locked(host.journal, operations)
          )
        },
        () => commit(write),
        operations,
        publication_account_current=() => {
          operation.receiver.publication_account_current(host)
        },
        atomic_publication=true,
      ) {
      Ok(Err(SaveAccessDenied)) => {
        output.val = Some(Err(AccessDenied))
        Ok(())
      }
      Ok(value) => {
        output.val = Some(value)
        Ok(())
      }
      Err(issue) => Err(Journal(issue))
    }
  })
  match captured {
    Ok(_) =>
      output.val.unwrap_or(Err(@native_publication.CommitFenceUnavailable))
    Err(_) => Err(@native_publication.CommitFenceUnavailable)
  }
}

///|
/// Install the original writer for a first-start witness. Only the exact
/// retained outcomes of its acknowledged dispatches may authorize commit.
fn NativeLocalPublisherBinding::direct_effect_publication_service(
  publisher : Self,
  witness : NativeDirectEffectPublicationWitness,
  limits : @checkpoint.WireLimits,
  available : () -> Bool,
  current : () -> Bool,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeLocalSavedEffectPublicationIssue,
] {
  let first = witness.first
  let host = publisher.authority.host
  guard physical_equal(host.journal, first.journal) &&
    publisher.request == first.request &&
    @publication.publication_contract_identity(publisher.definition) ==
    first.definition_cid else {
    return Err(Construction)
  }
  let live = () => {
    if available() {
      Ok(())
    } else {
      Err(NativeLocalSavedEffectPublicationIssue::Construction)
    }
  }
  install_native_client_work_publication_service(
    first.journal,
    first.request,
    publisher.definition,
    current,
    live,
    publisher.store,
    publisher.namespace_id,
    _ => publisher.current(),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    original_host=Some(host),
    original_operation=publisher.operation,
    request_authorize=Some((context, facts) => {
      publisher.authorize_request(context, facts)
    }),
    bind_original=Some(binding => {
      if witness.ledger.matches_publication_binding(binding) {
        Ok(())
      } else {
        Err(Construction)
      }
    }),
    fence_original=Some((binding, _, borrowed) => {
      publisher.fence_effect_publication(
        host,
        binding,
        current,
        (_, operations) => witness.matches_locked(operations),
        borrowed,
      )
    }),
  ).map_err(issue => {
    match issue {
      Work(issue) => issue
      Journal(issue) => NativeLocalSavedEffectPublicationIssue::Journal(issue)
      Service(issue) => Service(issue)
    }
  })
}

///|
/// Same original selected limits, not a default or a new policy. Final
/// admission matches these exact limits to the once-retained computation.
pub fn NativeLocalSavedEffectApprovalOriginal::publication_limits(
  self : Self,
) -> @checkpoint.WireLimits {
  self.wire_limits
}

///|
/// Back the finite saved-application publication tail BEFORE any file write.
/// All counts come from the retained original Preview/Results. This adds its
/// new live packet to the already funded Read; it does not reuse a Store quota
/// or the unentered file-execution reservation as constructor capacity.
pub fn NativeLocalEffectResumeOriginal::prepare_saved_publication_construction_in_original_read(
  self : Self,
) -> Result[Unit, NativeLocalSavedEffectPublicationIssue] {
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  guard self.subject is Some(SavedSigningSubject(read)) &&
    read.owner.capture.original_resources is Some(resources) &&
    !resources.interrupted &&
    resources.active_phase is Some(@arena.HostRead) else {
    return Err(Construction)
  }
  if read.owner._retained_publication_construction is Some(previous) {
    return previous
  }
  // Same original Review, one actual publication packet. Reentry and failed
  // construction retain the original refusal instead of debiting a new frame.
  read.owner._retained_publication_construction = Some(Err(Construction))
  if original.definitions.length() != original.derivations.length() ||
    original.definitions.length() != original.orderings.length() ||
    original.definitions.length() != original.retentions.length() ||
    original.definitions.length() != original.schema_wires.length() ||
    original.definitions.length() != original.schema_originals.length() ||
    original.definitions.length() != original.codec_cids.length() {
    return Err(Construction)
  }
  let members = @publication.effect_preview_member_count(original.preview)
  let results = original.definitions.length()
  let live_retained = read.owner._retained_constructor_bytes
  // One bounded lexical scanner reads each immutable original sequentially.
  // It borrows each existing String instead of materializing another wire.
  guard native_local_effect_key_scan_capacity(original.wire_limits.max_depth)
    is Some((scan, raw_scan)) &&
    @execution.checked_preparation_add_product(live_retained, scan, 1L)
    is Some(scan_peak) else {
    return Err(Construction)
  }
  match
    resources.host.prepare_domain_original_read_construction(
      resources.read,
      live_retained,
      scan_peak,
      Int64::max(scan, raw_scan),
    ) {
    Ok(_) => ()
    Err(issue) =>
      return Err(
        Original(HostAttestationOriginal(OriginalResources(@arena.Read(issue)))),
      )
  }
  // saved_effect_review_contract admitted the exact computation Receipt with
  // its owned canonical wire. Reading this original does not replay an emitter.
  guard saved_effect_capture_geometry(
      @publication.publication_contract_json(original.receipt),
      original.wire_limits,
    )
    is Ok((_, receipt_keys, receipt_longest)) else {
    return Err(Construction)
  }
  let mut observed_keys = receipt_keys.to_int64()
  let mut observed_longest = receipt_longest
  let mut schema_wire_bytes = 0L
  let mut schema_nodes = 0L
  let mut schema_depth = 0
  let mut schema_fields = 0L
  for index in 0..<original.schema_originals.length() {
    let schema = original.schema_originals[index]
    guard @publication.captured_effect_dependency_body_wire_usage(schema)
      is Some((schema_bytes, nodes, depth)) &&
      @publication.captured_effect_dependency_body_field_count(schema)
      is Some(fields) &&
      @publication.captured_effect_dependency_body_json(schema) ==
      original.schema_wires[index] &&
      @execution.checked_preparation_add_product(
        schema_nodes,
        nodes.to_int64(),
        1L,
      )
      is Some(next_nodes) &&
      @execution.checked_preparation_add_product(
        schema_fields,
        fields.to_int64(),
        1L,
      )
      is Some(next_fields) else {
      return Err(Construction)
    }
    guard saved_effect_capture_geometry(
        original.schema_wires[index],
        original.wire_limits,
      )
      is Ok((_, keys, longest)) &&
      @execution.checked_preparation_add_product(
        observed_keys,
        keys.to_int64(),
        1L,
      )
      is Some(total) else {
      return Err(Construction)
    }
    observed_keys = total
    observed_longest = Int32::max(observed_longest, longest)
    schema_nodes = next_nodes
    schema_fields = next_fields
    schema_depth = Int32::max(schema_depth, depth)
    guard @execution.checked_preparation_add_product(
        schema_wire_bytes,
        schema_bytes.to_int64(),
        1L,
      )
      is Some(next) else {
      return Err(Construction)
    }
    schema_wire_bytes = next
  }
  let mut rows = 0L
  for member_index in 0..<members {
    guard @publication.effect_preview_row_count(original.preview, member_index)
      is Some(count) &&
      @execution.checked_preparation_add_product(rows, count.to_int64(), 1L)
      is Some(next) else {
      return Err(Construction)
    }
    rows = next
  }
  guard @publication.publication_contract_wire_usage(original.receipt)
    is Some(receipt_usage) &&
    saved_effect_publication_geometry(
      receipt_usage,
      (schema_wire_bytes, schema_nodes, schema_depth, schema_fields),
      rows,
      members,
      results,
      original.wire_limits,
    )
    is Some((bytes, nodes, depth)) else {
    return Err(Construction)
  }
  let bound = bytes.to_int64()
  // The Store keeps a compact preparation record with three CIDs, the
  // original timestamp and one selected generation per Result. Include
  // decoding and re-emitting that record while the evidence stays live.
  guard @execution.checked_preparation_add_product(
      1024L,
      results.to_int64(),
      74L,
    )
    is Some(preparation_bytes) &&
    preparation_bytes <= 2147483647L &&
    @local.installed_effect_contract_response_construction_capacity_with_key_extent(
      preparation_bytes.to_int(),
      results + 6,
      2,
      0,
      0,
    )
    is Some(preparation) else {
    return Err(Construction)
  }
  guard saved_effect_publication_extension_bytes(rows, members, results)
    is Some(extension) &&
    @execution.checked_preparation_add_product(observed_keys, extension, 1L)
    is Some(total_keys) &&
    @local.installed_effect_contract_response_construction_capacity_with_key_extent(
      bytes,
      nodes,
      depth,
      Int64::min(bound, total_keys).to_int(),
      Int64::min(bound, Int64::max(extension, observed_longest.to_int64())).to_int(),
    )
    is Some(semantic) else {
    return Err(Construction)
  }
  let mut snapshot_nodes = 1
  let mut snapshot_depth = 1
  let mut snapshot_chunk_bytes = 1
  for
    index in 0..<@publication.retained_effectful_computation_result_count(
      original.computation,
    ) {
    guard @publication.retained_effectful_computation_result_at(
        original.computation,
        index,
      )
      is Some(snapshot) else {
      return Err(Construction)
    }
    let (b, n, d) = @publication.captured_result_snapshot_payload_extent(
      snapshot,
    )
    snapshot_nodes = Int32::max(snapshot_nodes, n)
    snapshot_depth = Int32::max(snapshot_depth, d)
    snapshot_chunk_bytes = Int32::max(
      snapshot_chunk_bytes,
      Int32::min(65536, b),
    )
  }
  // Same original payload size bounds each actual stream chunk. Receipt
  // emitters use the closed wire envelope; retain old/new builders, returned
  // text, UTF8 chunk and the SHA/Store writer concurrently.
  let writer_bytes = Int32::max(bytes, snapshot_chunk_bytes)
  guard @encode.text_writer_construction_inventory(
      writer_bytes,
      Int32::max(nodes, snapshot_nodes),
      Int32::max(depth, snapshot_depth),
    )
    is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers +
      // Additional current callback/Some/Result and routing-exchange frames.
      // The outcome and routing-issue Some values can coexist after a lost
      // reentry: 2H2R plus their two fields, with no copied Result strings.
      // The final paired CAS borrows the committed Set, ordered members and
      // lease. Its selected route, proof and current/returned controls overlap
      // the original wire constructors. The bounded state codec is metered
      // separately at the actual Journal Read.
      135L +
      12L * rows +
      16L * results.to_int64(),
      reference_slots: writer.reference_slots +
      476L +
      32L * rows +
      48L * results.to_int64(),
      scalar_words: writer.scalar_words +
      234L +
      16L * rows +
      24L * results.to_int64(),
      owned_utf16_units: writer.owned_utf16_units + bound,
      owned_wire_bytes: snapshot_chunk_bytes.to_int64(),
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(semantic),
      controls,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(semantic),
      controls,
      1L,
    )
    is Some(execution) &&
    @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_retained_bytes(preparation),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      execution,
      @execution.execution_capacity_execution_bytes(preparation),
      1L,
    )
    is Some(execution) else {
    return Err(Construction)
  }
  // Raw backing is a largest individual allocation, never logical R/E.
  // The pinned Native Array backing grows by doubling reference slots;
  // source/contract and emitter arrays contain boxed values or smaller Ints.
  // The existing writer quote covers its UTF16 builder/finish/UTF8 allocation.
  let slots = Int64::max(
    nodes.to_int64(),
    snapshot_nodes.to_int64() + snapshot_depth.to_int64() + 1L,
  )
  let array_raw = @resources.managed_reference_array_placement(2L * slots + 1L)
  guard journal_row_construction_working(
      writer_bytes,
      Int32::max(nodes, snapshot_nodes),
      Int32::max(depth, snapshot_depth),
    )
    is Some((_, _, writer_raw)) else {
    return Err(Construction)
  }
  let old_retained = read.owner._retained_constructor_bytes
  guard @execution.checked_preparation_add_product(old_retained, retained, 1L)
    is Some(whole_retained) &&
    @execution.checked_preparation_add_product(old_retained, execution, 1L)
    is Some(whole_execution) else {
    return Err(Construction)
  }
  // This exact saved owner retains Store/cursors/entry controls alongside the
  // new publication forest. A past temporary Read peak is preserved as a max,
  // not counted as an additional live forest. No prior debit is refunded.
  read.owner._retained_constructor_bytes = whole_retained
  let prepared : Result[Unit, NativeLocalSavedEffectPublicationIssue] = match
    resources.host.prepare_domain_original_read_construction(
      resources.read,
      whole_retained,
      whole_execution,
      Int64::max(array_raw, writer_raw),
    ) {
    Err(issue) =>
      Err(
        Original(HostAttestationOriginal(OriginalResources(@arena.Read(issue)))),
      )
    Ok(_) =>
      if self.retired || !read.owner.saved_approval_original_live(original) {
        Err(Construction)
      } else {
        Ok(())
      }
  }
  read.owner._retained_publication_construction = Some(prepared)
  prepared
}

///|
/// Retain the real publication observation under the SAME submitted reference,
/// Request and epoch. No caller-supplied ID is reconstructed from a public wire.
pub fn NativeLocalEffectResumeOriginal::settle_saved_publication_in_original_read(
  self : Self,
  observed : NativeLocalObservedRunState,
  members : Array[@publication.PublicationContract],
  now : Double,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  guard self.subject is Some(SavedSigningSubject(read)) &&
    self.action is Some(Claimed(claim)) &&
    observed.effect_outcomes is Some(outcomes) &&
    !self.retired else {
    return Err(Construction)
  }
  // The opaque observation already retains the original publisher. Borrow
  // its same bound Journal route for this final Submission-state CAS too;
  // the Store commit alone cannot supply a Saved-state acknowledgement.
  guard physical_equal(observed.host, self.host) &&
    observed.request == self.request &&
    observed.publisher.authority.capture is Some(capture) &&
    physical_equal(capture, read.owner.capture) &&
    observed.publisher.journal_operation is Some(_) else {
    return Err(Construction)
  }
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  let settlement : NativeLocalEffectPublicationSettlement = {
    claim,
    preview: original.effect_preview(),
    outcomes,
    members,
    current: () => self.authority_current(publication=Some(observed.publisher)),
  }
  observed.publisher
  .with_original_journal_read((host, _) => {
    if !physical_equal(host, self.host) {
      return Err(SelectionMismatch)
    }
    capture
    .retain_run_state_on_capture(
      self.principal,
      self.connection,
      self.reference,
      self.request,
      observed,
      now,
      Some(ApprovedEffectObservation(settlement)),
    )
    .map_err(issue => NativeLocalPublisherBindingIssue::Adoption(issue))
  })
  .map_err(issue => NativeLocalSavedEffectPublicationIssue::Publisher(issue))
}

///|
fn NativeDirectEffectPublicationWitness::settle_publication_in_original_read(
  self : Self,
  reference : NativeClientSubmissionReference,
  observed : NativeLocalObservedRunState,
  now : Double,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  let publisher = observed.publisher
  guard publisher.authority.capture is Some(capture) else {
    return Err(Construction)
  }
  publisher
  .with_original_journal_read((_, _) => {
    capture
    .retain_run_state_on_capture(
      publisher.authority.principal,
      publisher.authority.connection,
      reference,
      self.first.request,
      observed,
      now,
      Some(DirectEffectObservation(self)),
    )
    .map_err(issue => NativeLocalPublisherBindingIssue::Adoption(issue))
  })
  .map_err(issue => NativeLocalSavedEffectPublicationIssue::Publisher(issue))
}

///|
/// The saved computation and actual receipt ledger remain in custody. Only
/// the remaining Result save is stopped. This path cannot call a provider.
pub fn NativeLocalEffectResumeOriginal::retain_cancelled_file_save_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  now : String,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  guard self.subject is Some(SavedSigningSubject(read)) &&
    self.action is Some(Claimed(_)) &&
    !self.retired &&
    publisher.authority.capture is Some(capture) &&
    physical_equal(capture, read.owner.capture) &&
    physical_equal(self.host, publisher.authority.host) &&
    physical_equal(read.owner.store, publisher.store) &&
    @host.client_request_identity_relation(self.request, publisher.request) ==
    @host.SameRequest else {
    return Err(Construction)
  }
  let original = self.application_original_in_original_read()
  match original {
    Err(issue) => Err(Original(issue))
    Ok(original) =>
      capture
      .retain_cancelled_save_in_original_read(
        publisher,
        self.reference,
        now,
        @host.client_effect_compilation_result_names(
          original.materials.compilation,
        ),
        (journal, record, reads) => {
          journal
          .recover_effect_members_locked(
            record,
            original,
            reads,
            cancellation_expected=true,
          )
          .map(_ => false)
        },
        returned_source_credentials=[],
      )
      .map(result => result.state())
      .map_err(issue => Publisher(Adoption(issue)))
  }
}
