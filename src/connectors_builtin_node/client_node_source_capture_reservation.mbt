///|
priv enum SourceCaptureReservationState {
  SourceCapturePreparing
  SourceCaptureRetained
  SourceCaptureRetiring
  SourceCaptureCapacityReturned
}

///|
priv struct SourceCaptureReservation {
  objects : Int32
  bytes : Int32
  state : SourceCaptureReservationState
  holdings_digest : Bytes
}

///|
#derive(Eq)
pub(all) struct SourceCaptureHolding {
  holding_cid : String
  semantic_cid : String
  object_cid : String
  bytes : Int32
}

///|
pub(all) struct SourceCaptureLogicalHolding {
  source_holding_cid : String
  source_semantic_cid : String
}

///|
let source_capture_max_envelope : Int32 = {
  let extent = @publication.SourceCapture
  @publication.private_evidence_record_bytes(extent.limit(), extent~).unwrap()
}

///|
let empty_source_capture_roster_digest : Bytes = @sha.digest(b"")

///|
/// Use the original continuation ledger's identifiers so a cold owner can
/// recognize a preparation even before the physical holding file exists.
fn source_capture_holdings_digest(
  run_id : String,
  holdings : FixedArray[(String, String)],
) -> Bytes? {
  guard !holdings.is_empty() &&
    holdings.length().to_int64() <= original_model_state_capacity.objects else {
    return None
  }
  let ordered = Array::from_iter(holdings.iter())
  ordered.sort_by((left, right) => left.0.compare(right.0))
  let mut previous = ""
  let digest = @sha.hasher()
  try {
    for holding in ordered {
      let (holding_cid, semantic_cid) = holding
      guard holding_cid != previous &&
        @publication.source_capture_holding_cid(run_id, semantic_cid) ==
        Some(holding_cid) else {
        return None
      }
      // Each validated CID is exactly 71 ASCII bytes.
      @sha.update_ascii_range(digest, holding_cid, 0, holding_cid.length())
      @sha.update_ascii_range(digest, semantic_cid, 0, semantic_cid.length())
      previous = holding_cid
    }
    Some(@sha.finish_digest(digest))
  } catch {
    _ => None
  }
}

///|
/// Account for unique ciphertext using the existing physical holding files.
/// Those files and authenticated decryption establish each object's bytes.
fn source_capture_inventory(
  run_id : String,
  holdings : FixedArray[SourceCaptureHolding],
  fund : (Int64) -> Bool,
) -> SourceCaptureReservation? {
  let cid_bytes = 71
  let extent_bytes = 4
  guard !holdings.is_empty() &&
    holdings.length().to_int64() <= original_model_state_capacity.objects &&
    fund(
      holdings.length().to_int64() *
      (3L * cid_bytes.to_int64() + extent_bytes.to_int64()),
    ) else {
    return None
  }
  guard source_capture_holdings_digest(
      run_id,
      holdings.map(holding => (holding.holding_cid, holding.semantic_cid)),
    )
    is Some(holdings_digest) else {
    return None
  }
  let lengths : Map[String, Int32] = Map([])
  let mut bytes = 0L
  for holding in holdings {
    guard @publication.valid_contract_cid(holding.object_cid) &&
      holding.bytes > 0 &&
      holding.bytes <= source_capture_max_envelope else {
      return None
    }
    match lengths.get(holding.object_cid) {
      Some(length) if length != holding.bytes => return None
      Some(_) => ()
      None => {
        lengths.set(holding.object_cid, holding.bytes)
        bytes += holding.bytes.to_int64()
      }
    }
    if bytes > original_model_state_capacity.bytes {
      return None
    }
  }
  Some({
    objects: lengths.length(),
    bytes: bytes.to_int(),
    state: SourceCapturePreparing,
    holdings_digest,
  })
}

///|
fn SourceCaptureReservation::encode(self : Self) -> Bytes {
  let state = match self.state {
    SourceCapturePreparing => b'\x00'
    SourceCaptureRetained => b'\x01'
    SourceCaptureRetiring => b'\x02'
    SourceCaptureCapacityReturned => b'\x03'
  }
  Bytes::from_array([
    self.objects.to_byte(),
    (self.objects >> 8).to_byte(),
    (self.objects >> 16).to_byte(),
    (self.objects >> 24).to_byte(),
    self.bytes.to_byte(),
    (self.bytes >> 8).to_byte(),
    (self.bytes >> 16).to_byte(),
    (self.bytes >> 24).to_byte(),
    state,
  ]) +
  self.holdings_digest
}

///|
fn SourceCaptureReservation::decode(body : Bytes) -> Self? {
  guard body.length() ==
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES else {
    return None
  }
  let objects = body[0].to_int() |
    (body[1].to_int() << 8) |
    (body[2].to_int() << 16) |
    (body[3].to_int() << 24)
  let bytes = body[4].to_int() |
    (body[5].to_int() << 8) |
    (body[6].to_int() << 16) |
    (body[7].to_int() << 24)
  guard objects > 0 &&
    objects.to_int64() <= original_model_state_capacity.objects &&
    bytes > 0 &&
    bytes.to_int64() <= original_model_state_capacity.bytes else {
    return None
  }
  let state = match body[8] {
    b'\x00' => SourceCapturePreparing
    b'\x01' => SourceCaptureRetained
    b'\x02' => SourceCaptureRetiring
    b'\x03' => SourceCaptureCapacityReturned
    _ => return None
  }
  Some({ objects, bytes, state, holdings_digest: body[9:].to_owned(), })
}

///|
fn SourceCaptureReservation::same_inventory(
  self : Self,
  observed : Self,
) -> Bool {
  self.objects == observed.objects &&
  self.bytes == observed.bytes &&
  self.holdings_digest == observed.holdings_digest
}

///|
fn seal_node_source_capture(
  run_id : String,
  key : Bytes,
  wire : String,
  fund : (Int64) -> Bool,
) -> Result[(SourceCaptureHolding, Bytes), @node_journal.HostError] {
  let extent = @publication.SourceCapture
  guard key.length() == 32 &&
    @scalar.admit_utf8_length(wire, extent.limit()) is Ok(bytes) &&
    @publication.private_evidence_record_bytes(bytes, extent~) is Some(envelope) &&
    fund(4L * bytes.to_int64() + 3L * envelope.to_int64() + 512L) else {
    return Err(node_publication_coded_error("PublicationObjectLimit"))
  }
  let plain = @utf8.encode(wire)
  let semantic_cid = "sha256:" + @sha.hex(plain)
  guard @publication.source_capture_holding_cid(run_id, semantic_cid)
    is Some(holding_cid) &&
    @publication.source_capture_evidence_aad(semantic_cid) is Some(aad) &&
    seal_node_private_evidence_bytes(key, aad, plain, extent~)
    is Some(ciphertext) &&
    ciphertext.length() == envelope else {
    return Err(
      node_publication_coded_error("PublicationPrivateEvidenceCorrupt"),
    )
  }
  Ok(
    (
      {
        holding_cid,
        semantic_cid,
        object_cid: "sha256:" + @sha.hex(ciphertext),
        bytes: envelope,
      },
      ciphertext,
    ),
  )
}

///|
/// Compare the physical holding before opening it under the original role.
/// The authenticated plaintext must still name the exact semantic CID.
fn open_node_source_capture(
  holding : SourceCaptureHolding,
  ciphertext : Bytes,
  key : Bytes,
) -> Bytes? {
  let extent = @publication.SourceCapture
  guard key.length() == 32 &&
    holding.bytes > 0 &&
    holding.bytes <= source_capture_max_envelope &&
    holding.bytes == ciphertext.length() &&
    holding.object_cid == "sha256:" + @sha.hex(ciphertext) &&
    @publication.source_capture_evidence_aad(holding.semantic_cid) is Some(aad) &&
    @node_journal.attempt(() => {
      open_node_private_evidence(ciphertext, aad, key, extent)
    })
    is Ok(Some(plain)) &&
    holding.semantic_cid == "sha256:" + @sha.hex(plain) else {
    return None
  }
  Some(plain)
}

