///|
// One original's persistence observation in the existing Work/Journal, not a
// Source, Ledger, cleanup owner or issuer. Retained BEFORE first fallible I/O.
priv struct NativeLookupJournalEntry {
  slot_cid : String
  mut _retained_original : @host.ClientKeyedNativeActivation?
  mut attempted : Bool
  mut recorded : Bool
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
  bound : Int,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  try {
    let writer = @encode.writer(bound, 15, 2)
    @encode.begin_object(writer)
    for
      (name, contract) in [
        ("activation", original.activation),
        ("batch_plan", original.batch),
        ("call_slot", original.slot),
        ("key_set", original.keys),
        ("request", original.semantic_request),
        ("transport", original.transport),
      ] {
      @encode.key(writer, name)
      @encode.string_value(
        writer,
        @publication.publication_contract_json(contract),
      )
    }
    @encode.key(writer, "request_scope_cid")
    @encode.string_value(writer, @host.client_request_scope_cid(request))
    @encode.key(writer, "run_definition_cid")
    @encode.string_value(
      writer,
      @publication.publication_contract_identity(definition),
    )
    for
      (name, value) in [
        ("batch_index", original.batch_index.to_int64()),
        ("batch_count", original.batch_count.to_int64()),
        ("reserved_wire_bytes", original.reserved_wire_bytes),
        ("reserved_decoded_bytes", original.reserved_decoded_bytes),
        ("reserved_duration_ms", original.reserved_duration_ms),
      ] {
      @encode.key(writer, name)
      @encode.number_value(writer, value.to_double())
    }
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-native-lookup-activation-original/0.1")
    @encode.end_object(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
// The captured Read owns this transaction for any Native lookup supplier.
// Before attempting a write, verify the same retained Run, immutable slot,
// and prefix of the original batch on this one Database.
fn persist_native_lookup_activation_record(
  journal : NativeClientRunJournal,
  operations : NativeClientJournalOperationAccess,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  original : @host.ClientKeyedNativeActivation,
  entry : NativeLookupJournalEntry,
  body : Bytes,
  max_snapshot_bytes : Int64,
  current : (NativeClientRunRecord) -> Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  // Preserve the exact already encoded original for the later adoption
  // transaction; compare its stored bytes, never reconstruct an activation.
  entry.activation_body = Some(body)
  let table = "client_lookup_activation_originals"
  let run = @publication.publication_contract_identity(definition)
  let scope = run +
    ":" +
    @publication.publication_contract_identity(original.batch)
  let key = run +
    ":" +
    @publication.publication_contract_identity(original.slot)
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
        @publication.publication_contract_identity(record.definition) != run ||
        !current(record) {
        return Err(ForeignRun)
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
      // Construction and read callbacks may retire the same original.
      // Refuse before the first durable mutation if currentness was lost.
      if !current(record) {
        return Err(ForeignRun)
      }
      entry.attempted = true
      match
        grow_client_journal_key_capacity(
          journal.database,
          table,
          scope,
          usage,
          body.length().to_int64(),
          1L,
          max_snapshot_bytes,
          original.batch_count.to_int64(),
          Some(operations),
        ) {
        Ok(_) => ()
        Err(@sqlite.CapacityExceeded) => return Err(CapacityExceeded)
        Err(issue) => return Err(Physical(issue))
      }
      insert_client_journal_value(
        journal.database,
        table,
        key,
        body,
        Some(operations),
      )
      .map(revision => entry.activation_revision = Some(revision))
      .map_err(issue => Physical(issue))
    },
    reads=Some(operations.reads),
  )
  // Keep a known COMMIT even if the following Read/current return fails.
  if result is Ok(_) {
    entry.recorded = true
    // The durable original is now in the Journal. Do not retain the whole
    // lookup/Request graph past its own payload retirement through this
    // persistence observation. An uncertain transaction keeps that original.
    entry._retained_original = None
  }
  result
}

///|
fn native_lookup_activation_geometry(
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  original : @host.ClientKeyedNativeActivation,
  entry_count : Int64,
  max_snapshot_bytes : Int64,
) -> (Int, @execution.PreparationRepresentationUnits)? {
  // Exact punctuation/field names and the longest admitted scalar spellings;
  // only the eight original Strings below need JSON escape expansion.
  let fixed = "{\"activation\":\"\",\"batch_plan\":\"\",\"call_slot\":\"\",\"key_set\":\"\",\"request\":\"\",\"transport\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"batch_index\":2147483647,\"batch_count\":2147483647,\"reserved_wire_bytes\":9007199254740991,\"reserved_decoded_bytes\":9007199254740991,\"reserved_duration_ms\":9007199254740991,\"version\":\"actql-native-lookup-activation-original/0.1\"}"
    .length()
    .to_int64()
  let units = @host.client_request_scope_cid(request).length().to_int64() +
    @publication.publication_contract_identity(definition).length().to_int64() +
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
    bound <= max_snapshot_bytes &&
    @execution.preparation_array_representation(1L, entry_count, true)
    is Some(array) &&
    @execution.preparation_array_representation(2L, 11L, false) is Some(fields) &&
    @execution.compose_preparation_representation([
      array,
      fields,
      {
        // Entry H1/R5/W4 plus original/body Some H2/R2/W2 and revision
        // Some H1/W1, six (name,contract)
        // and five (name,count) pairs,
        // and current-Read (3Refs+bound Int) / transaction (9Refs) closures.
        // Both final scope/key Strings and their concatenation intermediates.
        record_headers: 21L,
        reference_slots: 36L,
        scalar_words: 15L,
        owned_utf16_units: 4L *
        @publication.publication_contract_identity(definition)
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
    return None
  }
  Some((bound.to_int(), controls))
}

///|
/// Persist only this original accepted Run's selected first Native attempt.
/// The same captured Read, epoch and Journal transaction own currentness and
/// capacity. Existing or ambiguous entries never authorize another dispatch.
/// Successful COMMIT is retained before any fallible return/current boundary;
/// even that historical observation is not current Source permission or ACK.
pub fn NativeClientMockModelWork::persist_lookup_activation_in_original_read(
  self : Self,
  original : @host.ClientKeyedNativeActivation,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.first_start is Some(_) &&
    self.lookup_entries is Some(entries) else {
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
  guard native_lookup_activation_geometry(
      self.request,
      self.definition,
      original,
      entries.length().to_int64() + 1L,
      self.capture.max_snapshot_bytes,
    )
    is Some((bound, controls)) else {
    return Err(Encoding)
  }
  match
    self.capture.prepare_model_entry_construction(
      Some(bound),
      nodes=15,
      additional_controls=Some(controls),
    ) {
    Err(issue) => return Err(Original(issue))
    Ok(_) => ()
  }
  let entry = {
    slot_cid: @publication.publication_contract_identity(original.slot),
    _retained_original: Some(original),
    attempted: false,
    recorded: false,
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
        self.graph,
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
        bound,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    persist_native_lookup_activation_record(
      host.journal,
      operations,
      self.request,
      self.definition,
      original,
      entry,
      body,
      self.capture.max_snapshot_bytes,
      _ => {
        @host.client_keyed_native_activation_matches(
          original,
          self.request,
          self.compiled,
          self.definition,
          self.graph,
        )
      },
    ).map_err(issue => Journal(issue))
  })
  result.map_err(issue => Original(issue))
}

///|
/// The one pending Source-only activation under the existing capture. The
/// caller retains it before entering SQLite and until its page duty returns.
struct NativeLocalEffectLookupActivation {
  capture : NativeLocalJournalCapture
  first : NativeClientWorkFirstStart
  parent : @host.ClientEffectKeyedOriginal
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
  source_connection : String
  entry : NativeLookupJournalEntry
  bound : Int
  batch_count : Int64
  mut entered : Bool
  mut acknowledged : Bool
  mut page_entered : Bool
  mut confirmed_page : @host.ClientKeyedNativeCapturedPage?
  mut transaction_unknown : Bool
}

///|
/// Fund this exact typed activation on the captured Journal Read before
/// retaining it. No database mutation or physical Content occurs here.
pub fn NativeLocalJournalCapture::prepare_effect_lookup_activation(
  self : Self,
  first : NativeClientWorkFirstStart,
  parent : @host.ClientEffectKeyedOriginal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  declaration : @rows.RowDeclaration,
  original : @host.ClientKeyedNativeActivation,
) -> Result[NativeLocalEffectLookupActivation, NativeLocalAdoptionIssue] {
  guard !self.closing &&
    self.opening is JournalAcquired(host) &&
    physical_equal(host.journal, first.journal) &&
    original.issuer_id == host.adoption_cid() &&
    physical_equal(first.request, request) &&
    @publication.publication_contract_identity(definition) ==
    first.definition_cid &&
    @host.client_effect_keyed_native_activation_matches_file_declaration(
      original, request, parent, declaration,
    ) else {
    return Err(Journal(ForeignRun))
  }
  guard native_lookup_activation_geometry(
      request,
      definition,
      original,
      1L,
      self.max_snapshot_bytes,
    )
    is Some((bound, controls)) else {
    return Err(ConfigurationLimit)
  }
  self
  .prepare_model_entry_construction(
    Some(bound),
    nodes=15,
    additional_controls=Some({
      ..controls,
      record_headers: controls.record_headers + 1L,
      reference_slots: controls.reference_slots + 8L,
      scalar_words: controls.scalar_words + 6L,
    }),
  )
  .map(_ => {
    capture: self,
    first,
    parent,
    request,
    definition,
    source_connection: declaration.connector_id,
    bound,
    batch_count: original.batch_count.to_int64(),
    entered: false,
    acknowledged: false,
    page_entered: false,
    confirmed_page: None,
    transaction_unknown: false,
    entry: {
      slot_cid: @publication.publication_contract_identity(original.slot),
      _retained_original: Some(original),
      attempted: false,
      recorded: false,
      activation_body: None,
      activation_revision: None,
      _retained_page: None,
      page_attempted: false,
      page_recorded: false,
    },
  })
}

///|
/// The one writable attempt on the same accepted Run, start claim and
/// captured Read. Even a lost reply spends this entry; only a known return
/// and renewed original currentness allow the caller to continue.
pub fn NativeLocalEffectLookupActivation::persist_in_original_read(
  self : Self,
  principal : String,
  control_connection : String,
  now_utc : () -> String,
  owner_current : () -> Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.entered && self.entry._retained_original is Some(original) else {
    return Err(Journal(ChangedIntent))
  }
  self.entered = true
  let persisted = self.capture.with_local_effect_start_authority(
    self.request,
    principal,
    control_connection,
    owner_current,
    Some((self.source_connection, "contents")),
    (journal, operations, current) => {
      let matches = () => {
        @values.timestamp_epoch_milliseconds(now_utc()) is Some(now) &&
        now < original.deadline_epoch_ms &&
        current() &&
        @host.client_effect_keyed_native_activation_matches(
          original,
          self.request,
          self.parent,
        )
      }
      guard physical_equal(self.first.journal, journal) &&
        self.capture.opening is JournalAcquired(host) &&
        original.issuer_id == host.adoption_cid() &&
        matches() else {
        return Err(Journal(ForeignRun))
      }
      let body = match
        native_lookup_activation_body(
          self.request,
          self.definition,
          original,
          self.bound,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      match
        persist_native_lookup_activation_record(
          journal,
          operations,
          self.request,
          self.definition,
          original,
          self.entry,
          body,
          self.capture.max_snapshot_bytes,
          record => {
            !record.cancellation_requested() &&
            record.revision >= self.first.observed_revision &&
            matches()
          },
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
    Ok(_) => self.acknowledged = true
    Err(issue) => self.transaction_unknown = native_lookup_commit_unknown(issue)
  }
  persisted
}

///|
fn native_lookup_commit_unknown(issue : NativeLocalAdoptionIssue) -> Bool {
  match issue {
    OriginalResourceLeave(Some(original), _) =>
      native_lookup_commit_unknown(original)
    _ => issue.requires_transaction_reconciliation()
  }
}

///|
/// The original activation/page still owns an unresolved transaction.
pub fn NativeLocalEffectLookupActivation::needs_reconciliation(
  self : Self,
) -> Bool {
  self.transaction_unknown
}
