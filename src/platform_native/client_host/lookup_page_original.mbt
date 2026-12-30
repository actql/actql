///|
// Exact immutable metadata and actual logical preimages, not a second
// serializer of Source rows or a copied Request. No physical success is inferred.
fn native_lookup_page_body(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  page : @host.ClientKeyedNativeCapturedPage,
  bound : Int32,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  Ok(
    @utf8.encode(
      @host.encode_client_lookup_page_original(
        page,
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
/// Persist ONE captured page under the SAME original activation, Run and
/// captured Journal Read. Only the actual Native Source can retain/match this
/// page original; a separately sealed JSON envelope does not enter this path.
pub fn NativeClientMockModelWork::persist_lookup_page_in_original_read(
  self : Self,
  source : @row_file.NativeRelationFileCapture,
  page : @host.ClientKeyedNativeCapturedPage,
) -> Result[Unit, NativeClientMockModelIssue] {
  self.persist_original_lookup_page(page, () => {
    source.keyed_captured_page_matches(
      page,
      self.request,
      self.compiled,
      self.definition,
      self.graph,
    )
  })
}

///|
// Ordinals restart for each lookup. The slot identifies the activation
// across occurrences; the ordinal must match within that original batch.
fn recorded_lookup_page_entry(
  entries : Array[NativeMockLookupJournalEntry],
  slot_cid : String,
  batch_index : Int32,
) -> NativeMockLookupJournalEntry? {
  guard entries.iter().find_first(entry => entry.slot_cid == slot_cid)
    is Some(entry) &&
    entry.activation is Recorded(index) &&
    index == batch_index &&
    !entry.page_attempted &&
    !entry.page_recorded &&
    entry._retained_page is None else {
    return None
  }
  Some(entry)
}

///|
fn NativeClientMockModelWork::persist_original_lookup_page(
  self : Self,
  page : @host.ClientKeyedNativeCapturedPage,
  matches : () -> Bool,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.first_start is Some(_) &&
    self.lookup_entries is Some(entries) &&
    recorded_lookup_page_entry(entries, page.call_slot_cid, page.batch_index)
    is Some(entry) &&
    entry.activation_body is Some(activation_body) &&
    entry.activation_revision is Some(activation_revision) else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let fixed = "{\"adoption\":\"\",\"event\":\"\",\"raw\":\"\",\"page_value_wire\":\"\",\"page_schema_wire\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"version\":\"actql-native-lookup-page-original/0.1\"}"
    .length()
    .to_int64()
  let units = @publication.publication_contract_json(page.adoption)
    .length()
    .to_int64() +
    @publication.publication_contract_json(page.event).length().to_int64() +
    @publication.publication_contract_json(page.raw).length().to_int64() +
    page.body.length().to_int64() +
    page.schema_wire.length().to_int64() +
    @host.client_request_scope_cid(self.request).length().to_int64() +
    @publication.publication_contract_identity(self.definition)
    .length()
    .to_int64()
  guard @execution.checked_preparation_add_product(fixed, units, 6L)
    is Some(bound) &&
    bound > 0L &&
    bound < 2147483519L &&
    bound <= self.capture.max_snapshot_bytes &&
    @execution.preparation_array_representation(2L, 7L, false) is Some(fields) &&
    @execution.compose_preparation_representation([
      fields,
      {
        // Original page Some H1/R1/W1; seven name/text pairs; current-Read
        // closure5R1W and transaction closure11R. Actual retained activation
        // Bytes coexist with the Journal read and encoded page below.
        record_headers: 11L,
        reference_slots: 31L,
        scalar_words: 2L,
        owned_utf16_units: 4L *
        @publication.publication_contract_identity(self.definition)
        .length()
        .to_int64() +
        4L +
        page.batch_plan_cid.length().to_int64() +
        page.call_slot_cid.length().to_int64(),
        owned_wire_bytes: activation_body.length().to_int64(),
      },
    ])
    is Some(controls) else {
    return Err(Encoding)
  }
  match
    self.capture.prepare_model_entry_construction(
      Some(bound.to_int()),
      nodes=9,
      additional=Some((activation_body.length(), 15, 2)),
      additional_controls=Some(controls),
    ) {
    Err(issue) => return Err(Original(issue))
    Ok(_) => ()
  }
  guard !self.closing &&
    !self.closed &&
    !entry.page_attempted &&
    !entry.page_recorded &&
    entry._retained_page is None else {
    return Err(ForeignOriginal)
  }
  // Retain this original before entering any fallible durable operation.
  entry._retained_page = Some(page)
  let result = self.capture.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    guard !self.closing && !self.closed && matches() else {
      return Err(Journal(ForeignRun))
    }
    let body = match
      native_lookup_page_body(
        self.request,
        self.definition,
        page,
        bound.to_int(),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let run = @publication.publication_contract_identity(self.definition)
    let key = run + ":" + page.call_slot_cid
    let scope = run + ":" + page.batch_plan_cid
    let table = "client_lookup_page_originals"
    let reads = Some(operations.reads)
    let result = host.journal.transaction_with_reads(
      () => {
        let record = match host.journal.retained(self.request, reads~) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        if !record.dispatch_reserved ||
          !record.physical_start_claimed ||
          record.effect_material_originals is None ||
          record.checkpoint is Some(_) ||
          @publication.publication_contract_identity(record.definition) != run {
          return Err(ForeignRun)
        }
        let stored_activation = match
          read_client_journal_value(
            host.database,
            "client_lookup_activation_originals",
            key,
            reads,
          ) {
          Ok(value) => value
          Err(@sqlite.NotFound) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
        if stored_activation.revision != activation_revision ||
          stored_activation.body != activation_body {
          return Err(CustodyLost)
        }
        match read_client_journal_value(host.database, table, key, reads) {
          Ok(_) => return Err(ChangedIntent)
          Err(@sqlite.NotFound) => ()
          Err(issue) => return Err(Physical(issue))
        }
        let usage = match
          read_client_journal_capacity(host.database, table, scope, operations) {
          Ok(value) => value
          Err(@sqlite.NotFound) if page.batch_index == 0 =>
            { reserved_bytes: 0L, reserved_objects: 0L, }
          Err(@sqlite.NotFound) => return Err(CustodyLost)
          Err(issue) => return Err(Physical(issue))
        }
        if usage.reserved_objects != page.batch_index.to_int64() || !matches() {
          return Err(ForeignRun)
        }
        // Clock is external too. Check its actual fixed activation deadline at
        // the mutation boundary, then retain the same pure Source association.
        guard @values.timestamp_epoch_milliseconds((self.current_time)())
          is Some(now) &&
          now < page.deadline_epoch_ms &&
          matches() else {
          return Err(ForeignRun)
        }
        // Any failed/ambiguous mutation now remains on this SAME entry. It
        // cannot become a retry, a second adoption or physical cleanup ACK.
        entry.page_attempted = true
        match
          grow_client_journal_key_capacity(
            host.database,
            table,
            scope,
            usage,
            body.length().to_int64(),
            1L,
            self.capture.max_snapshot_bytes,
            entries.length().to_int64(),
            operations,
          ) {
          Ok(_) => ()
          Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
          Err(issue) => return Err(Physical(issue))
        }
        if !matches() {
          return Err(ForeignRun)
        }
        insert_client_journal_value(host.database, table, key, body, operations)
        .map(_ => ())
        .map_err(issue => Physical(issue))
      },
      reads~,
    )
    // Retain known COMMIT before the outer Read/current return can fail.
    if result is Ok(_) {
      entry.page_recorded = true
      entry.activation_body = None
      entry._retained_page = None
    }
    result.map_err(issue => Journal(issue))
  })
  result.map_err(issue => Original(issue))
}

///|
/// Reopen the immutable page pair under the original claim fence. Reading
/// these Journal values does not install a first start or any dispatch right.
fn NativeClientMockModelWork::read_model_lookup_pages(
  self : Self,
  claim : NativeClaimedModelResume,
  snapshot : @host.ClientLookupReconstruction,
  limits : @execution.RetainedRowDecodeLimits,
) -> Result[Array[@host.ClientLookupOriginalPage], NativeLocalAdoptionIssue] {
  let run = @publication.publication_contract_identity(self.definition)
  let scope = @host.client_request_scope_cid(self.request)
  self.capture.with_original_journal_queries((host, queries) => {
    let reads = queries.access()
    queries.with_original_journal_snapshot(reads, () => {
      guard self.claimed_model_resume() is Some(original) &&
        physical_equal(original, claim) &&
        !self.closed &&
        !self.closing &&
        run == claim.selected.run_definition_cid() &&
        require_resumed_effect_model_progress(
          host.journal,
          reads,
          claim,
          (self.current_time)(),
        )
        is Ok(record) else {
        return Err(Journal(AuthorizationDenied))
      }
      let pages = Array(capacity=snapshot.bindings.length())
      for index, binding in snapshot.bindings {
        let key = run + ":" + binding.slot
        fn read_original(
          table : String,
        ) -> Result[Bytes, NativeLocalAdoptionIssue] {
          match
            read_client_journal_value(host.database, table, key, Some(reads)) {
            Ok(value) => Ok(value.body)
            Err(@sqlite.NotFound) => Err(Journal(CustodyLost))
            Err(issue) => Err(Journal(Physical(issue)))
          }
        }
        let activation = match
          read_original("client_lookup_activation_originals") {
          Ok(body) => body
          Err(issue) => return Err(issue)
        }
        let page = match read_original("client_lookup_page_originals") {
          Ok(body) => body
          Err(issue) => return Err(issue)
        }
        for body in [activation, page] {
          guard body.length() <= limits.max_bytes &&
            @local.model_recovery_snapshot_capacity(
              body.length(),
              Int32::min(limits.max_nodes, body.length()),
              limits.max_depth,
            )
            is Some(quote) else {
            return Err(Journal(CapacityExceeded))
          }
          if queries.fund_read_metadata(
              @execution.execution_capacity_retained_bytes(quote),
              @execution.execution_capacity_execution_bytes(quote),
            )
            is Err(issue) {
            return Err(Journal(issue))
          }
        }
        guard binding.read_page(
            activation,
            page,
            snapshot.done.receipt,
            index,
            run,
            scope,
            limits.max_bytes,
            limits.max_nodes,
            limits.max_depth,
          )
          is Some(saved) else {
          return Err(Journal(CustodyLost))
        }
        pages.push(saved)
      }
      guard !self.closed &&
        !self.closing &&
        claim.owns_recorded_model_response(record, (self.current_time)()) else {
        return Err(Journal(AuthorizationDenied))
      }
      host.journal
      .recheck_model_run_cut(self.request, reads)
      .map(_ => pages)
      .map_err(issue => Journal(issue))
    })
  })
}