///|
/// Read the original private Store's content-addressed object with the same
/// bounded file reader used by the Model custody path.
fn read_node_source_capture_ciphertext(
  private_store : String,
  holding : SourceCaptureHolding,
) -> Result[Bytes, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard @publication.valid_contract_cid(holding.object_cid) &&
    holding.bytes > 0 &&
    holding.bytes <= source_capture_max_envelope else {
    return Err(unavailable)
  }
  let objects = node_content_path(private_store, "objects")
  @node_journal.attempt(() => {
    if !model_evidence_directory_exists(private_store) ||
      !model_evidence_directory_exists(objects) {
      @node_journal.abort_write(unavailable)
    }
    let path = node_content_path(objects, holding.object_cid[7:].to_owned())
    let fd = node_open_model_evidence_file(path)
    defer node_content_close(fd)
    read_model_evidence_file_exact(fd, holding.bytes, unavailable)
  })
}

///|
fn source_capture_ciphertext_matches(
  private_store : String,
  holding : SourceCaptureHolding,
  fund : (Int64) -> Bool,
) -> Bool {
  holding.bytes > 0 &&
  holding.bytes <= source_capture_max_envelope &&
  fund(2L * holding.bytes.to_int64() + 512L) &&
  read_node_source_capture_ciphertext(private_store, holding) is Ok(ciphertext) &&
  holding.object_cid == "sha256:" + @sha.hex(ciphertext)
}

///|
fn read_node_source_capture_file(
  private_store : String,
  holding : SourceCaptureHolding,
  key : Bytes,
  fund : (Int64) -> Bool,
) -> Result[Bytes, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard holding.bytes > 0 &&
    holding.bytes <= source_capture_max_envelope &&
    fund(7L * holding.bytes.to_int64() + 512L) else {
    return Err(unavailable)
  }
  read_node_source_capture_ciphertext(private_store, holding)
  .map_err(_ => unavailable)
  .bind(ciphertext => {
    match open_node_source_capture(holding, ciphertext, key) {
      Some(bytes) => Ok(bytes)
      None => Err(unavailable)
    }
  })
}

///|
pub(all) struct ClientNodeSourceCaptureRun {
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_run : ClientNodeJournalDecodeFunding
  max_reservations : Int64
}

///|
fn ClientNodeSourceCaptureRun::read_run(
  self : Self,
  reader : @node_sqlite.SqliteRecordLoan,
  key : String,
) -> Result[
  @publication_host.ClientJournalPhysicalRow?,
  ClientNodePublicationIssue,
] {
  client_bind_node_publication_read(reader, self.fund_body, None).point(
    "client_runs",
    key,
    @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
  )
}

///|
priv enum SourceCaptureClaim {
  InitialSourceCapture(ClientNodeValuesPhysicalClaim)
  ResumedSourceCapture(ClientNodeTargetReadResume, () -> Int64)
}

///|
fn read_started_source_capture_run(
  reader : @node_journal.ReadRows,
  run : ClientNodeSourceCaptureRun,
  claim : ClientNodeValuesPhysicalClaim,
  original : @publication_host.ClientJournalPhysicalRow?,
) -> Result[
  @publication_host.ClientJournalPhysicalRow,
  @model.ModelCallEntryJournalIssue,
] {
  let (owner, owner_body) = @publication_host.client_local_node_values_execution_owner_row(
    claim.receipt,
  )
  let run_key = @publication_host.client_request_scope_cid(run.request)
  guard owner.key == run_key else { return Err(@model.ForeignOriginal) }
  let effect = claim.step.effect_source_capture_original(
    run.request,
    run.definition,
  )
  let source = claim.step.source_capture_original(run.request, run.definition)
  if effect is None {
    guard source is Some(source) &&
      reader.matches_exact(
        source.namespace_name,
        source.row.key,
        source.row.revision,
        source.row.body,
      ) else {
      return Err(@model.ForeignOriginal)
    }
  }
  guard reader.matches_exact(owner.namespace_name, owner.key, 0L, owner_body) else {
    return Err(@model.ForeignOriginal)
  }
  match (effect, original) {
    (Some(row), known) if row.key == run_key &&
      known
      .map(prior => {
        prior.key == row.key &&
        prior.revision == row.revision &&
        prior.body == row.body
      })
      .unwrap_or(true) &&
      reader.matches_exact("client_runs", run_key, row.revision, row.body) =>
      Ok(row)
    (Some(_), _) => return Err(@model.ForeignOriginal)
    (None, Some(row)) if row.key == run_key &&
      reader.matches_exact("client_runs", run_key, row.revision, row.body) =>
      Ok(row)
    (None, Some(_)) => return Err(@model.ForeignOriginal)
    (None, None) => {
      guard run.read_run(reader.record_reader(), run_key) is Ok(Some(row)) else {
        return Err(@model.ForeignOriginal)
      }
      Ok(row)
    }
  }
}

///|
/// Read the reservation using the current Run's original physical claim.
fn read_source_capture_for_write(
  rows : @node_journal.WriteRows,
  run : ClientNodeSourceCaptureRun,
  claim : SourceCaptureClaim,
  original~ : @publication_host.ClientJournalPhysicalRow? = None,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalKey,
    @node_sqlite.SqliteRecordPoint?,
    @publication_host.ClientJournalPhysicalRow,
  ),
  @model.ModelCallEntryJournalIssue,
] {
  let namespace_name = @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE
  let body_bytes = @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES.to_int64()
  let reader = delivery_read_loan(rows)
  let run_key = @publication_host.client_request_scope_cid(run.request)
  guard (run.current)() &&
    @publication.run_definition_run_id(run.definition) is Ok(key) &&
    key.length() ==
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES else {
    return Err(@model.ForeignOriginal)
  }
  let observed = match claim {
    InitialSourceCapture(physical) =>
      read_started_source_capture_run(reader, run, physical, original)
    ResumedSourceCapture(opened, clock) => {
      guard opened.kind == "source" &&
        @publication_host.client_request_identity_relation(
          opened.original.request,
          run.request,
        ) ==
        @publication_host.SameRequest &&
        @publication.publication_contract_identity(opened.original.definition) ==
        @publication.publication_contract_identity(run.definition) &&
        opened.source_capture_current(
          rows.record_reader(),
          run.current,
          clock(),
        ) &&
        run.read_run(rows.record_reader(), run_key) is Ok(Some(row)) &&
        original
        .map(prior => {
          prior.key == row.key &&
          prior.revision == row.revision &&
          prior.body == row.body
        })
        .unwrap_or(true) else {
        return Err(@model.ForeignOriginal)
      }
      Ok(row)
    }
  }
  guard observed is Ok(run_row) else { return Err(@model.ForeignOriginal) }
  guard @publication_host.decode_client_run_journal_row_with_retained_identity(
      run_row.body,
      run.request,
      run.definition,
      require_retained_identity=true,
      before_construction=Some(stage => {
        client_fund_node_run_journal_decode(stage, run.fund_run)
      }),
    )
    is Ok((admitted, _, _)) &&
    admitted.physical_start_claimed &&
    !admitted.cancellation_requested() &&
    rows.record_reader().read(namespace_name, key, body_bytes, run.fund_body)
    is Ok(before) else {
    return Err(@model.ForeignOriginal)
  }
  Ok(({ namespace_name, key, }, before, run_row))
}

