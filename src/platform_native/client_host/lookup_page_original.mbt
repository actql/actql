///|
// Exact immutable metadata and actual logical preimages, not a second
// serializer of Source rows or a copied Request. No physical success is inferred.
fn native_lookup_page_body(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  page : @host.ClientKeyedNativeCapturedPage,
  bound : Int,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  try {
    let writer = @encode.writer(bound, 9, 2)
    @encode.begin_object(writer)
    for
      (name, text) in [
        ("adoption", @publication.publication_contract_json(page.adoption)),
        ("event", @publication.publication_contract_json(page.event)),
        ("raw", @publication.publication_contract_json(page.raw)),
        ("page_value_wire", page.body),
        ("page_schema_wire", page.schema_wire),
        ("request_scope_cid", @host.client_request_scope_cid(request)),
        (
          "run_definition_cid",
          @publication.publication_contract_identity(definition),
        ),
      ] {
      @encode.key(writer, name)
      @encode.string_value(writer, text)
    }
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-native-lookup-page-original/0.1")
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn native_lookup_page_geometry(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  page : @host.ClientKeyedNativeCapturedPage,
  activation_bytes : Int,
  max_snapshot_bytes : Int64,
) -> (Int, @execution.PreparationRepresentationUnits)? {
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
    @host.client_request_scope_cid(request).length().to_int64() +
    @publication.publication_contract_identity(definition).length().to_int64()
  guard @execution.checked_preparation_add_product(fixed, units, 6L)
    is Some(bound) &&
    bound > 0L &&
    bound < 2147483519L &&
    bound <= max_snapshot_bytes &&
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
        @publication.publication_contract_identity(definition)
        .length()
        .to_int64() +
        4L +
        page.batch_plan_cid.length().to_int64() +
        page.call_slot_cid.length().to_int64(),
        owned_wire_bytes: activation_bytes.to_int64(),
      },
    ])
    is Some(controls) else {
    return None
  }
  Some((bound.to_int(), controls))
}

