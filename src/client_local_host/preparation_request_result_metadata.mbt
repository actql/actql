///|
// Fixed roles in the existing READ caller, not a second ledger or a CID cache:
// service entry/index/manifest/retention/extension; delivery entry; selected
// entry/binding; temporary metadata inventory; schema wire/field holding;
// one holding record and the selected extension record. No role deduplicates
// another live body merely because their CIDs or values compare equal.
priv struct ClientRequestResultMetadataBudget {
  slots : Array[Int64]
  mut active : Bool
  mut before_retention : Int64
  mut before_execution : Int64
  mut before_held : Int64
  mut peak : Int64
  mut run_decode_peak : (Int64, Bool)?
  mut capture_scratch : Int64
  mut submitted_decode_peak : (Int64, (Int32, Int64, Int32, Int32)?)?
}

///|
fn[I] result_read_metadata_active(owner : ClientRequestPreparation[I]) -> Bool {
  owner.result_read_metadata is Some(value) && value.active
}

///|
fn[I] result_read_capture_scratch(owner : ClientRequestPreparation[I]) -> Int64 {
  match owner.result_read_metadata {
    Some(value) => value.capture_scratch
    None => 0L
  }
}

///|
fn result_read_metadata_held(
  value : ClientRequestResultMetadataBudget,
) -> Int64 {
  let mut held = 0L
  for cost in value.slots {
    held += cost
  }
  held
}

///|
// The pre-read bound is temporary constructor demand. It is never recorded as
// the retained node count of a long string or accumulated across finished reads.
pub fn[I] reserve_request_result_read_metadata(
  owner : ClientRequestPreparation[I],
  input : I,
  bytes : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if bytes < 0 {
    return Err(Policy)
  }
  let peak = match
    result_read_data_cost(
      bytes.to_int64(),
      6L * bytes.to_int64(),
      2L * bytes.to_int64(),
    ) {
    Some(value) => value
    None => return Err(Policy)
  }
  reserve_request_result_read_metadata_peak(owner, input, peak)
}

///|
/// Reserve an already priced constructor on the same Read and in the same
/// temporary metadata phase. The caller prices its exact data shape before
/// materialization and keeps the charge through delivery. No raw byte
/// pricing is repeated on this capacity.
pub fn[I] reserve_request_result_read_construction(
  owner : ClientRequestPreparation[I],
  input : I,
  peak : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if peak <= 0 {
    return Err(Policy)
  }
  reserve_request_result_read_metadata_peak(owner, input, peak.to_int64())
}

///|
/// Price the Journal row writer and its UTF-8 output on the original pending
/// request. Each funded group can retain its outputs until the request returns.
pub fn[I] reserve_request_journal_row_construction(
  owner : ClientRequestPreparation[I],
  input : I,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard @encode.text_writer_construction_inventory(bytes, nodes, depth)
    is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers + 1L,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
      owned_wire_bytes: bytes.to_int64(),
    })
    is Some(peak) else {
    return Err(Policy)
  }
  reserve_request_result_read_metadata_peak(owner, input, peak)
}

