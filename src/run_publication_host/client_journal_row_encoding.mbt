///|
pub const CLIENT_RUN_JOURNAL_BODY_BYTES : Int32 = 131072

///|
#derive(Eq, Debug)
pub(all) enum ClientJournalEncodingIssue {
  Encoding
  CapacityExceeded
}

///|
/// Serialization fields of the existing physical journal row, not admission,
/// authorization or execution state. Checkpoint and private originals remain
/// the original Owner-produced bytes; their validators run at readmission.
pub(all) struct ClientRunJournalEncoding {
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  dispatch_reserved : Bool
  physical_start_claimed : Bool
  cancellation_head : ClientAcceptedCancellationHead?
  publication_binding : String?
  publication_policy_originals : String?
  effect_material_originals : String?
  task_materials_cid : String?
  source_progress : String?
  checkpoint : String?
  debug_park : ClientDebugPark?
}

///|
pub fn ClientRunJournalEncoding::cancellation_requested(
  self : ClientRunJournalEncoding,
) -> Bool {
  self.cancellation_head is Some(_)
}

///|
/// Encode the current Run row within its existing limits. Its body carries
/// candidate data for the physical Journal transaction.
pub fn client_run_journal_row_body(
  record : ClientRunJournalEncoding,
  local_run_policy_originals~ : String? = None,
  run_observation_originals~ : String? = None,
  checkpoint_companion~ : Bool = false,
  measure_construction~ : Bool = false,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, ClientJournalEncodingIssue] {
  let request = match client_request_identity_record_wire(record.request) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  client_run_journal_row_body_from_wires(
    record,
    request,
    @publication.publication_contract_json(record.definition),
    local_run_policy_originals~,
    run_observation_originals~,
    checkpoint_companion~,
    before_construction~,
    measure_construction~,
  )
}