///|
// Both Native suppliers use the original activation's exact persisted bytes
// and revision before advancing this Page prefix on the same captured Read.
fn persist_native_lookup_page_record(
  journal : NativeClientRunJournal,
  operations : NativeClientJournalOperationAccess,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  page : @host.ClientKeyedNativeCapturedPage,
  entry : NativeLookupJournalEntry,
  activation_body : Bytes,
  activation_revision : Int64,
  body : Bytes,
  max_snapshot_bytes : Int64,
  batch_count : Int64,
  ready_to_mutate : (NativeClientRunRecord) -> Bool,
  ready_to_insert : (NativeClientRunRecord) -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let run = @publication.publication_contract_identity(definition)
  let key = run + ":" + page.call_slot_cid
  let scope = run + ":" + page.batch_plan_cid
  let table = "client_lookup_page_originals"
  let result = journal.transaction_with_reads(
    () => {
      let record = match
        journal.retained(request, reads=Some(operations.reads)) {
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
          journal.database,
          "client_lookup_activation_originals",
          key,
          Some(operations.reads),
        ) {
        Ok(value) => value
        Err(@sqlite.NotFound) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
      if stored_activation.revision != activation_revision ||
        stored_activation.body != activation_body {
        return Err(CustodyLost)
      }
      match
        read_client_journal_value(
          journal.database,
          table,
          key,
          Some(operations.reads),
        ) {
        Ok(_) => return Err(ChangedIntent)
        Err(@sqlite.NotFound) => ()
        Err(issue) => return Err(Physical(issue))
      }
      let usage = match
        read_client_journal_capacity(
          journal.database,
          table,
          scope,
          Some(operations),
        ) {
        Ok(value) => value
        Err(@sqlite.NotFound) if page.batch_index == 0 =>
          { reserved_bytes: 0L, reserved_objects: 0L, }
        Err(@sqlite.NotFound) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
      // Scope and the exact Source Page must survive the final read before
      // advancing this batch's original capacity or inserting a page.
      if usage.reserved_objects != page.batch_index.to_int64() ||
        !ready_to_mutate(record) {
        return Err(ForeignRun)
      }
      // Any failed/ambiguous mutation now remains on this SAME entry. It
      // cannot become a retry, a second adoption or physical cleanup ACK.
      entry.page_attempted = true
      match
        grow_client_journal_key_capacity(
          journal.database,
          table,
          scope,
          usage,
          body.length().to_int64(),
          1L,
          max_snapshot_bytes,
          batch_count,
          Some(operations),
        ) {
        Ok(_) => ()
        Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
        Err(issue) => return Err(Physical(issue))
      }
      if !ready_to_insert(record) {
        return Err(ForeignRun)
      }
      insert_client_journal_value(
        journal.database,
        table,
        key,
        body,
        Some(operations),
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    },
    reads=Some(operations.reads),
  )
  // Retain known COMMIT before the outer Read/current return can fail.
  if result is Ok(_) {
    entry.page_recorded = true
    entry.activation_body = None
    entry._retained_page = None
  }
  result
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
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.first_start is Some(_) &&
    self.lookup_entries is Some(entries) &&
    entries.get(page.batch_index) is Some(entry) &&
    entry.slot_cid == page.call_slot_cid &&
    entry.recorded &&
    !entry.page_attempted &&
    !entry.page_recorded &&
    entry._retained_page is None &&
    entry.activation_body is Some(activation_body) &&
    entry.activation_revision is Some(activation_revision) else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  guard native_lookup_page_geometry(
      self.request,
      self.definition,
      page,
      activation_body.length(),
      self.capture.max_snapshot_bytes,
    )
    is Some((bound, controls)) else {
    return Err(Encoding)
  }
  match
    self.capture.prepare_model_entry_construction(
      Some(bound),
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
    guard !self.closing &&
      !self.closed &&
      source.keyed_captured_page_matches(
        page,
        self.request,
        self.compiled,
        self.definition,
        self.graph,
      ) else {
      return Err(Journal(ForeignRun))
    }
    let body = match
      native_lookup_page_body(self.request, self.definition, page, bound) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    let matches = () => {
      source.keyed_captured_page_matches(
        page,
        self.request,
        self.compiled,
        self.definition,
        self.graph,
      )
    }
    persist_native_lookup_page_record(
      host.journal,
      operations,
      self.request,
      self.definition,
      page,
      entry,
      activation_body,
      activation_revision,
      body,
      self.capture.max_snapshot_bytes,
      entries.length().to_int64(),
      _ => {
        matches() &&
        @values.timestamp_epoch_milliseconds((self.current_time)()) is Some(now) &&
        now < page.deadline_epoch_ms &&
        matches()
      },
      _ => matches(),
    ).map_err(issue => Journal(issue))
  })
  result.map_err(issue => Original(issue))
}

///|
/// Persist the actual Source-only page for this acknowledged activation.
/// Both the original page and its separate physical stop duty survive an
/// unconfirmed journal write. The caller can assemble only on success.
pub fn NativeLocalEffectLookupActivation::persist_page_in_original_read(
  self : Self,
  source : @row_file.NativeRelationFileCapture,
  page : @host.ClientKeyedNativeCapturedPage,
  principal : String,
  control_connection : String,
  now_utc : () -> String,
  owner_current : () -> Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let entry = self.entry
  guard self.acknowledged &&
    !self.page_entered &&
    entry.recorded &&
    !entry.page_attempted &&
    !entry.page_recorded &&
    entry._retained_page is None &&
    entry.slot_cid == page.call_slot_cid &&
    page.batch_index >= 0 &&
    page.batch_index.to_int64() < self.batch_count &&
    entry.activation_body is Some(activation_body) &&
    entry.activation_revision is Some(activation_revision) &&
    source.effect_keyed_captured_page_matches(page, self.request, self.parent) else {
    return Err(Journal(ForeignRun))
  }
  self.page_entered = true
  guard native_lookup_page_geometry(
      self.request,
      self.definition,
      page,
      activation_body.length(),
      self.capture.max_snapshot_bytes,
    )
    is Some((bound, controls)) else {
    return Err(ConfigurationLimit)
  }
  match
    self.capture.prepare_model_entry_construction(
      Some(bound),
      nodes=9,
      additional=Some((activation_body.length(), 15, 2)),
      additional_controls=Some(controls),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  entry._retained_page = Some(page)
  let persisted = self.capture.with_local_effect_start_authority(
    self.request,
    principal,
    control_connection,
    owner_current,
    Some((self.source_connection, "contents")),
    (journal, operations, current) => {
      let matches = () => {
        @values.timestamp_epoch_milliseconds(now_utc()) is Some(now) &&
        now < page.deadline_epoch_ms &&
        current() &&
        source.effect_keyed_captured_page_matches(
          page,
          self.request,
          self.parent,
        )
      }
      guard physical_equal(journal, self.first.journal) && matches() else {
        return Err(Journal(ForeignRun))
      }
      let body = match
        native_lookup_page_body(self.request, self.definition, page, bound) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let eligible = (record : NativeClientRunRecord) => {
        !record.cancellation_requested() &&
        record.revision >= self.first.observed_revision &&
        matches()
      }
      match
        persist_native_lookup_page_record(
          journal,
          operations,
          self.request,
          self.definition,
          page,
          entry,
          activation_body,
          activation_revision,
          body,
          self.capture.max_snapshot_bytes,
          self.batch_count,
          eligible,
          eligible,
        ) {
        Err(issue) => return Err(Journal(issue))
        Ok(_) => ()
      }
      if !matches() {
        return Err(Journal(ForeignRun))
      }
      Ok(())
    },
  )
  match persisted {
    Ok(_) => self.confirmed_page = Some(page)
    Err(issue) => self.transaction_unknown = native_lookup_commit_unknown(issue)
  }
  persisted
}

///|
/// Enter from the retained Request execution after its Journal Read returned.
/// Lend that same Source capture to lookup assembly only once.
pub fn NativeLocalEffectLookupActivation::take_confirmed_page_capture(
  self : Self,
  source : @row_file.NativeRelationFileCapture,
  page : @host.ClientKeyedNativeCapturedPage,
) -> Result[@rows.RowKeyedSourceCapture, @row_file.NativeRelationFileIssue] {
  guard self.confirmed_page is Some(original) &&
    physical_equal(original, page) &&
    self.entry.page_recorded &&
    self.entry.slot_cid == page.call_slot_cid &&
    source.effect_keyed_captured_page_matches(page, self.request, self.parent) else {
    return Err(ForeignOriginal)
  }
  let captured = match source.keyed_capture() {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  // The Source's actual current check may reenter this loan or retire it.
  guard self.confirmed_page is Some(original) &&
    physical_equal(original, page) &&
    source.effect_keyed_captured_page_matches(page, self.request, self.parent) else {
    return Err(ForeignOriginal)
  }
  self.confirmed_page = None
  Ok(captured)
}