///|
fn[I] check_request_result_metadata_owner(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.phase
    is (Open
    | ResultRead
    | ExplanationRead
    | ExplanationContextRead
    | ExplanationReadComplete) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
fn[I] reserve_request_result_read_metadata_peak(
  owner : ClientRequestPreparation[I],
  input : I,
  peak : Int64,
  capture~ : Bool = false,
) -> Result[Unit, ClientRequestPreparationIssue] {
  match check_request_result_metadata_owner(owner, input) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let old = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  let value = match owner.result_read_metadata {
    Some(value) => value
    None => {
      let value = {
        slots: Array::make(12, 0L),
        active: false,
        before_retention: 0L,
        before_execution: 0L,
        before_held: 0L,
        peak: 0L,
        run_decode_peak: None,
        capture_scratch: 0L,
        submitted_decode_peak: None,
      }
      owner.result_read_metadata = Some(value)
      value
    }
  }
  let phase = owner.phase
  owner.phase = Selecting
  let result = @resources.reserve_working_preparation_phase(
    owner.capacity,
    input,
    old.0 + peak,
    old.1 + peak,
  )
  owner.phase = phase
  match result {
    Err(issue) => Err(Capacity(issue))
    Ok(_) => {
      if capture {
        value.capture_scratch += peak
      } else {
        if !value.active {
          value.before_retention = old.0 - value.capture_scratch
          value.before_execution = old.1 - value.capture_scratch
          value.before_held = result_read_metadata_held(value)
          value.peak = 0L
        }
        value.peak += peak
        value.active = true
      }
      Ok(())
    }
  }
}

///|
/// The caller acknowledges only after the stored Capture and its physical
/// Read have returned. A failed scope keeps its charge until Request cleanup.
pub fn[I] with_request_result_capture_scratch(
  owner : ClientRequestPreparation[I],
  input : I,
  read : ((Int32) -> Bool) -> Bool,
) -> Result[Unit, ClientRequestPreparationIssue] {
  match check_request_result_metadata_owner(owner, input) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard result_read_capture_scratch(owner) == 0L else { return Err(WrongPhase) }
  let mut refusal : ClientRequestPreparationIssue? = None
  let returned = read(peak => {
    if refusal is Some(_) {
      false
    } else if peak <= 0 {
      refusal = Some(Policy)
      false
    } else {
      match
        reserve_request_result_read_metadata_peak(
          owner,
          input,
          peak.to_int64(),
          capture=true,
        ) {
        Ok(_) => true
        Err(issue) => {
          refusal = Some(issue)
          false
        }
      }
    }
  })
  if refusal is Some(issue) {
    return Err(issue)
  }
  guard returned &&
    owner.result_read_metadata is Some(value) &&
    value.capture_scratch > 0L else {
    return Ok(())
  }
  let old = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  let scratch = value.capture_scratch
  let phase = owner.phase
  owner.phase = Selecting
  let result = @resources.reconcile_working_preparation_phase(
    owner.capacity,
    input,
    old.0 - scratch,
    old.1 - scratch,
  )
  owner.phase = phase
  match result {
    Err(issue) => Err(Capacity(issue))
    Ok(_) => {
      value.capture_scratch = 0L
      Ok(())
    }
  }
}

///|
/// Return the original opened by this synchronous Journal Write. The body
/// and its decoded originals stay charged through the observed transaction.
/// The writer funds its plan and returned entries separately.
pub fn[I] with_request_effect_dispatch_original(
  owner : ClientRequestPreparation[I],
  input : I,
  write : ((() -> Bool) -> Bool) -> Bool,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if check_request_result_metadata_owner(owner, input) is Err(issue) {
    return Err(issue)
  }
  let peak = () => {
    owner.result_read_metadata.map(value => value.peak).unwrap_or(0L)
  }
  let mut scratch = 0L
  let complete = write(reserve => {
    let before = peak()
    let accepted = reserve()
    scratch += peak() - before
    accepted
  })
  if complete && scratch > 0L && owner.result_read_metadata is Some(value) {
    reconcile_request_journal_decode_scratch(owner, input, value, scratch)
  } else {
    Ok(())
  }
}

///|
/// Carry the decoded Run into subsequent work on this same Request. The
/// parser and canonical comparison are temporary, while the returned exact
/// row and its decoded originals remain funded until their existing end.
pub fn[I] reserve_request_run_journal_decode(
  owner : ClientRequestPreparation[I],
  input : I,
  stage : @publication_host.ClientRunJournalConstruction,
  require_retained_identity~ : Bool = false,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard @publication_host.client_run_journal_decode_construction(
      stage,
      require_retained_identity~,
    )
    is Some((retained, working)) &&
    working > 0L &&
    working <= 2147483647L else {
    return Err(Policy)
  }
  if stage is @publication_host.RunJournalParse(_) {
    return reserve_request_result_read_metadata_peak(owner, input, working).map(_ => {
        owner.result_read_metadata.unwrap().run_decode_peak = Some(
          (working, require_retained_identity),
        )
      },
    )
  }
  guard owner.result_read_metadata is Some(value) &&
    value.active &&
    value.run_decode_peak is Some((peak, retained_identity)) &&
    retained_identity == require_retained_identity else {
    return Err(WrongPhase)
  }
  if stage is @publication_host.RunJournalCanonical(_, _, _, _) ||
    stage is @publication_host.RunJournalDefinition(_, _, _, _, _) {
    // The exact decoder quote includes the parsed original that is still
    // live. Grow the same peak by the excess needed for canonical work.
    if working <= peak {
      return check_request_result_metadata_owner(owner, input)
    }
    return reserve_request_result_read_metadata_peak(
      owner,
      input,
      working - peak,
    ).map(_ => {
      value.run_decode_peak = Some((working, require_retained_identity))
    })
  }
  reconcile_request_journal_decode_scratch(owner, input, value, peak - retained).map(_ => {
      value.run_decode_peak = None
    },
  )
}

///|
/// Reuse the parsing peak for the same Submitted decode. Return only its
/// scratch after the original row compared equal and the decoder has returned.
pub fn[I] reserve_request_submitted_journal_decode(
  owner : ClientRequestPreparation[I],
  input : I,
  stage : @publication_host.ClientSubmittedJournalConstruction,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard @publication_host.client_submitted_journal_decode_construction(stage)
    is Some((retained, working, _)) &&
    working > 0L &&
    working <= 2147483647L else {
    return Err(Policy)
  }
  if stage is @publication_host.SubmittedJournalParse(_) {
    return reserve_request_result_read_metadata_peak(owner, input, working).map(_ => {
        owner.result_read_metadata.unwrap().submitted_decode_peak = Some(
          (working, None),
        )
      },
    )
  }
  if stage is @publication_host.SubmittedJournalStateManifest(_, _, _, _, _) {
    return reserve_request_result_read_metadata_peak(owner, input, working)
  }
  guard owner.result_read_metadata is Some(value) &&
    value.active &&
    value.submitted_decode_peak is Some((peak, measured)) else {
    return Err(WrongPhase)
  }
  match stage {
    @publication_host.SubmittedJournalIntent(_, _, _, _) => {
      if measured is Some(_) {
        return Err(WrongPhase)
      }
      if working <= peak {
        return check_request_result_metadata_owner(owner, input)
      }
      reserve_request_result_read_metadata_peak(owner, input, working - peak).map(_ => {
          value.submitted_decode_peak = Some((working, None))
        },
      )
    }
    @publication_host.SubmittedJournalCanonical(bytes, text, nodes, depth) => {
      if measured is Some(_) {
        return Err(WrongPhase)
      }
      let reserve = if working <= peak {
        check_request_result_metadata_owner(owner, input)
      } else {
        reserve_request_result_read_metadata_peak(owner, input, working - peak)
      }
      reserve.map(_ => {
        value.submitted_decode_peak = Some(
          (Int64::max(working, peak), Some((bytes, text, nodes, depth))),
        )
      })
    }
    @publication_host.SubmittedJournalRetained(bytes, text, nodes, depth) => {
      if measured != Some((bytes, text, nodes, depth)) || retained > peak {
        return Err(Policy)
      }
      reconcile_request_journal_decode_scratch(
        owner,
        input,
        value,
        peak - retained,
      ).map(_ => value.submitted_decode_peak = None)
    }
    @publication_host.SubmittedJournalParse(_)
    | @publication_host.SubmittedJournalStateManifest(_, _, _, _, _) =>
      Err(WrongPhase)
  }
}

///|
fn[I] reconcile_request_journal_decode_scratch(
  owner : ClientRequestPreparation[I],
  input : I,
  value : ClientRequestResultMetadataBudget,
  scratch : Int64,
) -> Result[Unit, ClientRequestPreparationIssue] {
  match check_request_result_metadata_owner(owner, input) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let old = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  let phase = owner.phase
  owner.phase = Selecting
  let result = @resources.reconcile_working_preparation_phase(
    owner.capacity,
    input,
    old.0 - scratch,
    old.1 - scratch,
  )
  owner.phase = phase
  match result {
    Err(issue) => Err(Capacity(issue))
    Ok(_) => {
      value.peak -= scratch
      Ok(())
    }
  }
}

///|
fn[I] set_request_result_metadata_slot(
  owner : ClientRequestPreparation[I],
  input : I,
  slot : Int32,
  cost : Int64,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard (owner.phase == Open || owner.phase == ResultRead) &&
    owner.result_read_metadata is Some(value) else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  if slot < 0 || slot >= value.slots.length() || cost < 0L {
    return Err(Policy)
  }
  let delta = cost - value.slots[slot]
  if !value.active && delta > 0L {
    return Err(WrongPhase)
  }
  if value.active {
    if result_read_metadata_held(value) + delta - value.before_held > value.peak {
      return Err(Policy)
    }
  } else {
    let old = match
      @resources.preparation_capacity_working_extents(owner.capacity, input) {
      Ok(value) => value
      Err(issue) => return Err(Capacity(issue))
    }
    let phase = owner.phase
    owner.phase = Selecting
    let result = @resources.reconcile_working_preparation_phase(
      owner.capacity,
      input,
      old.0 + delta,
      old.1 + delta,
    )
    owner.phase = phase
    if result is Err(issue) {
      return Err(Capacity(issue))
    }
  }
  value.slots[slot] = cost
  if owner.result_read is Some(read) {
    read.base_retention += delta
    read.base_execution += delta
  }
  Ok(())
}

///|
/// This observes the SAME admitted tree and cached encoder usage. No wire is
/// reissued, parsed or admitted to price a retained role. Mode 0 retains only
/// the parsed JS body; 1 the opaque contract; 2 both actual representations.
pub fn[I] retain_request_result_metadata_contract(
  owner : ClientRequestPreparation[I],
  input : I,
  slot : Int32,
  contract : @publication.PublicationContract,
  mode : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if mode < 0 || mode > 2 {
    return Err(Policy)
  }
  guard @publication.publication_contract_wire_usage(contract)
    is Some((bytes, nodes, depth)) else {
    return Err(Policy)
  }
  let extent = match
    @publication.publication_contract_representation_extent(
      contract,
      nodes,
      depth,
      Int64::min(2147483647L, 4L * bytes.to_int64() + 1024L).to_int(),
    ) {
    Ok(value) => value
    Err(_) => return Err(Policy)
  }
  let tree = extent.canonical
  let canonical = match
    @execution.preparation_representation_cost({
      record_headers: extent.contract_records +
      extent.contract_strings +
      3L * tree.nodes +
      tree.strings +
      tree.arrays +
      tree.objects +
      2L * tree.object_backing_slots,
      reference_slots: 8L * extent.contract_records +
      extent.contract_strings +
      2L * tree.nodes +
      tree.array_backing_slots +
      3L * tree.object_backing_slots,
      scalar_words: 4L * extent.contract_records + 2L * tree.nodes,
      owned_utf16_units: extent.contract_text_utf16_units +
      tree.text_utf16_units,
      owned_wire_bytes: 0L,
    }) {
    Some(value) => value
    None => return Err(Policy)
  }
  let parsed = match
    result_read_data_cost(tree.nodes, tree.text_utf16_units, 0L) {
    Some(value) => value
    None => return Err(Policy)
  }
  set_request_result_metadata_slot(
    owner,
    input,
    slot,
    if mode == 0 {
      parsed
    } else if mode == 1 {
      canonical
    } else {
      canonical + parsed
    },
  )
}

///|
/// Fixed closed-schema producer observations, including the schema wire and
/// field-name holding. DATA cannot supply a different Request or reservation.
pub fn[I] retain_request_result_metadata_data(
  owner : ClientRequestPreparation[I],
  input : I,
  slot : Int32,
  nodes : Int32,
  text_units : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  if nodes < 0 || text_units < 0 {
    return Err(Policy)
  }
  let cost = match
    result_read_data_cost(nodes.to_int64(), text_units.to_int64(), 0L) {
    Some(value) => value
    None => return Err(Policy)
  }
  set_request_result_metadata_slot(owner, input, slot, cost)
}

///|
pub fn[I] release_request_result_metadata(
  owner : ClientRequestPreparation[I],
  input : I,
  slot : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  set_request_result_metadata_slot(owner, input, slot, 0L)
}

///|
/// Only the original producer calls this after its decoder/FD scratch ended.
/// A pending failure skips it and keeps the peak until original cleanup ACK.
pub fn[I] finish_request_result_metadata(
  owner : ClientRequestPreparation[I],
  input : I,
  retain~ : Bool = false,
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard (owner.phase == Open || owner.phase == ResultRead) &&
    owner.result_read_metadata is Some(value) &&
    value.active else {
    return Err(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(ForeignOriginal)
  }
  // A canonical delivery can retain material assembled under this phase
  // through its codec and sink. Those reservations stay on the same parent.
  if retain {
    if owner.result_read is Some(read) {
      read.base_retention += value.peak
      read.base_execution += value.peak
    }
    value.active = false
    value.peak = 0L
    value.run_decode_peak = None
    value.submitted_decode_peak = None
    return Ok(())
  }
  let delta = result_read_metadata_held(value) - value.before_held
  let phase = owner.phase
  owner.phase = Selecting
  let result = @resources.reconcile_working_preparation_phase(
    owner.capacity,
    input,
    value.before_retention + delta + value.capture_scratch,
    value.before_execution + delta + value.capture_scratch,
  )
  owner.phase = phase
  match result {
    Err(issue) => Err(Capacity(issue))
    Ok(_) => {
      value.active = false
      value.peak = 0L
      value.run_decode_peak = None
      value.submitted_decode_peak = None
      Ok(())
    }
  }
}
