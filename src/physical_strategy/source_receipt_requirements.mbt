///|
/// The original logical Source occurrence. A Task can receive multiple
/// occurrences, and one occurrence can feed multiple Tasks.
#derive(Eq, Hash)
#derive(Debug)
pub(all) enum SourceOccurrenceAddress {
  DirectInput(stage~ : Int32, input~ : Int32)
  LookupInput(stage~ : Int32, input~ : Int32, step~ : Int32)
}

///|
pub fn checked_source_occurrence_address(
  source : @checked.SourceExecution,
) -> SourceOccurrenceAddress? {
  let subject = @checked.source_execution_subject(source)
  match @checked.source_execution_kind(source) {
    @checked.CarrierResponse if subject.request is @acquisition.Direct(_, _) =>
      Some(DirectInput(stage=subject.stage, input=subject.input))
    @checked.KeyedRequest(keyed) =>
      Some(
        LookupInput(
          stage=subject.stage,
          input=subject.input,
          step=@acquisition.keyed_join_step(keyed.join),
        ),
      )
    _ => None
  }
}

///|
pub fn SourceDecision::occurrence_address(
  self : Self,
) -> SourceOccurrenceAddress {
  checked_source_occurrence_address(self.original).unwrap()
}

///|
pub fn BoundSourceDecisions::occurrences(
  self : Self,
) -> Iter[SourceOccurrenceAddress] {
  self.entries.iter().map(SourceDecision::occurrence_address)
}

///|
/// A cold Read can verify the saved occurrence order before it has the
/// provider receipts required to bind physical delivery. The checked
/// Program and the ordinary binder share the same acquisition predicate.
pub fn CheckedDAG::source_occurrence_addresses(
  self : Self,
) -> Iter[SourceOccurrenceAddress] {
  self.checked_source_receipt_occurrences().map(entry => entry.1)
}

///|
fn CheckedDAG::checked_source_receipt_occurrences(
  self : Self,
) -> Iter[(@checked.SourceExecution, SourceOccurrenceAddress)] {
  let program = self.program_value()
  let mut index = 0
  Iter::Iter(() => {
    let source = @checked.source_execution_at(program, index)
    if source is Some(_) {
      index += 1
    }
    source
  }).filter_map(source => {
    checked_source_occurrence_address(source)
    .filter(_ => !checked_direct_source_has_no_receiving_use(program, source))
    .map(address => (source, address))
  })
}

///|
/// The original checked receipt addresses. Callers can observe membership
/// and order without taking ownership of the backing collection.
struct CheckedSourceReceipts(Set[SourceOccurrenceAddress])

///|
pub fn CheckedSourceReceipts::contains(
  self : Self,
  address : SourceOccurrenceAddress,
) -> Bool {
  self.0.contains(address)
}

///|
pub fn CheckedSourceReceipts::length(self : Self) -> Int32 {
  self.0.length()
}

///|
pub fn CheckedSourceReceipts::is_empty(self : Self) -> Bool {
  self.0.is_empty()
}

///|
pub fn CheckedSourceReceipts::iter(
  self : Self,
) -> Iter[SourceOccurrenceAddress] {
  self.0.iter()
}

///|
/// Require every original receipt when publishing terminal Run evidence.
pub fn CheckedDAG::all_source_receipts(self : Self) -> CheckedSourceReceipts {
  let required = Set([])
  for address in self.source_occurrence_addresses() {
    required.insert(address)
  }
  CheckedSourceReceipts(required)
}

///|
/// Require only the receipts reached by the already selected operand. This
/// borrows its checked lineage even before physical delivery is restored.
pub fn checked_operand_source_receipts(
  operand : CheckedOperandProvenance,
) -> Result[CheckedSourceReceipts, GraphIssue] {
  let required = Set([])
  for (source, address) in operand.graph.checked_source_receipt_occurrences() {
    let needed = match address {
      DirectInput(..) =>
        match operand.lineage.contains(source) {
          Ok(contains) => contains
          Err(issue) => return Err(issue)
        }
      LookupInput(stage~, step~, ..) =>
        operand.lineage.reaches_step(stage, step)
    }
    if needed {
      required.insert(address)
    }
  }
  Ok(CheckedSourceReceipts(required))
}

///|
/// A Run containing a Model can recover after any settled call, including
/// after a later Source receives its response. Keep those bodies until the
/// Run publishes. A Source read Review retains its actual replay prefix when
/// saving that Review; a prepared Effect Preview needs no Source reread.
pub fn CheckedDAG::source_receipt_requires_body(
  self : Self,
  ordinal : Int32,
) -> Result[Bool, SourceDecisionIssue] {
  let decisions = match self.bound_source_decisions() {
    Ok(decisions) => decisions
    Err(issue) => return Err(issue)
  }
  guard decisions.at(ordinal) is Some(_) else {
    return Err(ForeignSourceDecision(ordinal))
  }
  Ok(self.task_intervals.any(interval => interval.execution is ModelTask))
}