///|
/// Stage the reservation and the shared Store debit under the same Write.
fn reserve_source_capture(
  rows : @node_journal.WriteRows,
  run : ClientNodeSourceCaptureRun,
  claim : SourceCaptureClaim,
  retained : FixedArray[SourceCaptureHolding],
  addition : SourceCaptureHolding,
  original~ : @publication_host.ClientJournalPhysicalRow? = None,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientJournalPhysicalRow,
  ),
  @model.ModelCallEntryJournalIssue,
] {
  guard read_source_capture_for_write(rows, run, claim, original~)
    is Ok((target, before, run_row)) else {
    return Err(@model.ForeignOriginal)
  }
  charge_source_capture(
    rows,
    target,
    before,
    retained,
    addition,
    run.max_reservations,
    run.fund_body,
  ).map(plan => (plan, run_row))
}

///|
fn charge_source_capture(
  rows : @node_journal.WriteRows,
  target : @publication_host.ClientJournalPhysicalKey,
  before : @node_sqlite.SqliteRecordPoint?,
  retained : FixedArray[SourceCaptureHolding],
  addition : SourceCaptureHolding,
  max_reservations : Int64,
  fund : (Int64) -> Bool,
) -> Result[
  @publication_host.ClientJournalPhysicalWritePlan,
  @model.ModelCallEntryJournalIssue,
] {
  guard source_capture_inventory(target.key, retained + [addition], fund)
    is Some(advance) else {
    return Err(@model.ForeignOriginal)
  }
  let (prior_bytes, prior_objects) = match before {
    None if retained.is_empty() => (0, 0)
    Some(point) if !retained.is_empty() => {
      guard SourceCaptureReservation::decode(point.body) is Some(prior) &&
        prior.state is SourceCaptureRetained &&
        source_capture_inventory(target.key, retained, fund) is Some(observed) &&
        prior.same_inventory(observed) else {
        return Err(@model.ForeignOriginal)
      }
      (prior.bytes, prior.objects)
    }
    _ => return Err(@model.ForeignOriginal)
  }
  let bytes = advance.bytes - prior_bytes
  let objects = advance.objects - prior_objects
  if objects > 0 &&
    reserve_node_model_file_capacity(
      rows,
      @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
      original_model_state_capacity,
      (bytes.to_int64(), objects.to_int64()),
      max_reservations,
      () => {
        fund(
          @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES.to_int64(),
        )
      },
    )
    is Err(issue) {
    return Err(issue)
  }
  Ok({
    guards: [],
    mutations: [
      {
        target,
        expected_revision: before.map(point => point.revision),
        body: if before is None {
          { ..advance, holdings_digest: empty_source_capture_roster_digest, }.encode()
        } else {
          advance.encode()
        },
      },
    ],
    exact_replacement: None,
  })
}

///|
/// The synced holding roster must match the exact charged inventory. The
/// successor only changes the state byte and never applies another debit.
fn confirm_source_capture_plan(
  target : @publication_host.ClientJournalPhysicalKey,
  preparing : @node_sqlite.SqliteRecordPoint,
  synced : SourceCaptureReservation,
) -> @publication_host.ClientJournalPhysicalWritePlan? {
  guard SourceCaptureReservation::decode(preparing.body) is Some(reservation) &&
    reservation.state is SourceCapturePreparing &&
    reservation.same_inventory(synced) else {
    return None
  }
  replace_source_capture_state(target, preparing, {
    ..reservation,
    state: SourceCaptureRetained,
  })
}

///|
fn replace_source_capture_state(
  target : @publication_host.ClientJournalPhysicalKey,
  before : @node_sqlite.SqliteRecordPoint,
  successor : SourceCaptureReservation,
) -> @publication_host.ClientJournalPhysicalWritePlan? {
  guard before.revision >= 0L && before.revision < 9223372036854775807L else {
    return None
  }
  Some({
    guards: [],
    mutations: [],
    exact_replacement: Some({
      original: {
        namespace_name: target.namespace_name,
        row: { key: target.key, revision: before.revision, body: before.body, },
      },
      revision: before.revision + 1L,
      body: successor.encode(),
    }),
  })
}

///|
fn confirm_source_capture(
  rows : @node_journal.WriteRows,
  run : ClientNodeSourceCaptureRun,
  claim : SourceCaptureClaim,
  original : @publication_host.ClientJournalPhysicalRow,
  synced : FixedArray[SourceCaptureHolding],
) -> Result[
  @publication_host.ClientJournalPhysicalWritePlan,
  @model.ModelCallEntryJournalIssue,
] {
  guard read_source_capture_for_write(rows, run, claim, original=Some(original))
    is Ok((target, Some(preparing), _)) &&
    source_capture_inventory(target.key, synced, run.fund_body)
    is Some(observed) &&
    confirm_source_capture_plan(target, preparing, observed) is Some(plan) else {
    return Err(@model.ForeignOriginal)
  }
  Ok(plan)
}

///|
fn commit_source_capture_plan(
  journal : @node_journal.Journal,
  current : () -> Bool,
  plan : (@node_journal.WriteRows) -> Result[
    @publication_host.ClientJournalPhysicalWritePlan,
    @model.ModelCallEntryJournalIssue,
  ],
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let outcome = journal.commit_run_write(
    rows => {
      match plan(rows) {
        Ok(change) => Some(change)
        Err(issue) => {
          @node_journal.abort_write(
            match issue {
              Limit => node_publication_coded_error("PublicationStoreCapacity")
              ForeignOriginal | Encoding => unavailable
            },
          )
          None
        }
      }
    },
    () => if !current() { @node_journal.abort_write(unavailable) },
  )
  match outcome {
    Committed(_) => Ok(())
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err(issue)
    OutcomeUnknown(_, issue) => Err(issue.unwrap_or(unavailable))
  }
}

///|
pub struct ClientNodePreparedSourceCapture {
  priv journal : @node_journal.Journal
  priv run : ClientNodeSourceCaptureRun
  priv claim : SourceCaptureClaim
  priv original : @publication_host.ClientJournalPhysicalRow
  priv retained : FixedArray[SourceCaptureHolding]
  priv selected : SourceCaptureHolding
  priv ciphertext : Bytes
}

///|
fn client_node_source_capture_run_identity(
  run : ClientNodeSourceCaptureRun,
) -> Result[(String, String), @node_journal.HostError] {
  guard (run.current)() &&
    @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
    run_id.length() ==
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  Ok((run_id, @publication.publication_contract_identity(run.definition)))
}