///|
// Closed internal codec route. Both callers already have the canonical wires
// of their typed request and Definition; this adds no public wire factory.
fn client_run_journal_row_body_from_wires(
  record : ClientRunJournalEncoding,
  request : String,
  definition : String,
  local_run_policy_originals~ : String? = None,
  run_observation_originals~ : String? = None,
  comparison_bytes~ : Int32? = None,
  checkpoint_companion~ : Bool = false,
  legacy_cancellation~ : Bool? = None,
  measure_construction~ : Bool = false,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, ClientJournalEncodingIssue] {
  if (checkpoint_companion && record.checkpoint is None) ||
    (legacy_cancellation is Some(_) && record.cancellation_head is Some(_)) {
    return Err(Encoding)
  }
  if local_run_policy_originals is Some(wire) &&
    @scalar.admit_utf8_length(wire, 8192) is Err(_) {
    return Err(CapacityExceeded)
  }
  if record.task_materials_cid is Some(cid) && !valid_client_request_cid(cid) {
    return Err(Encoding)
  }
  match (record.physical_start_claimed, record.source_progress) {
    (false, None) => ()
    (true, Some(progress)) if !progress.is_empty() => ()
    _ => return Err(Encoding)
  }
  if record.debug_park is Some(park) && !park.valid() {
    return Err(Encoding)
  }
  // Derive constructor geometry from immutable originals; this is not a new
  // allowance. Only the observation field may exceed the legacy row profile.
  let version = if checkpoint_companion {
    "actql-native-client-run-row-with-effect-ledger/0.1"
  } else {
    "actql-native-client-run-row/0.1"
  }
  let fixed = "{\"cancellation_head\":null,\"checkpoint\":null,\"dispatch_reserved\":false,\"effect_material_originals\":\"\",\"local_run_policy_originals\":\"\",\"physical_start_claimed\":false,\"publication_binding\":null,\"publication_policy_originals\":\"\",\"request\":\"\",\"run_definition\":\"\",\"run_observation_originals\":\"\",\"task_materials_cid\":\"\",\"version\":\"\"}"
    .length()
    .to_int64() +
    version.length().to_int64() +
    record.debug_park.map(ClientDebugPark::row_member_bound).unwrap_or(0L) +
    (if record.source_progress is Some(_) {
      "source_progress".length().to_int64() + 6L
    } else {
      0L
    }) +
    (if legacy_cancellation is Some(_) {
      // Bound the canonical old field by its longer Bool spelling.
      "\"cancellation_requested\":false".length().to_int64() -
      "\"cancellation_head\":null".length().to_int64()
    } else if record.cancellation_head is Some(_) {
      // The nominal head contains a lowercase 64-byte key and an admitted
      // positive Int revision. Their strings do not expand under escaping.
      "{\"observed_revision\":\"\",\"record_key\":\"\"}".length().to_int64() +
      64L +
      10L -
      4L
    } else {
      0L
    })
  let other_units = request.length().to_int64() +
    definition.length().to_int64() +
    record.checkpoint.map(value => value.length().to_int64()).unwrap_or(0L) +
    record.publication_binding
    .map(value => value.length().to_int64())
    .unwrap_or(0L) +
    record.publication_policy_originals
    .map(value => value.length().to_int64())
    .unwrap_or(0L) +
    record.effect_material_originals
    .map(value => value.length().to_int64())
    .unwrap_or(0L) +
    record.task_materials_cid
    .map(value => value.length().to_int64())
    .unwrap_or(0L) +
    record.source_progress.map(value => value.length().to_int64()).unwrap_or(0L) +
    local_run_policy_originals
    .map(value => value.length().to_int64())
    .unwrap_or(0L)
  let observation_units = run_observation_originals
    .map(value => value.length().to_int64())
    .unwrap_or(0L)
  let (maximum, construction_base) = match before_construction {
    None => (131072, 0L)
    Some(_) => {
      guard @execution.checked_preparation_add_product(fixed, other_units, 6L)
        is Some(base) &&
        @execution.checked_preparation_add_product(base, observation_units, 6L)
        is Some(bound) &&
        bound > 0L &&
        bound < 2147483519L else {
        return Err(CapacityExceeded)
      }
      (bound.to_int(), base)
    }
  }
  // A canonical comparison cannot construct beyond the already funded original
  // body, including rejected noncanonical candidates. Ordinary writers retain
  // their independently observed construction bound.
  let maximum = match comparison_bytes {
    Some(bytes) if bytes > 0 => Int32::min(maximum, bytes)
    Some(_) => return Err(CapacityExceeded)
    None => maximum
  }
  try {
    let batch_units = 65L * 256L
    let measured = if measure_construction {
      guard before_construction is Some(reserve) else { return Err(Encoding) }
      // The exact same emitter traverses borrowed fields first. Only its
      // syntax/control frame is live while measuring.
      match reserve(0, 32, 4) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let meter = @encode.measuring_writer(maximum, 32, 4)
      match
        write_original_client_run_journal_row(
          meter,
          record,
          request,
          definition,
          local_run_policy_originals,
          run_observation_originals,
          legacy_cancellation,
          version,
          maximum,
          0L,
          None,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let (bytes, nodes, depth) = @encode.finish_measurement_usage(meter)
      match reserve(bytes, nodes, depth) {
        Err(issue) => return Err(issue)
        Ok(_) => Some(bytes)
      }
    } else {
      None
    }
    if measured is None && before_construction is Some(reserve) {
      let initial = @execution.checked_preparation_add_product(
        construction_base,
        Int64::min(observation_units, batch_units),
        6L,
      ).unwrap()
      match reserve(Int64::min(initial, maximum.to_int64()).to_int(), 32, 4) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    }
    let writer = @encode.writer(measured.unwrap_or(maximum), 32, 4)
    let observed_field_bytes = match
      write_original_client_run_journal_row(
        writer,
        record,
        request,
        definition,
        local_run_policy_originals,
        run_observation_originals,
        legacy_cancellation,
        version,
        maximum,
        construction_base,
        if measured is Some(_) {
          None
        } else {
          before_construction
        },
      ) {
      Ok(bytes) => bytes
      Err(issue) => return Err(issue)
    }
    let (emitted, _, _) = @encode.writer_progress(writer)
    // The observed route enlarges only the private observation field, never
    // the combined legacy fields or their independent semantic limits.
    if (measured is Some(bytes) && bytes != emitted) ||
      emitted - observed_field_bytes > 131072 {
      return Err(CapacityExceeded)
    }
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn write_original_client_run_journal_row(
  writer : @encode.Writer,
  record : ClientRunJournalEncoding,
  request : String,
  definition : String,
  local_run_policy_originals : String?,
  run_observation_originals : String?,
  legacy_cancellation : Bool?,
  version : String,
  maximum : Int32,
  construction_base : Int64,
  before_construction : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[Int32, ClientJournalEncodingIssue] raise @encode.EncodeFailure {
  let batch_units = 65L * 256L
  let mut observed_field_bytes = 0
  @encode.begin_object(writer)
  if legacy_cancellation is Some(requested) {
    @encode.key(writer, "cancellation_requested")
    @encode.bool_value(writer, requested)
  } else {
    @encode.key(writer, "cancellation_head")
    match record.cancellation_head {
      None => @encode.null_value(writer)
      Some(head) => {
        @encode.begin_object(writer)
        @encode.key(writer, "observed_revision")
        @encode.string_value(writer, head.observed_revision.to_string())
        @encode.key(writer, "record_key")
        @encode.string_value(writer, head.record_key)
        @encode.end_object(writer)
      }
    }
  }
  @encode.key(writer, "checkpoint")
  match record.checkpoint {
    Some(value) => @encode.string_value(writer, value)
    None => @encode.null_value(writer)
  }
  if record.debug_park is Some(park) {
    @encode.key(writer, "debug_park")
    write_client_debug_park(writer, park)
  }
  @encode.key(writer, "dispatch_reserved")
  @encode.bool_value(writer, record.dispatch_reserved)
  // Optional private originals preserve absent-field bytes for older rows.
  if record.effect_material_originals is Some(original) {
    @encode.key(writer, "effect_material_originals")
    @encode.string_value(writer, original)
  }
  if local_run_policy_originals is Some(original) {
    @encode.key(writer, "local_run_policy_originals")
    @encode.string_value(writer, original)
  }
  @encode.key(writer, "physical_start_claimed")
  @encode.bool_value(writer, record.physical_start_claimed)
  @encode.key(writer, "publication_binding")
  match record.publication_binding {
    Some(value) => @encode.string_value(writer, value)
    None => @encode.null_value(writer)
  }
  // Omit absent originals: old retained rows keep their exact original bytes.
  if record.publication_policy_originals is Some(originals) {
    @encode.key(writer, "publication_policy_originals")
    @encode.string_value(writer, originals)
  }
  @encode.key(writer, "request")
  @encode.string_value(writer, request)
  @encode.key(writer, "run_definition")
  @encode.string_value(writer, definition)
  if run_observation_originals is Some(originals) {
    let (before_field, _, _) = @encode.writer_progress(writer)
    @encode.key(writer, "run_observation_originals")
    match before_construction {
      None => @encode.string_value(writer, originals)
      Some(reserve) => {
        let cursor = @encode.start_string_value(writer, originals)
        let mut done = false
        while !done {
          for _ in 0..<256 {
            if @encode.advance_string_value(cursor) {
              done = true
              break
            }
          }
          if !done {
            let (emitted, _, _) = @encode.writer_progress(writer)
            guard @execution.checked_preparation_add_product(
                construction_base + emitted.to_int64(),
                batch_units,
                6L,
              )
              is Some(next) else {
              return Err(CapacityExceeded)
            }
            match
              reserve(Int64::min(next, maximum.to_int64()).to_int(), 32, 4) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
          }
        }
      }
    }
    let (after_field, _, _) = @encode.writer_progress(writer)
    observed_field_bytes = after_field - before_field
  }
  if record.source_progress is Some(progress) {
    @encode.key(writer, "source_progress")
    @encode.string_value(writer, progress)
  }
  if record.task_materials_cid is Some(cid) {
    @encode.key(writer, "task_materials_cid")
    @encode.string_value(writer, cid)
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, version)
  @encode.end_object(writer)
  Ok(observed_field_bytes)
}

///|
/// Exact existing submitted-intent row encoding. The reference is the original
/// epoch Owner's wire; this writer does not admit it or claim durable custody.
pub fn client_submitted_intent_journal_row_body(
  reference_wire : String,
  intent : ClientSubmittedIntent,
  run_admission~ : (ClientRequestIdentity, String, Int64)? = None,
  run_state_original~ : String? = None,
  run_state_observation~ : (Int64, String?)? = None,
  preparation_checkpoint_cid~ : String? = None,
  preparation_problem~ : (String, String)? = None,
  restart_cid~ : String? = None,
  backed_extent~ : Int32? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, ClientJournalEncodingIssue] {
  if restart_cid is Some(cid) && !valid_client_request_cid(cid) {
    return Err(Encoding)
  }
  if preparation_checkpoint_cid is Some(cid) &&
    (
      !valid_client_request_cid(cid) ||
      run_admission is Some(_) ||
      preparation_problem is Some(_)
    ) {
    return Err(Encoding)
  }
  if preparation_problem is Some((code, classification)) {
    if run_admission is Some(_) ||
      run_state_original is Some(_) ||
      run_state_observation is Some(_) ||
      code.is_empty() ||
      @utf8.encode(code).length() > 256 ||
      ![
        "invalid_input", "requirements", "implementation_limit", "authorization",
        "operation_failed",
      ].contains(classification) {
      return Err(Encoding)
    }
    for character in code.iter() {
      if character.to_int() < 32 || character.to_int() == 127 {
        return Err(Encoding)
      }
    }
  }
  let wire = client_submitted_intent_wire(intent)
  // This physical profile is explicitly finite. Capacity does not classify
  // the caller's Program as invalid or provide permission to retry it.
  if before_construction is None && intent.wire_bytes > 65536 {
    return Err(CapacityExceeded)
  }
  if run_state_original is Some(original) &&
    (run_admission is None || @utf8.encode(original).length() > 131072) {
    return Err(CapacityExceeded)
  }
  if run_state_observation is Some((revision, key)) {
    if run_admission is None || revision < 0L || revision > 9007199254740991L {
      return Err(Encoding)
    }
    match key {
      None if revision != 0L || run_state_original is Some(_) =>
        return Err(Encoding)
      Some(value) if value.is_empty() || run_state_original is None =>
        return Err(Encoding)
      _ => ()
    }
  }
  // This original admission wire is bounded by its existing identity Owner.
  // Construct it once and retain it through the outer row writer.
  let admission_wire = run_admission.map(value => {
    client_submitted_run_admission_wire(value.0, value.1, value.2).map_err(_ => {
      ClientJournalEncodingIssue::Encoding
    })
  })
  let (maximum, construction_base) = match before_construction {
    None => (CLIENT_SUBMITTED_JOURNAL_BODY_BYTES, 0L)
    Some(_) => {
      // Complete fixed keys/punctuation/version, longest phase and null-key
      // spelling. Variable immutable Strings escape by at most six UTF8 bytes
      // per UTF16 unit. This is observed constructor geometry, not a quota.
      let fixed = "{\"intent\":\"\",\"phase\":\"preparation_failed\",\"preparation_problem_classification\":\"\",\"preparation_problem_code\":\"\",\"reference\":\"\",\"run_admission\":\"\",\"run_state_key\":null,\"run_state_original\":\"\",\"run_state_revision\":9007199254740991,\"version\":\"actql-native-client-submitted-intent-row/0.1\"}"
        .length()
        .to_int64()
      let fixed = fixed +
        preparation_checkpoint_cid
        .map(cid => {
          (",\"preparation_checkpoint_cid\":\"\"".length() + cid.length()).to_int64()
        })
        .unwrap_or(0L) +
        restart_cid
        .map(_ => ",\"restart_cid\":\"\"".length().to_int64())
        .unwrap_or(0L)
      let other_units = reference_wire.length().to_int64() +
        restart_cid.map(cid => cid.length().to_int64()).unwrap_or(0L) +
        admission_wire
        .map(value => value.map(wire => wire.length().to_int64()).unwrap_or(0L))
        .unwrap_or(0L) +
        run_state_original.map(value => value.length().to_int64()).unwrap_or(0L) +
        run_state_observation
        .map(value => value.1.map(key => key.length().to_int64()).unwrap_or(0L))
        .unwrap_or(0L) +
        preparation_problem
        .map(value => value.0.length().to_int64() + value.1.length().to_int64())
        .unwrap_or(0L)
      guard @execution.checked_preparation_add_product(fixed, other_units, 6L)
        is Some(base) &&
        @execution.checked_preparation_add_product(
          base,
          wire.length().to_int64(),
          6L,
        )
        is Some(bound) &&
        bound > 0L &&
        bound <= CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64() else {
        return Err(CapacityExceeded)
      }
      let extent = backed_extent.unwrap_or(bound.to_int())
      if extent <= 0 {
        return Err(CapacityExceeded)
      }
      (Int32::min(bound.to_int(), extent), base)
    }
  }
  try {
    // One real emission, not a size-only serialization followed by another
    // full traversal. The existing cursor emits at most 65 UTF16 units per
    // advance (including a crossing surrogate pair). Reserve a finite batch
    // before its constructor/growth, using actual prior writer progress.
    let batch_units = 65L * 256L
    if before_construction is Some(reserve) {
      let initial = @execution.checked_preparation_add_product(
        construction_base,
        Int64::min(wire.length().to_int64(), batch_units),
        6L,
      ).unwrap()
      match reserve(Int64::min(initial, maximum.to_int64()).to_int(), 16, 2) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
    }
    let writer = @encode.writer(maximum, 16, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "intent")
    match before_construction {
      None => @encode.string_value(writer, wire)
      Some(reserve) => {
        let cursor = @encode.start_string_value(writer, wire)
        let mut done = false
        while !done {
          for _ in 0..<256 {
            if @encode.advance_string_value(cursor) {
              done = true
              break
            }
          }
          if !done {
            let (emitted, _, _) = @encode.writer_progress(writer)
            guard @execution.checked_preparation_add_product(
                construction_base + emitted.to_int64(),
                batch_units,
                6L,
              )
              is Some(next) else {
              return Err(CapacityExceeded)
            }
            match
              reserve(Int64::min(next, maximum.to_int64()).to_int(), 16, 2) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
          }
        }
      }
    }
    match
      write_client_submitted_row_tail(
        writer,
        reference_wire,
        run_admission is Some(_),
        admission_wire,
        run_state_original,
        run_state_observation,
        preparation_checkpoint_cid,
        preparation_problem,
        restart_cid,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn write_client_submitted_row_tail(
  writer : @encode.Writer,
  reference_wire : String,
  ready : Bool,
  admission_wire : Result[String, ClientJournalEncodingIssue]?,
  run_state_original : String?,
  run_state_observation : (Int64, String?)?,
  preparation_checkpoint_cid : String?,
  preparation_problem : (String, String)?,
  restart_cid : String?,
) -> Result[Unit, ClientJournalEncodingIssue] raise @encode.EncodeFailure {
  @encode.key(writer, "phase")
  @encode.string_value(
    writer,
    if ready {
      "ready"
    } else if preparation_checkpoint_cid is Some(_) {
      "held"
    } else if preparation_problem is Some(_) {
      "preparation_failed"
    } else {
      "preparing"
    },
  )
  if preparation_checkpoint_cid is Some(cid) {
    @encode.key(writer, "preparation_checkpoint_cid")
    @encode.string_value(writer, cid)
  }
  if preparation_problem is Some((code, classification)) {
    @encode.key(writer, "preparation_problem_classification")
    @encode.string_value(writer, classification)
    @encode.key(writer, "preparation_problem_code")
    @encode.string_value(writer, code)
  }
  @encode.key(writer, "reference")
  @encode.string_value(writer, reference_wire)
  if restart_cid is Some(cid) {
    @encode.key(writer, "restart_cid")
    @encode.string_value(writer, cid)
  }
  if admission_wire is Some(original) {
    // Keep the old writer-first refusal precedence for explicit finite
    // callers: an invalid admission does not mask earlier output overflow.
    let wire = match original {
      Ok(wire) => wire
      Err(issue) => return Err(issue)
    }
    @encode.key(writer, "run_admission")
    @encode.string_value(writer, wire)
  }
  // Absence preserves legacy bytes. A present zero/NULL pair is issued only
  // with fresh acceptance by the physical Owner, never inferred on restore.
  if run_state_observation is Some((_, key)) {
    @encode.key(writer, "run_state_key")
    match key {
      Some(value) => @encode.string_value(writer, value)
      None => @encode.null_value(writer)
    }
  }
  if run_state_original is Some(original) {
    @encode.key(writer, "run_state_original")
    @encode.string_value(writer, original)
  }
  if run_state_observation is Some((revision, _)) {
    @encode.key(writer, "run_state_revision")
    @encode.decimal_number_value(writer, revision.to_string())
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-native-client-submitted-intent-row/0.1")
  @encode.end_object(writer)
  Ok(())
}

///|
/// Project the original candidate for the existing physical row writer.
/// Callers supply the authenticated candidate and its construction backing.
/// The preparing revision is the actual CAS coordinate, in decimal text.
pub fn client_submitted_run_candidate_wire(
  fields : (String, String, Bytes, Bytes, Bytes),
  issued~ : (Int64, Bytes)? = None,
  reference_locator~ : (String, Bytes)? = None,
  run_id_locator~ : ClientSavedRunIdLocatorPlan? = None,
  material_chunks~ : Array[(String, String)]? = None,
  preparing_revision~ : Int64,
) -> Result[String, ClientJournalEncodingIssue] {
  if preparing_revision < 0L || preparing_revision == 9223372036854775807L {
    return Err(Encoding)
  }
  if run_id_locator is Some(locator) &&
    (locator.request_key != fields.0 || locator.submission_key != fields.1) {
    return Err(Encoding)
  }
  try {
    // Allow the checked locator object plus up to three original Task chunks.
    // The existing complete transport byte allowance remains unchanged.
    let writer = @encode.writer(1048576, 29, 3)
    @encode.begin_object(writer)
    for
      (key, text) in [
        ("run_key", fields.0),
        ("submission_key", fields.1),
        ("preparing", @utf8.decode(fields.2)),
        ("run", @utf8.decode(fields.3)),
        ("submitted", @utf8.decode(fields.4)),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, text)
    }
    @encode.key(writer, "preparing_revision")
    @encode.string_value(writer, preparing_revision.to_string())
    if issued is Some((revision, count)) {
      @encode.key(writer, "issued_revision")
      @encode.string_value(writer, revision.to_string())
      @encode.key(writer, "issued_body")
      @encode.string_value(writer, @utf8.decode(count))
    }
    if reference_locator is Some((key, body)) {
      @encode.key(writer, "reference_locator")
      @encode.begin_object(writer)
      @encode.key(writer, "key")
      @encode.string_value(writer, key)
      @encode.key(writer, "body")
      @encode.string_value(writer, @utf8.decode(body))
      @encode.end_object(writer)
    }
    @encode.key(writer, "run_id_locator")
    match run_id_locator {
      None => @encode.null_value(writer)
      Some(locator) => {
        @encode.begin_object(writer)
        @encode.key(writer, "key")
        @encode.string_value(writer, locator.target.key)
        @encode.key(writer, "expected_revision")
        match locator.previous {
          None => @encode.null_value(writer)
          Some(row) => @encode.string_value(writer, row.revision.to_string())
        }
        @encode.key(writer, "expected_body")
        match locator.previous {
          None => @encode.null_value(writer)
          Some(row) => @encode.string_value(writer, @utf8.decode(row.body))
        }
        @encode.key(writer, "body")
        match locator.mutation {
          None => @encode.null_value(writer)
          Some(mutation) =>
            @encode.string_value(writer, @utf8.decode(mutation.body))
        }
        @encode.end_object(writer)
      }
    }
    if material_chunks is Some(chunks) {
      @encode.key(writer, "task_materials")
      @encode.begin_array(writer)
      for (key, body) in chunks {
        @encode.begin_object(writer)
        @encode.key(writer, "key")
        @encode.string_value(writer, key)
        @encode.key(writer, "body")
        @encode.string_value(writer, body)
        @encode.end_object(writer)
      }
      @encode.end_array(writer)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(Encoding)
  }
}
