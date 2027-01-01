///|
/// The acquisition's acknowledged position in the original Run journal.
#derive(Eq, Debug)
pub(all) enum ClientRunSourcePosition {
  NotStarted
  StartedUnconfirmed(Int64)
  Received(String)
  ReceivedWithoutBody
}

///|
#derive(Eq, Debug)
pub(all) enum ClientRunSourceProgressIssue {
  ForeignOccurrence
  MissingOccurrence
  UnexpectedReceipt
  MissingReceipt
  RequiredSourceUnavailable
  ForeignStart
  InvalidOriginal
  CapacityExceeded
}

///|
/// A signed source checkpoint can be archived before its physical Read.
/// Keep its identity in the original occurrence until acquisition starts.
#derive(Eq)
pub struct ClientRunSourceReadApproval {
  checkpoint_id : String
  checkpoint_cid : String
}

///|
#derive(Eq)
priv enum ClientRunSourceJournalPosition {
  UnopenedSource
  ApprovedSource(ClientRunSourceReadApproval)
  EnteredSource(Int64)
  CommittedSource(String?, Int64)
}

///|
fn ClientRunSourceJournalPosition::observed(
  self : Self,
) -> ClientRunSourcePosition {
  match self {
    UnopenedSource | ApprovedSource(_) => NotStarted
    EnteredSource(revision) => StartedUnconfirmed(revision)
    CommittedSource(Some(cid), _) => Received(cid)
    CommittedSource(None, _) => ReceivedWithoutBody
  }
}

///|
/// One entry per bound Source occurrence. Only the current Run Write may
/// install a successor, and dispatch waits for that Write's acknowledgement.
pub struct ClientRunSourceProgress {
  priv positions : Map[
    @strategy_view.SourceOccurrenceAddress,
    ClientRunSourceJournalPosition,
  ]
}

///|
pub fn ClientRunSourceProgress::observe(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
) -> Result[ClientRunSourcePosition, ClientRunSourceProgressIssue] {
  match self.positions.get(address) {
    Some(position) => Ok(position.observed())
    None => Err(MissingOccurrence)
  }
}

///|
/// Enumerate the validated inventory in the Run's original Store slot order.
pub fn ClientRunSourceProgress::occurrences(
  self : Self,
) -> Iter[(@strategy_view.SourceOccurrenceAddress, ClientRunSourcePosition)] {
  self.positions.iter().map(item => (item.0, item.1.observed()))
}

///|
/// Availability for an exact unopened occurrence is separate from its
/// physical progress. Old journals with no pending approval still decode.
pub fn ClientRunSourceProgress::pending_read_approval(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
) -> ClientRunSourceReadApproval? {
  match self.positions.get(address) {
    Some(ApprovedSource(approval)) => Some(approval)
    _ => None
  }
}

///|
fn ClientRunSourceProgress::retain_read_approval(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
  approval : ClientRunSourceReadApproval,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  guard self.positions.get(address) is Some(UnopenedSource) &&
    is_source_read_checkpoint_id(approval.checkpoint_id) &&
    valid_client_request_cid(approval.checkpoint_cid) else {
    return Err(ForeignStart)
  }
  let positions = self.positions.copy()
  positions[address] = ApprovedSource(approval)
  Ok({ positions, })
}

///|
/// Compute the first-start successor. An already started acquisition cannot
/// produce dispatch permission, including when its result has not been saved.
pub fn ClientRunSourceProgress::start(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
  revision : Int64,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  self.start_bound(address, revision, None)
}

///|
fn ClientRunSourceProgress::start_bound(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
  revision : Int64,
  approval : ClientRunSourceReadApproval?,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  self
  .observe(address)
  .bind(position => {
    guard position is NotStarted &&
      self.pending_read_approval(address) == approval &&
      revision > 0L else {
      return Err(ForeignStart)
    }
    let positions = self.positions.copy()
    positions[address] = EnteredSource(revision)
    Ok({ positions, })
  })
}

///|
/// Bind the exact acknowledged start to a receipt being saved in the same
/// transaction as this successor. No transition reopens a Source.
fn ClientRunSourceProgress::receive(
  self : Self,
  address : @strategy_view.SourceOccurrenceAddress,
  started_at : Int64,
  receipt_cid : String?,
  committed_at : Int64,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  self
  .observe(address)
  .bind(position => {
    guard position is StartedUnconfirmed(start) &&
      start == started_at &&
      committed_at > start else {
      return Err(ForeignStart)
    }
    if receipt_cid is Some(cid) && !valid_client_request_cid(cid) {
      return Err(UnexpectedReceipt)
    }
    let positions = self.positions.copy()
    positions[address] = CommittedSource(receipt_cid, committed_at)
    Ok({ positions, })
  })
}