///|
/// Borrow the existing key for the initial write only. The committed
/// preparation carries ciphertext and the original claim across file sync.
#export_name("clientPrepareNodeSourceCapture")
pub fn client_prepare_node_source_capture(
  journal : @node_journal.Journal,
  run : ClientNodeSourceCaptureRun,
  physical : ClientNodeValuesPhysicalClaim?,
  retained : FixedArray[SourceCaptureHolding],
  private_store : String,
  key : Bytes,
  wire : String,
  resumed : ClientNodeTargetReadResume?,
  clock : (() -> Int64)?,
) -> Result[(ClientNodePreparedSourceCapture?, String), @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard client_node_source_capture_run_identity(run)
    is Ok((run_id, definition_cid)) else {
    return Err(unavailable)
  }
  let claim = match (physical, resumed, clock) {
    (Some(physical), None, None) => InitialSourceCapture(physical)
    (None, Some(opened), Some(clock)) => ResumedSourceCapture(opened, clock)
    _ => return Err(unavailable)
  }
  // The old owner verified an already-held capture without charging twice.
  // Match the full retained roster and decrypt that same object before reuse.
  if !retained.is_empty() {
    let extent = @publication.SourceCapture
    guard @scalar.admit_utf8_length(wire, extent.limit()) is Ok(size) &&
      (run.fund_body)(2L * size.to_int64()) else {
      return Err(unavailable)
    }
    let original = @utf8.encode(wire)
    let semantic_cid = "sha256:" + @sha.hex(original)
    if retained
      .iter()
      .find_first(holding => holding.semantic_cid == semantic_cid)
      is Some(holding) {
      return client_authorize_node_source_capture_read(
          journal,
          run,
          run_id,
          definition_cid,
          None,
          None,
        )
        .bind(admitted => {
          read_node_source_capture_holding(
            admitted,
            private_store,
            holding,
            size,
            key,
            rows => read_node_source_capture_roster(rows, admitted, retained),
          )
        })
        .bind(bytes => {
          if bytes == original {
            Ok((None, semantic_cid))
          } else {
            Err(unavailable)
          }
        })
    }
  }
  seal_node_source_capture(run_id, key, wire, run.fund_body).bind(encrypted => {
    let (selected, ciphertext) = encrypted
    let original = Ref(None)
    let prepare = if retained.is_empty() {
      commit_source_capture_plan(journal, run.current, rows => {
        reserve_source_capture(rows, run, claim, retained, selected).map(prepared => {
          let (plan, run_row) = prepared
          original.val = Some(run_row)
          plan
        })
      })
    } else {
      read_node_source_capture_original(journal, run, run_id, definition_cid).map(row => {
          original.val = Some(row)
        },
      )
    }
    prepare.bind(_ => {
      guard (run.current)() && original.val is Some(run_row) else {
        return Err(unavailable)
      }
      Ok(
        (
          Some({
            journal,
            run,
            claim,
            original: run_row,
            retained,
            selected,
            ciphertext,
          }),
          selected.semantic_cid,
        ),
      )
    })
  })
}

///|
#export_name("clientNodeSourceCaptureCiphertext")
pub fn client_node_source_capture_ciphertext(
  prepared : ClientNodePreparedSourceCapture,
) -> Result[(SourceCaptureHolding, Bytes), @node_journal.HostError] {
  guard (prepared.run.current)() else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  Ok((prepared.selected, prepared.ciphertext))
}

///|
/// Advance the charged roster only after both original metadata files have
/// been synced. No ciphertext may be written before this Write is known.
#export_name("clientConfirmNodeSourceCaptureRoster")
pub fn client_confirm_node_source_capture_roster(
  prepared : ClientNodePreparedSourceCapture,
  synced : FixedArray[SourceCaptureHolding],
) -> Result[Unit, @node_journal.HostError] {
  let expected = prepared.retained + [prepared.selected]
  guard synced == expected else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  commit_source_capture_plan(prepared.journal, prepared.run.current, rows => {
    if !prepared.retained.is_empty() {
      return reserve_source_capture(
        rows,
        prepared.run,
        prepared.claim,
        prepared.retained,
        prepared.selected,
        original=Some(prepared.original),
      ).map(prepared => prepared.0)
    }
    guard read_source_capture_for_write(
        rows,
        prepared.run,
        prepared.claim,
        original=Some(prepared.original),
      )
      is Ok((target, Some(point), _)) &&
      point.revision == 0L &&
      SourceCaptureReservation::decode(point.body) is Some(before) &&
      before.state is SourceCapturePreparing &&
      before.holdings_digest == empty_source_capture_roster_digest &&
      source_capture_inventory(target.key, synced, prepared.run.fund_body)
      is Some(observed) &&
      before.objects == observed.objects &&
      before.bytes == observed.bytes &&
      replace_source_capture_state(target, point, observed) is Some(plan) else {
      return Err(@model.ForeignOriginal)
    }
    Ok(plan)
  })
}

///|
/// Compare the observed roster after all physical names have been synced.
/// An unknown final Write returns no semantic CID to the Model.
#export_name("clientConfirmNodeSourceCapture")
pub fn client_confirm_node_source_capture(
  prepared : ClientNodePreparedSourceCapture,
  synced : FixedArray[SourceCaptureHolding],
  private_store : String,
) -> Result[String, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard (prepared.run.current)() &&
    synced.length() == prepared.retained.length() + 1 else {
    return Err(unavailable)
  }
  let by_id = Map::from_iter(
    synced.iter().map(item => (item.holding_cid, item)),
  )
  guard by_id.length() == synced.length() &&
    by_id.get(prepared.selected.holding_cid) == Some(prepared.selected) &&
    prepared.retained.all(item => by_id.get(item.holding_cid) == Some(item)) &&
    source_capture_ciphertext_matches(
      private_store,
      prepared.selected,
      prepared.run.fund_body,
    ) else {
    return Err(unavailable)
  }
  commit_source_capture_plan(prepared.journal, prepared.run.current, rows => {
    confirm_source_capture(
      rows,
      prepared.run,
      prepared.claim,
      prepared.original,
      synced,
    )
  }).map(_ => prepared.selected.semantic_cid)
}

///|
fn source_capture_read_original(
  rows : @node_journal.ReadRows,
  run : ClientNodeSourceCaptureRun,
  run_id : String,
  definition_cid : String,
) -> (
  @publication_host.ClientJournalPhysicalRow,
  @publication_host.ClientRunJournalEncoding,
)? {
  guard client_node_source_capture_run_identity(run)
    is Ok((original_id, original_cid)) &&
    original_id == run_id &&
    original_cid == definition_cid &&
    run.read_run(
      rows.record_reader(),
      @publication_host.client_request_scope_cid(run.request),
    )
    is Ok(Some(original)) &&
    @publication_host.decode_client_run_journal_row_with_retained_identity(
      original.body,
      run.request,
      run.definition,
      require_retained_identity=true,
      before_construction=Some(stage => {
        client_fund_node_run_journal_decode(stage, run.fund_run)
      }),
    )
    is Ok((record, _, _)) else {
    return None
  }
  Some((original, record))
}

///|
fn read_node_source_capture_original(
  journal : @node_journal.Journal,
  run : ClientNodeSourceCaptureRun,
  run_id : String,
  definition_cid : String,
) -> Result[@publication_host.ClientJournalPhysicalRow, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  journal
  .read_snapshot(rows => {
    guard source_capture_read_original(rows, run, run_id, definition_cid)
      is Some((original, _)) else {
      return Err(unavailable)
    }
    Ok(original)
  })
  .bind(result => result)
}

///|
pub struct ClientNodeSourceCaptureRead {
  priv journal : @node_journal.Journal
  priv run : ClientNodeSourceCaptureRun
  priv original : @publication_host.ClientJournalPhysicalRow
  priv run_id : String
  priv reservation : @node_sqlite.SqliteRecordPoint?
  priv resumption : ClientNodeSourceCaptureResume?
  priv source_resumption : (
    ClientNodeSourceCaptureReadResume,
    ClientNodeTargetReadResume,
  )?
}

///|
pub(all) struct ClientNodeSourceCaptureResume {
  lease : @publication_host.ClientModelResumeLease
  scope_cid : String
  clock : () -> Int64
}

///|
pub(all) struct ClientNodeSourceCaptureReadResume {
  opened : () -> ClientNodeTargetReadResume
  clock : () -> Int64
}

///|
fn read_source_capture_point(
  rows : @node_journal.ReadRows,
  run_id : String,
  fund : (Int64) -> Bool,
) -> Result[@node_sqlite.SqliteRecordPoint?, @node_journal.HostError] {
  rows
  .record_reader()
  .read(
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
    run_id,
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES.to_int64(),
    fund,
  )
  .map_err(_ => node_publication_coded_error("SourceCaptureCustodyUnavailable"))
}

