///|
// Only a known COMMIT can replace the original graph with its batch ordinal.
priv enum NativeLookupActivation {
  Retaining(@host.ClientKeyedNativeActivation)
  Recorded(Int32)
}

///|
// One original's persistence observation in the existing Work/Journal, not a
// Source, Ledger, cleanup owner or issuer. Retained BEFORE first fallible I/O.
priv struct NativeMockLookupJournalEntry {
  slot_cid : String
  source : NativeBoundSourceStart
  mut activation : NativeLookupActivation
  mut attempted : Bool
  mut activation_body : Bytes?
  mut activation_revision : Int64?
  mut _retained_page : @host.ClientKeyedNativeCapturedPage?
  mut page_attempted : Bool
  mut page_recorded : Bool
}

///|
fn native_lookup_activation_body(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  original : @host.ClientKeyedNativeActivation,
  bound : Int32,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  Ok(
    @utf8.encode(
      @host.encode_client_lookup_activation_original(
        original,
        @host.client_request_scope_cid(request),
        @publication.publication_contract_identity(definition),
        bound,
        NativeJournal,
      ),
    ),
  ) catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
/// Lend this Work its already acknowledged physical start. The adopted Read
/// and checked definition must be the same originals used by the Work.
fn NativeClientMockModelWork::bind_lookup_first_start(
  self : Self,
  start : NativeClientWorkFirstStart,
) -> Bool {
  guard self.first_start is None &&
    self.resumption is None &&
    !self.open_attempted &&
    !self.closing &&
    !self.closed &&
    self.capture.opening is JournalAcquired(host) &&
    physical_equal(host.journal, start.journal) &&
    @host.client_request_identity_relation(start.request, self.request)
    is SameRequest &&
    start.definition_cid ==
    @publication.publication_contract_identity(self.definition) else {
    return false
  }
  self.first_start = Some(start)
  true
}

///|
// Both first and resumed Lookup writes must follow the acknowledged entry
// for that exact occurrence. A Model claim alone cannot authorize a page.
priv struct NativeLookupSourceWrite {
  start : NativeValuesWorkStart
  entry : NativeBoundSourceStart
}

///|
fn NativeLookupSourceWrite::require_original(
  source : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  compiled : @host.ClientCompiledRun,
  journal : NativeClientRunJournal,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let definition_cid = @publication.publication_contract_identity(definition)
  let start = source.start
  guard journal.transaction_active &&
    physical_equal(start.journal(), journal) &&
    source.entry.run_definition_cid == definition_cid &&
    @host.client_request_identity_relation(start.request(), request)
    is SameRequest &&
    source.entry.address is @strategy_view.LookupInput(..) else {
    return Err(ForeignRun)
  }
  journal
  .retained(request, reads=Some(reads), observe_fresh_run=true)
  .bind(selected => {
    guard selected is Some(record) &&
      record.dispatch_reserved &&
      record.physical_start_claimed &&
      !record.cancellation_requested() &&
      start.owns_source_write(record) &&
      @publication.publication_contract_identity(record.definition) ==
      definition_cid &&
      record.source_progress is Some(wire) else {
      return Err(ForeignRun)
    }
    match (compiled.compilation, start) {
      (@host.Effects(_), _) if record.effect_material_originals is Some(_) => ()
      (@host.Tasks(_), FirstValuesStart(first)) if first.origin
        is FirstPhysicalStart(_, Some(materials)) &&
        record.effect_material_originals is None &&
        record.task_materials_cid == Some(materials) => ()
      (@host.Tasks(_), ResumedModelValuesStart(_)) if record.effect_material_originals
        is None &&
        record.task_materials_cid is Some(_) => ()
      _ => return Err(ForeignRun)
    }
    match
      validate_native_client_run_binding(
        request,
        compiled.owner,
        compiled,
        definition,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let (fund, _) = capture.original_model_resume_read_funding()
    @host.read_client_run_source_progress_from_graph(
      wire,
      @host.prepared_client_graph(compiled.owner),
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
      (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
    )
    .bind(progress => progress.observe(source.entry.address))
    .map_err(native_source_progress_issue)
    .bind(position => {
      if position is @host.StartedUnconfirmed(revision) &&
        revision == source.entry.revision {
        Ok(())
      } else {
        Err(ForeignRun)
      }
    })
  })
}

///|
fn NativeClientMockModelWork::persist_lookup_activation_for_graph(
  self : Self,
  original : @host.ClientKeyedNativeActivation,
  graph : @host.ClientInferPlanGraph,
  source : NativeLookupSourceWrite,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.lookup_entries is Some(entries) &&
    @host.client_infer_plan_native_keyed_acquisition(graph).bind(keyed => {
      @strategy_view.checked_source_occurrence_address(
        @host.client_keyed_acquisition_check(keyed),
      )
    }) ==
    Some(source.entry.address) else {
    return Err(ForeignOriginal)
  }
  for entry in entries {
    if entry.slot_cid ==
      @publication.publication_contract_identity(original.slot) {
      return Err(ForeignOriginal)
    }
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  // Exact punctuation/field names and the longest admitted scalar spellings;
  // only the eight original Strings below need JSON escape expansion.
  let fixed = "{\"activation\":\"\",\"batch_plan\":\"\",\"call_slot\":\"\",\"key_set\":\"\",\"request\":\"\",\"transport\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"batch_index\":2147483647,\"batch_count\":2147483647,\"reserved_wire_bytes\":9007199254740991,\"reserved_decoded_bytes\":9007199254740991,\"reserved_duration_ms\":9007199254740991,\"version\":\"actql-native-lookup-activation-original/0.1\"}"
    .length()
    .to_int64()
  let units = @host.client_request_scope_cid(self.request).length().to_int64() +
    @publication.publication_contract_identity(self.definition)
    .length()
    .to_int64() +
    @publication.publication_contract_json(original.activation)
    .length()
    .to_int64() +
    @publication.publication_contract_json(original.batch).length().to_int64() +
    @publication.publication_contract_json(original.slot).length().to_int64() +
    @publication.publication_contract_json(original.keys).length().to_int64() +
    @publication.publication_contract_json(original.semantic_request)
    .length()
    .to_int64() +
    @publication.publication_contract_json(original.transport)
    .length()
    .to_int64()
  guard @execution.checked_preparation_add_product(fixed, units, 6L)
    is Some(bound) &&
    bound > 0L &&
    bound < 2147483519L &&
    bound <= self.capture.max_snapshot_bytes &&
    @execution.preparation_array_representation(
      1L,
      entries.length().to_int64() + 1L,
      true,
    )
    is Some(array) &&
    @execution.preparation_array_representation(2L, 11L, false) is Some(fields) &&
    @execution.compose_preparation_representation([
      array,
      fields,
      {
        // Entry H1/R5/W3. Activation holds either the original reference
        // or the recorded ordinal. Allow the larger count on each axis.
        // Activation and body Some H2/R2/W3 and revision
        // Some H1/W1, six (name,contract)
        // and five (name,count) pairs,
        // and current-Read (3Refs+bound Int) / transaction (9Refs) closures.
        // Both final scope/key Strings and their concatenation intermediates.
        record_headers: 22L,
        reference_slots: 39L,
        scalar_words: 15L,
        owned_utf16_units: 4L *
        @publication.publication_contract_identity(self.definition)
        .length()
        .to_int64() +
        4L +
        @publication.publication_contract_identity(original.batch)
        .length()
        .to_int64() +
        @publication.publication_contract_identity(original.slot)
        .length()
        .to_int64(),
        owned_wire_bytes: 0L,
      },
    ])
    is Some(controls) else {
    return Err(Encoding)
  }
  match
    self.capture.prepare_model_entry_construction(
      Some(bound.to_int()),
      nodes=15,
      additional_controls=Some(controls),
    ) {
    Err(issue) => return Err(Original(issue))
    Ok(_) => ()
  }
  let entry = {
    slot_cid: @publication.publication_contract_identity(original.slot),
    source: source.entry,
    activation: Retaining(original),
    attempted: false,
    activation_body: None,
    activation_revision: None,
    _retained_page: None,
    page_attempted: false,
    page_recorded: false,
  }
  entries.push(entry)
  let result = self.capture.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    guard !self.closing &&
      !self.closed &&
      original.issuer_id == host.adoption_cid() &&
      @host.client_keyed_native_activation_matches(
        original,
        self.request,
        self.compiled,
        self.definition,
        graph,
      ) &&
      @values.timestamp_epoch_milliseconds((self.current_time)()) is Some(now) &&
      now < original.deadline_epoch_ms &&
      !self.closing &&
      !self.closed else {
      return Err(Journal(ForeignRun))
    }
    let body = match
      native_lookup_activation_body(
        self.request,
        self.definition,
        original,
        bound.to_int(),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    // Preserve the exact already encoded original for the later adoption
    // transaction; compare its stored bytes, never reconstruct an activation.
    entry.activation_body = Some(body)
    let table = "client_lookup_activation_originals"
    let run = @publication.publication_contract_identity(self.definition)
    let scope = run +
      ":" +
      @publication.publication_contract_identity(original.batch)
    let key = run +
      ":" +
      @publication.publication_contract_identity(original.slot)
    let reads = Some(operations.reads)
    let result = host.journal.transaction_with_reads(
      () => {
        if source.require_original(
            self.capture,
            self.request,
            self.definition,
            self.compiled,
            host.journal,
            operations.reads,
          )
          is Err(issue) {
          return Err(issue)
        }
        if !@host.client_keyed_native_activation_matches(
            original,
            self.request,
            self.compiled,
            self.definition,
            graph,
          ) {
          return Err(ForeignRun)
        }
        match read_client_journal_value(host.database, table, key, reads) {
          Ok(_) => return Err(ChangedIntent)
          Err(@sqlite.NotFound) => ()
          Err(issue) => return Err(Physical(issue))
        }
        let usage = match
          read_client_journal_capacity(host.database, table, scope, operations) {
          Ok(value) => value
          Err(@sqlite.NotFound) if original.batch_index == 0 =>
            { reserved_bytes: 0L, reserved_objects: 0L, }
          Err(@sqlite.NotFound) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
        if original.batch_count < 1 ||
          original.batch_index < 0 ||
          original.batch_index >= original.batch_count ||
          usage.reserved_objects != original.batch_index.to_int64() {
          return Err(CustodyLost)
        }
        // Pure correspondence/read refusals above have attempted no mutation.
        // Retain uncertainty before entering the first fallible durable write.
        entry.attempted = true
        match
          grow_client_journal_key_capacity(
            host.database,
            table,
            scope,
            usage,
            body.length().to_int64(),
            1L,
            self.capture.max_snapshot_bytes,
            original.batch_count.to_int64(),
            operations,
          ) {
          Ok(_) => ()
          Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
          Err(issue) => return Err(Physical(issue))
        }
        insert_client_journal_value(host.database, table, key, body, operations)
        .map(revision => entry.activation_revision = Some(revision))
        .map_err(issue => Physical(issue))
      },
      reads~,
    )
    // Keep a known COMMIT even if the following Read/current return fails.
    if result is Ok(_) && entry.activation is Retaining(held) {
      // The durable original is now in the Journal. Do not retain the whole
      // lookup/Request graph past its own payload retirement through this
      // persistence observation. An uncertain transaction keeps that original.
      entry.activation = Recorded(held.batch_index)
    }
    result.map_err(issue => Journal(issue))
  })
  result.map_err(issue => Original(issue))
}