///|
/// A Source read Review can preserve a live body after the acquisition has
/// already been acknowledged. Preserve that receipt's revision and keep the
/// occurrence closed to further starts.
fn ClientRunSourceProgress::retain_received_bodies(
  self : Self,
  bodies : Array[(@strategy_view.SourceOccurrenceAddress, String)],
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  let positions = self.positions.copy()
  for (address, cid) in bodies {
    guard positions.get(address) is Some(CommittedSource(None, revision)) &&
      valid_client_request_cid(cid) else {
      return Err(UnexpectedReceipt)
    }
    positions[address] = CommittedSource(Some(cid), revision)
  }
  Ok({ positions, })
}

///|
/// Check the receiving Model's operand against the committed Run. Later
/// Sources keep their original position and do not authorize a new dispatch.
pub fn ClientRunSourceProgress::verify_receipts(
  self : Self,
  required : Set[@strategy_view.SourceOccurrenceAddress],
) -> Result[Unit, ClientRunSourceProgressIssue] {
  for address in required {
    match self.observe(address) {
      Ok(Received(_)) => ()
      Ok(_) => return Err(RequiredSourceUnavailable)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Authenticate the bodies reconstructed in the Run's original slot order.
pub fn ClientRunSourceProgress::verify_receipt_bodies(
  self : Self,
  receipts : Iter[(@strategy_view.SourceOccurrenceAddress, String)],
) -> Result[Unit, ClientRunSourceProgressIssue] {
  for (address, position) in self.positions.iter() {
    if position is CommittedSource(Some(cid), _) {
      match receipts.next() {
        Some((actual_address, actual_cid)) if actual_address == address &&
          actual_cid == cid => ()
        None => return Err(MissingReceipt)
        Some(_) => return Err(UnexpectedReceipt)
      }
    }
  }
  if receipts.next() is Some(_) {
    Err(UnexpectedReceipt)
  } else {
    Ok(())
  }
}

///|
/// Reconstruct the original waiting cut from this Run's acknowledged
/// receipts. A later receipt still needs full body validation on reopen.
pub fn ClientRunSourceProgress::checkpoint_source_captures(
  self : Self,
  waiting_revision : Int64,
  current_revision : Int64,
) -> Result[Array[String], ClientRunSourceProgressIssue] {
  guard waiting_revision > 0L && waiting_revision <= current_revision else {
    return Err(InvalidOriginal)
  }
  let receipts = []
  for (_, position) in self.positions {
    match position {
      UnopenedSource | ApprovedSource(_) => ()
      EnteredSource(_) => return Err(RequiredSourceUnavailable)
      CommittedSource(cid, revision) => {
        guard revision <= current_revision else { return Err(InvalidOriginal) }
        if revision <= waiting_revision && cid is Some(body) {
          receipts.push(body)
        }
      }
    }
  }
  Ok(receipts)
}

///|
/// Emit the private member of the existing Run row. The same writer measures
/// its syntax and retained bytes before materializing the canonical text.
pub fn ClientRunSourceProgress::journal_wire(
  self : Self,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientRunSourceProgressIssue] {
  client_run_source_progress_wire(
    () => self.positions.iter(),
    max_bytes,
    max_nodes,
    fund,
  )
}

///|
fn client_run_source_progress_wire(
  entries : () -> Iter[
    (@strategy_view.SourceOccurrenceAddress, ClientRunSourceJournalPosition),
  ],
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientRunSourceProgressIssue] {
  let emit = fn(writer : @encode.Writer) raise @encode.EncodeFailure {
    @encode.begin_array(writer)
    for (address, position) in entries() {
      @encode.begin_array(writer)
      let (stage, input, lookup) = match address {
        DirectInput(stage~, input~) => (stage, input, None)
        LookupInput(stage~, input~, step~) => (stage, input, Some(step))
      }
      @encode.number_value(writer, stage.to_double())
      @encode.number_value(writer, input.to_double())
      match lookup {
        Some(step) => @encode.number_value(writer, step.to_double())
        None => @encode.null_value(writer)
      }
      match position {
        UnopenedSource => @encode.string_value(writer, "not_started")
        ApprovedSource(approval) => {
          @encode.string_value(writer, "not_started")
          @encode.string_value(writer, approval.checkpoint_id)
          @encode.string_value(writer, approval.checkpoint_cid)
        }
        EnteredSource(revision) => {
          @encode.string_value(writer, "started_unconfirmed")
          @encode.string_value(writer, revision.to_string())
        }
        CommittedSource(cid, revision) => {
          @encode.string_value(writer, "received")
          if cid is Some(body) {
            @encode.string_value(writer, body)
          }
          @encode.string_value(writer, revision.to_string())
        }
      }
      @encode.end_array(writer)
    }
    @encode.end_array(writer)
  }
  try {
    let measure = @encode.measuring_writer(max_bytes, max_nodes, 3)
    emit(measure)
    let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
    guard fund(bytes, nodes, depth) else { return Err(CapacityExceeded) }
    let writer = @encode.writer(bytes, nodes, depth)
    emit(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(CapacityExceeded)
  }
}

///|
fn read_run_source_position(
  fields : ArrayView[@decode.Cursor],
) -> Result[ClientRunSourceJournalPosition, ClientRunSourceProgressIssue] {
  guard fields.get(0) is Some(tag) && @decode.text(tag) is Ok(tag) else {
    return Err(InvalidOriginal)
  }
  match (tag, fields) {
    ("not_started", [_]) => Ok(UnopenedSource)
    ("not_started", [_, id, cid]) => {
      guard @decode.text(id) is Ok(checkpoint_id) &&
        is_source_read_checkpoint_id(checkpoint_id) &&
        @decode.text(cid) is Ok(checkpoint_cid) &&
        valid_client_request_cid(checkpoint_cid) else {
        return Err(InvalidOriginal)
      }
      Ok(ApprovedSource({ checkpoint_id, checkpoint_cid, }))
    }
    ("started_unconfirmed", [_, value]) =>
      match @decode.decimal_int64(value) {
        Ok(revision) if revision > 0L => Ok(EnteredSource(revision))
        _ => Err(InvalidOriginal)
      }
    ("received", [_, revision]) =>
      match @decode.decimal_int64(revision) {
        Ok(revision) if revision > 0L => Ok(CommittedSource(None, revision))
        _ => Err(InvalidOriginal)
      }
    ("received", [_, value, revision]) => {
      guard @decode.text(value) is Ok(cid) &&
        valid_client_request_cid(cid) &&
        @decode.decimal_int64(revision) is Ok(revision) &&
        revision > 0L else {
        return Err(InvalidOriginal)
      }
      Ok(CommittedSource(Some(cid), revision))
    }
    _ => Err(InvalidOriginal)
  }
}

///|
/// Decode only explicit states for the exact original occurrence inventory.
/// An absent Run member never reaches this decoder as an empty array.
pub fn read_client_run_source_progress(
  wire : String,
  original : @strategy_view.BoundSourceDecisions,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  read_client_run_source_inventory(
    wire,
    original.occurrences(),
    max_bytes,
    max_nodes,
    fund,
  )
}

///|
/// Before receipt decoding, use the checked acquisition order without binding
/// or reselecting a physical reader.
pub fn read_client_run_source_progress_from_graph(
  wire : String,
  graph : @strategy_view.CheckedDAG,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  read_client_run_source_inventory(
    wire,
    graph.source_occurrence_addresses(),
    max_bytes,
    max_nodes,
    fund,
  )
}

///|
fn read_client_run_source_inventory(
  wire : String,
  expected : Iter[@strategy_view.SourceOccurrenceAddress],
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  decode_authenticated_run_source_progress(wire, max_bytes, max_nodes, fund).bind(progress => {
      let actual = progress.occurrences()
      for address in expected {
        guard actual.next() is Some((observed, _)) else {
          return Err(MissingOccurrence)
        }
        guard observed == address else { return Err(ForeignOccurrence) }
      }
      if actual.next() is Some(_) {
        Err(InvalidOriginal)
      } else {
        Ok(progress)
      }
    },
  )
}

///|
/// The authenticated Run row owns this private inventory. Readers that have
/// the checked Plan also compare the full ordered inventory against it.
pub fn decode_authenticated_run_source_progress(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[ClientRunSourceProgress, ClientRunSourceProgressIssue] {
  guard @scalar.admit_utf8_length(wire, max_bytes) is Ok(bytes) else {
    return Err(CapacityExceeded)
  }
  let max_nodes = Int32::min(max_nodes, bytes)
  guard max_nodes > 0 && fund(bytes, max_nodes, 3) else {
    return Err(CapacityExceeded)
  }
  guard @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: bytes,
      max_nodes,
      max_depth: 3,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes,
      max_depth: 3,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    })
    is Ok(cursor) &&
    @decode.elements(cursor) is Ok(entries) else {
    return Err(InvalidOriginal)
  }
  let positions = Map([])
  for row in entries {
    guard @decode.elements(row) is Ok(fields) &&
      fields is [stage, input, lookup, ..] &&
      @decode.int32(stage) is Ok(stage) &&
      @decode.int32(input) is Ok(input) &&
      stage >= 0 &&
      input >= 0 else {
      return Err(InvalidOriginal)
    }
    let observed = if @decode.is_null(lookup) {
      @strategy_view.DirectInput(stage~, input~)
    } else {
      guard @decode.int32(lookup) is Ok(step) && step >= 0 else {
        return Err(InvalidOriginal)
      }
      @strategy_view.LookupInput(stage~, input~, step~)
    }
    guard !positions.contains(observed) else { return Err(ForeignOccurrence) }
    match read_run_source_position(fields[3:]) {
      Ok(position) => positions[observed] = position
      Err(issue) => return Err(issue)
    }
  }
  // The authenticated Run row retains the original bytes for CAS. Reading
  // checks the closed positions against the bound occurrences without a Write.
  Ok({ positions, })
}

///|
/// Select the initial state only for the original first-start Write. A
/// retained Run with an absent member cannot use this operation to reset it.
pub fn ClientRunJournalEncoding::initial_source_progress(
  self : Self,
  original : @strategy_view.BoundSourceDecisions?,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientRunSourceProgressIssue] {
  guard self.dispatch_reserved &&
    !self.physical_start_claimed &&
    !self.cancellation_requested() &&
    self.source_progress is None else {
    return Err(ForeignStart)
  }
  client_run_source_progress_wire(
    () => {
      match original {
        Some(decisions) =>
          decisions.occurrences().map(address => (address, UnopenedSource))
        None => [].iter()
      }
    },
    max_bytes,
    max_nodes,
    fund,
  )
}

///|
/// The existing original Run Writer applies one typed transition per
/// acknowledged acquisition boundary.
pub(all) enum ClientRunSourceTransition {
  EnterAcquisition(@strategy_view.SourceOccurrenceAddress)
  EnterApprovedAcquisition(
    @strategy_view.SourceOccurrenceAddress,
    ClientRunSourceReadApproval,
  )
  SaveAcquisitionReceipt(@strategy_view.SourceOccurrenceAddress, Int64, String?)
}

///|
/// Build the successor from the exact Run observed by the current Write. The
/// Write must guard that row and return its original commit acknowledgement
/// before I/O. A receipt transition must share the Write preserving its data.
pub fn ClientRunJournalEncoding::advance_source_progress(
  self : Self,
  revision : Int64,
  original : @strategy_view.BoundSourceDecisions,
  action : ClientRunSourceTransition,
  max_bytes : Int32,
  max_nodes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientRunSourceProgressIssue] {
  guard revision >= 0L &&
    revision < 9223372036854775807L &&
    self.physical_start_claimed &&
    !self.cancellation_requested() &&
    self.source_progress is Some(wire) else {
    return Err(ForeignStart)
  }
  let progress = match
    read_client_run_source_progress(wire, original, max_bytes, max_nodes, fund) {
    Ok(progress) => progress
    Err(issue) => return Err(issue)
  }
  let successor = match action {
    EnterAcquisition(address) => progress.start(address, revision + 1L)
    EnterApprovedAcquisition(address, approval) =>
      progress.start_bound(address, revision + 1L, Some(approval))
    SaveAcquisitionReceipt(address, started_at, cid) =>
      if started_at > revision {
        Err(ForeignStart)
      } else {
        progress.receive(address, started_at, cid, revision + 1L)
      }
  }
  successor.bind(progress => progress.journal_wire(max_bytes, max_nodes, fund))
}