///|
#export_name("clientAuthorizeNodeSourceCaptureRead")
pub fn client_authorize_node_source_capture_read(
  journal : @node_journal.Journal,
  run : ClientNodeSourceCaptureRun,
  run_id : String,
  definition_cid : String,
  resumption : ClientNodeSourceCaptureResume?,
  source_resume : ClientNodeSourceCaptureReadResume?,
) -> Result[ClientNodeSourceCaptureRead, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  journal
  .read_snapshot(rows => {
    guard source_capture_read_original(rows, run, run_id, definition_cid)
      is Some((original, _)) else {
      return Err(unavailable)
    }
    let source_resumption = match source_resume {
      None => None
      Some(source) => {
        let opened = (source.opened)()
        guard opened.kind == "source" &&
          @publication_host.client_request_scope_cid(opened.original.request) ==
          original.key &&
          @publication.publication_contract_identity(opened.original.definition) ==
          definition_cid &&
          node_target_read_resume_current_issue(
            rows.record_reader(),
            opened,
            run.current,
            (source.clock)(),
          )
          is None else {
          return Err(unavailable)
        }
        Some((source, opened))
      }
    }
    read_source_capture_point(rows, run_id, run.fund_body).map(reservation => {
      journal,
      run,
      original,
      run_id,
      reservation,
      resumption,
      source_resumption,
    })
  })
  .bind(result => result)
}

///|
fn source_capture_read_is_current(
  rows : @node_journal.ReadRows,
  admitted : ClientNodeSourceCaptureRead,
) -> Bool {
  guard (admitted.run.current)() &&
    rows
    .record_reader()
    .matches(
      @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
      admitted.run_id,
      admitted.reservation,
    ) else {
    return false
  }
  if admitted.source_resumption is Some((source, initial)) {
    let opened = (source.opened)()
    let claim = opened.input.claim
    let initial_claim = initial.input.claim
    return opened.kind == "source" &&
      opened.input.checkpoint_cid == initial.input.checkpoint_cid &&
      opened.input.intent_id == initial.input.intent_id &&
      claim.claimant == initial_claim.claimant &&
      claim.generation == initial_claim.generation &&
      opened.input.resume_binding == initial.input.resume_binding &&
      opened.admission.approval.verified_resolution_cid ==
      initial.admission.approval.verified_resolution_cid &&
      @publication_host.client_request_scope_cid(opened.original.request) ==
      admitted.original.key &&
      @publication.publication_contract_identity(opened.original.definition) ==
      @publication.publication_contract_identity(admitted.run.definition) &&
      node_target_read_resume_current_issue(
        rows.record_reader(),
        opened,
        admitted.run.current,
        (source.clock)(),
      )
      is None
  }
  if rows.matches_exact(
      "client_runs",
      admitted.original.key,
      admitted.original.revision,
      admitted.original.body,
    ) {
    return true
  }
  // A renewal can advance the Run after the roster was loaned. Read at most
  // once in this snapshot and keep the reservation and live resume fence.
  guard admitted.resumption is Some(resumption) &&
    source_capture_read_original(
      rows,
      admitted.run,
      admitted.run_id,
      @publication.publication_contract_identity(admitted.run.definition),
    )
    is Some((original, record)) &&
    resumption.lease.permits_entry(
      record,
      resumption.scope_cid,
      (resumption.clock)(),
    ) else {
    return false
  }
  rows.matches_exact(
    "client_runs",
    original.key,
    original.revision,
    original.body,
  )
}

///|
fn read_node_source_capture_roster(
  rows : @node_journal.ReadRows,
  admitted : ClientNodeSourceCaptureRead,
  retained : FixedArray[SourceCaptureHolding],
) -> Bool {
  guard source_capture_read_is_current(rows, admitted) else { return false }
  let { reservation: point, run_id, run, .. } = admitted
  match point {
    None => retained.is_empty()
    Some(row) =>
      SourceCaptureReservation::decode(row.body) is Some(reservation) &&
      reservation.state is SourceCaptureRetained &&
      source_capture_inventory(run_id, retained, run.fund_body)
      is Some(observed) &&
      reservation.same_inventory(observed)
  }
}

///|
pub struct ClientNodeSourceCaptureRoster {
  priv admitted : ClientNodeSourceCaptureRead
  priv holdings : FixedArray[SourceCaptureHolding]
}

///|
#export_name("clientOpenNodeSourceCaptureRoster")
pub fn client_open_node_source_capture_roster(
  admitted : ClientNodeSourceCaptureRead,
  retained : FixedArray[SourceCaptureHolding],
) -> Result[ClientNodeSourceCaptureRoster, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  admitted.journal
  .read_snapshot(rows => {
    if read_node_source_capture_roster(rows, admitted, retained) {
      Ok({ admitted, holdings: retained, })
    } else {
      Err(unavailable)
    }
  })
  .bind(result => result)
}

///|
#export_name("clientReadNodeSourceCapture")
pub fn client_read_node_source_capture(
  roster : ClientNodeSourceCaptureRoster,
  private_store : String,
  index : Int32,
  max_bytes : Int32,
  key : Bytes,
) -> Result[Bytes, @node_journal.HostError] {
  guard index >= 0 && index < roster.holdings.length() else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  read_node_source_capture_holding(
    roster.admitted,
    private_store,
    roster.holdings[index],
    max_bytes,
    key,
    rows => source_capture_read_is_current(rows, roster.admitted),
  )
}

///|
fn read_node_source_capture_holding(
  admitted : ClientNodeSourceCaptureRead,
  private_store : String,
  holding : SourceCaptureHolding,
  max_bytes : Int32,
  key : Bytes,
  current : (@node_journal.ReadRows) -> Bool,
) -> Result[Bytes, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let extent = @publication.SourceCapture
  guard @publication.private_evidence_record_bytes(
      max_bytes.min(extent.limit()),
      extent~,
    )
    is Some(max_envelope) else {
    return Err(unavailable)
  }
  let { journal, run, .. } = admitted
  journal
  .read_snapshot(rows => {
    guard current(rows) && holding.bytes <= max_envelope else {
      return Err(unavailable)
    }
    read_node_source_capture_file(private_store, holding, key, run.fund_body).bind(body => {
        if body.length() <= max_bytes && (run.current)() {
          Ok(body)
        } else {
          Err(unavailable)
        }
      },
    )
  })
  .bind(result => result)
}

///|
pub struct ClientNodeSourceCaptureRetirement {
  priv journal : @node_journal.Journal
  priv original : SourceCaptureRetirementOriginal
  priv target : @publication_host.ClientJournalPhysicalKey
  priv point : @node_sqlite.SqliteRecordPoint
  priv reservation : SourceCaptureReservation
  priv ledger : FixedArray[SourceCaptureLogicalHolding]
  priv current : () -> Bool
}

///|
priv struct SourceCaptureRetirementOriginal {
  run : @publication_host.ClientJournalPhysicalRow
  submission : @publication_host.ClientJournalPhysicalRow
  publication : @publication_host.ClientJournalPhysicalRow?
  owner_key : @publication_host.ClientJournalPhysicalKey
  owner : @node_sqlite.SqliteRecordPoint
  absent_model_scope : String?
}

///|
pub struct ClientNodeSourceCaptureRecoveryPage {
  run_ids : FixedArray[String]
  next : String?
}

///|
#export_name("clientListNodeSourceCaptureRecovery")
pub fn client_list_node_source_capture_recovery(
  journal : @node_journal.Journal,
  after : String,
) -> Result[ClientNodeSourceCaptureRecoveryPage, @node_journal.HostError] {
  let key_extent = @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard after == "" || after.length() == key_extent else {
    return Err(unavailable)
  }
  let limit = ORIGINAL_MODEL_RETIREMENT_PAGE
  journal
  .read((rows, _) => {
    let run_ids = rows
      .record_reader()
      .keys_after(
        @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
        after,
        limit,
        max_key_bytes=key_extent,
      )
    guard run_ids.all(id => id.length() == key_extent) else {
      return Err(unavailable)
    }
    Ok({
      run_ids,
      next: if run_ids.length() == limit {
        Some(run_ids[limit - 1])
      } else {
        None
      },
    })
  })
  .bind(result => result)
}

///|
/// The ID index only selects a candidate. The caller must authenticate the
/// entire saved Run through the normal reader before using its definition.
#export_name("clientSelectNodeSourceCaptureRecovery")
pub fn client_select_node_source_capture_recovery(
  rows : @node_sqlite.SqliteRecordLoan,
  authority_scope_cid : String,
  run_id : String,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
) -> Result[String?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let point = @publication_host.client_saved_run_id_locator_point(
    authority_scope_cid, run_id,
  )
  let row = rows.read(
    point.key.namespace_name,
    point.key.key,
    point.max_body_bytes,
    fund_body,
  )
  guard row is Ok(value) else { return Err(unavailable) }
  guard value is Some(locator) else { return Ok(None) }
  let wire = @utf8.decode(locator.body) catch { _ => return Err(unavailable) }
  guard @publication_host.admit_client_submission_reference_record(wire)
    is Ok(reference) &&
    @publication_host.client_submission_reference_record_wire(reference) == wire else {
    return Err(unavailable)
  }
  let (target, maximum) = @publication_host.client_local_node_values_preparing_point(
    reference,
  )
  guard rows.read(target.namespace_name, target.key, maximum, fund_body)
    is Ok(Some(original)) &&
    @publication_host.decode_client_submitted_journal_row(
      original.body,
      before_construction=Some(stage => {
        client_fund_node_submitted_journal_decode(stage, fund_submission)
      }),
    )
    is Ok(submitted) &&
    @publication_host.client_submission_reference_record_wire(
      submitted.reference,
    ) ==
    wire &&
    submitted.run_admission is Some((request, definition, _)) &&
    @publication_host.client_request_authority_scope_cid(request) ==
    authority_scope_cid &&
    @publication.valid_contract_cid(definition) else {
    return Err(unavailable)
  }
  Ok(Some(definition))
}

///|
fn source_capture_retirement_is_current(
  rows : @node_journal.ReadRows,
  original : SourceCaptureRetirementOriginal,
  current : () -> Bool,
) -> Bool {
  current() &&
  rows.matches_exact(
    "client_runs",
    original.run.key,
    original.run.revision,
    original.run.body,
  ) &&
  rows.matches_exact(
    "client_submitted_intents",
    original.submission.key,
    original.submission.revision,
    original.submission.body,
  ) &&
  rows.matches_exact(
    original.owner_key.namespace_name,
    original.owner_key.key,
    original.owner.revision,
    original.owner.body,
  ) &&
  (match original.absent_model_scope {
    None => true
    Some(definition_cid) =>
      rows
      .record_reader()
      .matches(node_model_scope_index_namespace, definition_cid, None)
  }) &&
  (match original.publication {
    None => true
    Some(row) =>
      rows.matches_exact(
        @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
        row.key,
        row.revision,
        row.body,
      )
  })
}

///|
pub struct ClientNodeSourceCaptureCleanup {
  priv selection : ClientNodeSourceCaptureRetirement
  priv saved : @publication_host.ClientLocalSavedRunOriginal
}

///|
/// Authenticate the original physical start and observe its owner stopped
/// before opening the old-format custody files. The physical owner can also
/// supply its own exact receipt after draining this Run.
#export_name("clientSelectNodeSourceCaptureCleanup")
pub fn client_select_node_source_capture_cleanup(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  fund : (Int64) -> Bool,
  current : () -> Bool,
  stopped : (String, String) -> Bool,
  drained : @publication_host.ClientLocalExecutionOwnerOriginal?,
) -> Result[
  (ClientNodeSourceCaptureCleanup, String, String)?,
  @node_journal.HostError,
] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let (run_row, run) = saved.run()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let terminal = saved.model_original_retirement_preimage(source_capture=true)
    is Some(_) ||
    saved.published_source_capture_retirement_preimage() is Some(_)
  let (snapshot, _, _) = saved.originals()
  guard @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
    run_id.length() ==
    @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_KEY_BYTES &&
    current() else {
    return Err(unavailable)
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
    key: run_id,
  }
  journal
  .read_snapshot(rows => {
    let reader = rows.record_reader()
    guard reader.read(
        target.namespace_name,
        target.key,
        @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_BODY_BYTES.to_int64(),
        fund,
      )
      is Ok(point) else {
      return Err(unavailable)
    }
    guard point is Some(point) else { return Ok(None) }
    // Model admission follows retention of every Source input. A saved
    // Checkpoint or Model scope can still consume this roster after restart.
    // Only an unadmitted or terminal Run needs physical custody recovery.
    let absent_model_scope = if terminal {
      None
    } else {
      guard run.checkpoint is None &&
        reader.matches(node_model_scope_index_namespace, definition_cid, None) else {
        return Ok(None)
      }
      Some(definition_cid)
    }

    let (owner_key, owner_extent) = @publication_host.client_local_node_values_execution_owner_point(
      run.request,
    )
    guard run.physical_start_claimed &&
      reader.read(owner_key.namespace_name, owner_key.key, owner_extent, fund)
      is Ok(Some(owner)) &&
      @publication_host.admit_client_local_node_values_execution_owner_receipt(
        run.request,
        run.definition,
        { key: owner_key.key, revision: owner.revision, body: owner.body, },
      )
      is Ok(receipt) &&
      SourceCaptureReservation::decode(point.body) is Some(reservation) else {
      return Err(unavailable)
    }
    let prior = @publication_host.client_local_node_values_execution_owner_original(
      receipt,
    )
    guard (
        drained is Some(drained_owner) &&
        drained_owner.token == prior.token &&
        drained_owner.anchor_identity == prior.anchor_identity
      ) ||
      stopped(prior.token, prior.anchor_identity) else {
      return Ok(None)
    }
    let original : SourceCaptureRetirementOriginal = {
      run: run_row,
      submission: @publication_host.client_saved_submission_row(snapshot),
      publication: None,
      owner_key,
      owner,
      absent_model_scope,
    }
    guard source_capture_retirement_is_current(rows, original, current) else {
      return Err(unavailable)
    }
    let selection = {
      journal,
      original,
      target,
      point,
      reservation,
      ledger: [],
      current,
    }
    Ok(Some(({ selection, saved, }, run_id, definition_cid)))
  })
  .bind(result => result)
}

///|
fn source_capture_logical_digest(
  run_id : String,
  ledger : FixedArray[SourceCaptureLogicalHolding],
) -> Bytes? {
  source_capture_holdings_digest(
    run_id,
    ledger.map(holding => {
      (holding.source_holding_cid, holding.source_semantic_cid)
    }),
  )
}

///|
fn source_capture_retained_prefix(
  reservation : SourceCaptureReservation,
  run_id : String,
  ledger : FixedArray[SourceCaptureLogicalHolding],
) -> Int32? {
  guard reservation.state is SourceCaptureRetained &&
    source_capture_logical_digest(run_id, ledger) is Some(digest) else {
    return None
  }
  if digest == reservation.holdings_digest {
    return Some(ledger.length())
  }
  let count = ledger.length() - 1
  let prefix = FixedArray::makei(count, i => ledger[i])
  if source_capture_logical_digest(run_id, prefix) ==
    Some(reservation.holdings_digest) {
    Some(count)
  } else {
    None
  }
}

///|
/// Select only the committed prefix of a roster with a staged append. A
/// writer must wait until that append has been reconciled before staging again.
#export_name("clientSelectNodeSourceCaptureRetainedPrefix")
pub fn client_select_node_source_capture_retained_prefix(
  admitted : ClientNodeSourceCaptureRead,
  ledger : FixedArray[SourceCaptureLogicalHolding],
  writing : Bool,
) -> Result[Int32, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard (admitted.run.current)() else { return Err(unavailable) }
  match admitted.reservation {
    None if ledger.is_empty() => Ok(0)
    Some(row) if SourceCaptureReservation::decode(row.body) is Some(reservation) &&
      source_capture_retained_prefix(reservation, admitted.run_id, ledger)
      is Some(count) &&
      (!writing || count == ledger.length()) => Ok(count)
    _ => Err(unavailable)
  }
}

///|
/// A synchronized suffix is not owned until its digest was advanced. Its
/// metadata is removable only when the old prefix is still exact.
fn source_capture_uncommitted_suffix(
  reservation : SourceCaptureReservation,
  run_id : String,
  ledger : FixedArray[SourceCaptureLogicalHolding],
  held : FixedArray[SourceCaptureHolding],
  fund : (Int64) -> Bool,
) -> Result[String?, Unit] {
  if reservation.state is SourceCapturePreparing &&
    reservation.holdings_digest == empty_source_capture_roster_digest {
    if ledger.is_empty() && held.is_empty() {
      return Ok(None)
    }
    guard ledger.length() == 1 &&
      source_capture_logical_digest(run_id, ledger) is Some(_) else {
      return Err(())
    }
    return Ok(Some(ledger[0].source_holding_cid))
  }
  if source_capture_logical_digest(run_id, ledger) ==
    Some(reservation.holdings_digest) {
    return Ok(None)
  }
  guard source_capture_retained_prefix(reservation, run_id, ledger)
    is Some(count) &&
    count < ledger.length() else {
    return Err(())
  }
  let last = ledger[count]
  let prefix = FixedArray::from_iter(
    held
    .iter()
    .filter(holding => holding.holding_cid != last.source_holding_cid),
  )
  guard source_capture_inventory(run_id, prefix, fund) is Some(observed) &&
    reservation.same_inventory(observed) else {
    return Err(())
  }
  Ok(Some(last.source_holding_cid))
}

///|
fn source_capture_cleanup_roster_matches(
  reservation : SourceCaptureReservation,
  run_id : String,
  ledger : FixedArray[SourceCaptureLogicalHolding],
  held : FixedArray[SourceCaptureHolding],
) -> Bool {
  if reservation.state is SourceCaptureCapacityReturned {
    // The final ledger is the last file to go. Its absence can only be
    // accepted after the Write that returned capacity.
    held.is_empty() &&
    (
      ledger.is_empty() ||
      source_capture_logical_digest(run_id, ledger) ==
      Some(reservation.holdings_digest)
    )
  } else {
    source_capture_logical_digest(run_id, ledger) ==
    Some(reservation.holdings_digest)
  }
}

///|
#export_name("clientInspectNodeSourceCaptureCleanup")
pub fn client_inspect_node_source_capture_cleanup(
  cleanup : ClientNodeSourceCaptureCleanup,
  ledger : FixedArray[SourceCaptureLogicalHolding],
  held : FixedArray[SourceCaptureHolding],
  fund : (Int64) -> Bool,
) -> Result[(String?, Bool), @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let selected = cleanup.selection
  selected.journal
  .read_snapshot(rows => {
    guard source_capture_retirement_is_current(
        rows,
        selected.original,
        selected.current,
      ) &&
      rows.matches_exact(
        selected.target.namespace_name,
        selected.target.key,
        selected.point.revision,
        selected.point.body,
      ) else {
      return Err(unavailable)
    }
    if selected.reservation.state is SourceCaptureCapacityReturned {
      guard source_capture_cleanup_roster_matches(
        selected.reservation,
        selected.target.key,
        ledger,
        held,
      ) else {
        return Err(unavailable)
      }
      return Ok((None, false))
    }
    let empty = selected.reservation.state is SourceCapturePreparing &&
      selected.reservation.holdings_digest == empty_source_capture_roster_digest
    guard !empty ||
      (
        cleanup.saved.run().1.checkpoint is None &&
        selected.point.revision == 0L &&
        selected.reservation.objects == 1
      ) else {
      return Err(unavailable)
    }
    source_capture_uncommitted_suffix(
      selected.reservation,
      selected.target.key,
      ledger,
      held,
      fund,
    )
    .map(suffix => (suffix, empty))
    .map_err(_ => unavailable)
  })
  .bind(result => result)
}

///|
#export_name("clientReleaseNodeEmptySourceCapture")
pub fn client_release_node_empty_source_capture(
  cleanup : ClientNodeSourceCaptureCleanup,
) -> Result[Unit, @node_journal.HostError] {
  let selected = cleanup.selection
  guard cleanup.saved.run().1.checkpoint is None &&
    selected.point.revision == 0L &&
    selected.reservation.state is SourceCapturePreparing &&
    selected.reservation.holdings_digest == empty_source_capture_roster_digest else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  remove_source_capture_reservation(selected)
}

///|
/// Called only after the Host's original execution owner returned its physical
/// custody. A terminal Run observation alone does not authorize file removal.
#export_name("clientBeginNodeSourceCaptureRetirement")
pub fn client_begin_node_source_capture_retirement(
  cleanup : ClientNodeSourceCaptureCleanup,
  namespace_id : String,
  cold : Bool,
  pruned_suffix : Bool,
  ledger : FixedArray[SourceCaptureLogicalHolding],
  held : FixedArray[SourceCaptureHolding],
  fund : (Int64) -> Bool,
) -> Result[(ClientNodeSourceCaptureRetirement, Bool)?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let saved = cleanup.saved
  let (_, run) = saved.run()
  let selected = cleanup.selection
  let { journal, original, target, point: before, reservation, current, .. } = selected
  let (needs_publication, original) = match
    saved.model_original_retirement_preimage(source_capture=true) {
    Some(_) => (false, original)
    None if (cold || saved.published_effect_preview() is Some(_)) &&
      saved.published_source_capture_retirement_preimage() is Some(_) =>
      (true, original)
    None if run.checkpoint is None && !pruned_suffix =>
      (
        false,
        {
          ..original,
          absent_model_scope: Some(
            @publication.publication_contract_identity(run.definition),
          ),
        },
      )
    None => return Ok(None)
  }
  let run_id = target.key
  journal
  .read_snapshot(rows => {
    if original.absent_model_scope is Some(definition_cid) &&
      !rows
      .record_reader()
      .matches(node_model_scope_index_namespace, definition_cid, None) {
      return Ok(None)
    }
    guard source_capture_retirement_is_current(rows, original, current) else {
      return Err(unavailable)
    }
    let publication = if needs_publication {
      guard source_capture_terminal_publication(
          rows,
          namespace_id,
          run,
          fund,
          saved.published_effect_preview() is Some(_),
        )
        is Some(point) else {
        return Err(unavailable)
      }
      Some(point)
    } else {
      None
    }
    guard rows.matches_exact(
      target.namespace_name,
      target.key,
      before.revision,
      before.body,
    ) else {
      return Err(unavailable)
    }
    Ok(Some({ ..original, publication, }))
  })
  .bind(result => result)
  .bind(candidate => {
    guard candidate is Some(original) else { return Ok(None) }
    guard source_capture_cleanup_roster_matches(
      reservation, run_id, ledger, held,
    ) else {
      return Err(unavailable)
    }
    let selected = match reservation.state {
      SourceCaptureRetiring | SourceCaptureCapacityReturned => Ok(before)
      SourceCaptureRetained | SourceCapturePreparing => {
        guard source_capture_inventory(run_id, held, fund) is Some(inventory) &&
          reservation.same_inventory(inventory) &&
          replace_source_capture_state(target, before, {
            ..reservation,
            state: SourceCaptureRetiring,
          })
          is Some(plan) &&
          plan.exact_replacement is Some(next) else {
          return Err(unavailable)
        }
        commit_source_capture_plan(journal, current, rows => {
          if source_capture_retirement_is_current(
              delivery_read_loan(rows),
              original,
              current,
            ) {
            Ok(plan)
          } else {
            Err(@model.ForeignOriginal)
          }
        }).map(_ => { revision: next.revision, body: next.body, })
      }
    }
    selected.map(point => {
      Some(
        (
          { journal, target, original, point, reservation, ledger, current, },
          reservation.state is SourceCaptureCapacityReturned,
        ),
      )
    })
  })
}

///|
fn source_capture_terminal_publication(
  rows : @node_journal.ReadRows,
  namespace_id : String,
  run : @publication_host.ClientRunJournalEncoding,
  fund : (Int64) -> Bool,
  effect_audit : Bool,
) -> @publication_host.ClientJournalPhysicalRow? {
  let limits = node_committed_result_limits()
  let scope = @publication_host.client_request_authority_scope_cid(run.request)
  let definition = @publication.publication_contract_identity(run.definition)
  let physical = client_bind_node_publication_read(
    rows.record_reader(),
    fund,
    None,
  )
  guard @publication.publication_index_scope_storage_key(
      namespace_id,
      scope,
      definition,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(key) &&
    physical.point(
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      key,
      limits.wire_bytes.to_int64(),
    )
    is Ok(Some(point)) &&
    @publication.decode_committed_publication_head(
      point.body,
      limits,
      effect_audit~,
    )
    is Ok(head) &&
    @publication.read_committed_publication_request(
      head,
      (name, key) => node_values_stored_publication_row(physical, name, key),
      limits,
    )
    is Ok(request) &&
    @publication.project_publication_request_context(request) is Ok(context) &&
    context.namespace_id == namespace_id &&
    context.authority_scope_cid == scope &&
    context.run_definition_cid == definition else {
    return None
  }
  Some(point)
}

///|
/// Approve only an object named by the committed retirement and still
/// authenticated to this exact capture under its existing key and AAD.
/// Missing bytes are eligible only after the file owner recorded deletion.
#export_name("clientCheckNodeSourceCaptureRetirementObject")
pub fn client_check_node_source_capture_retirement_object(
  selected : ClientNodeSourceCaptureRetirement,
  holding : SourceCaptureHolding,
  private_store : String,
  key : Bytes,
  deletion_recorded : Bool,
  fund : (Int64) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard SourceCaptureReservation::decode(selected.point.body) is Some(point) &&
    point.state is SourceCaptureRetiring &&
    @publication.valid_contract_cid(holding.object_cid) &&
    selected.ledger.any(original => {
      original.source_holding_cid == holding.holding_cid &&
      original.source_semantic_cid == holding.semantic_cid
    }) else {
    return Err(unavailable)
  }
  selected.journal
  .read_snapshot(rows => {
    guard source_capture_retirement_is_current(
        rows,
        selected.original,
        selected.current,
      ) &&
      rows.matches_exact(
        selected.target.namespace_name,
        selected.target.key,
        selected.point.revision,
        selected.point.body,
      ) else {
      return Err(unavailable)
    }
    let objects = node_content_path(private_store, "objects")
    let probe = @node_journal.attempt(() => {
      guard model_evidence_directory_exists(private_store) &&
        model_evidence_directory_exists(objects) else {
        @node_journal.abort_write(unavailable)
        return ()
      }
      ignore(
        node_content_mark_at(
          node_content_path(objects, holding.object_cid[7:].to_owned()),
        ),
      )
    })
    match probe {
      Ok(_) =>
        read_node_source_capture_file(private_store, holding, key, fund).map(_ => {
          ()
        })
      Err(cause) if deletion_recorded && node_content_missing(cause) => Ok(())
      Err(cause) => Err(cause)
    }
  })
  .bind(result => result)
}

///|
/// The physical owner supplies the exact logical holdings whose unlink and
/// directory sync completed. In one Write return its usage and advance the
/// existing record so recovery can finish the auxiliary files.
#export_name("clientFinishNodeSourceCaptureRetirement")
pub fn client_finish_node_source_capture_retirement(
  selected : ClientNodeSourceCaptureRetirement,
  removed : FixedArray[SourceCaptureLogicalHolding],
) -> Result[ClientNodeSourceCaptureRetirement, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  guard SourceCaptureReservation::decode(selected.point.body) is Some(point) &&
    point.state is SourceCaptureRetiring &&
    point.same_inventory(selected.reservation) &&
    source_capture_holdings_digest(
      selected.target.key,
      removed.map(holding => {
        (holding.source_holding_cid, holding.source_semantic_cid)
      }),
    )
    is Some(digest) &&
    digest == selected.reservation.holdings_digest else {
    return Err(unavailable)
  }
  let reservation = { ..point, state: SourceCaptureCapacityReturned, }
  guard replace_source_capture_state(
      selected.target,
      selected.point,
      reservation,
    )
    is Some(plan) &&
    plan.exact_replacement is Some(next) else {
    return Err(unavailable)
  }
  commit_source_capture_plan(selected.journal, selected.current, rows => {
    guard source_capture_retirement_is_current(
        delivery_read_loan(rows),
        selected.original,
        selected.current,
      ) &&
      release_original_model_state_capacity(
        rows,
        @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
        reservation.bytes.to_int64(),
        reservation.objects.to_int64(),
      ) else {
      return Err(@model.ForeignOriginal)
    }
    Ok(plan)
  }).map(_ => {
    ..selected,
    point: { revision: next.revision, body: next.body, },
    reservation,
  })
}

///|
#export_name("clientCompleteNodeSourceCaptureRetirement")
pub fn client_complete_node_source_capture_retirement(
  selected : ClientNodeSourceCaptureRetirement,
) -> Result[Unit, @node_journal.HostError] {
  guard selected.reservation.state is SourceCaptureCapacityReturned else {
    return Err(node_publication_coded_error("SourceCaptureCustodyUnavailable"))
  }
  remove_source_capture_reservation(selected)
}

///|
fn remove_source_capture_reservation(
  selected : ClientNodeSourceCaptureRetirement,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "SourceCaptureCustodyUnavailable",
  )
  let outcome = selected.journal.drive_write(
    (rows, _) => {
      guard source_capture_retirement_is_current(
          delivery_read_loan(rows),
          selected.original,
          selected.current,
        ) &&
        rows
        .record_writer()
        .remove_exact(
          selected.target.namespace_name,
          selected.target.key,
          selected.point,
        ) &&
        (
          selected.reservation.state is SourceCaptureCapacityReturned ||
          release_original_model_state_capacity(
            rows,
            @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
            selected.reservation.bytes.to_int64(),
            selected.reservation.objects.to_int64(),
          )
        ) else {
        @node_journal.abort_write(unavailable)
        return
      }
      if !(selected.current)() {
        @node_journal.abort_write(unavailable)
      }
    },
    () => (),
    cause => @node_journal.JournalFailed(cause),
  )
  match outcome {
    Committed(_) => Ok(())
    Conflict(cause) | DefinitelyNotCommitted(cause) | Unavailable(cause) =>
      Err(cause)
    OutcomeUnknown(_, cause) => Err(cause.unwrap_or(unavailable))
  }
}
