///|
/// Bounded revalidation of stored typed rows in a newly prepared runtime.
/// This produces content admission only, never execution/completion evidence.
/// The installed Host must independently verify custody and physical read end.
struct RetainedContentRead {
  expected : RetainedCompletionDescriptor
  stream : AdmittedOutputStream
  mut open : Bool
  mut capture : RetainedContentCapture?
}

///|
/// These provisional cells stay private until the same read has verified
/// the full ordered content and its Host has authenticated the occurrence.
priv struct RetainedContentCapture {
  rows : Array[Array[@admitted.Value]]
  mut receipt : AdmittedOutputStreamReceipt?
}

///|
pub(all) enum RetainedContentReadIssue {
  ForeignContract
  MetadataLimit
  Encoding(OutputStreamIssue)
  Row(RetainedRowDecodeIssue)
  IdentityMismatch
  Closed
}

///|
pub fn prepare_retained_content_read(
  preparation : CompletionPreparation,
  expected : RetainedCompletionDescriptor,
  max_rows : Int32,
  values : ValueLimits,
  wire : RowWireLimits,
  max_batch_bytes : Int32,
  retain_rows~ : Bool = false,
) -> Result[RetainedContentRead, RetainedContentReadIssue] {
  let owner = completion_preparation_owner(preparation)
  let prepared = @lower.bound_preparation(owner)
  if expected.registry_cid != preparation.contracts.registry_cid ||
    expected.values_contract_cid != preparation.contracts.values_contract_cid ||
    expected.output_step < 0 ||
    expected.input_count != @lower.preparation_input_count(prepared) {
    return Err(ForeignContract)
  }
  guard @lower.preparation_schema_at(prepared, Step(expected.output_step))
    is Some(schema) &&
    @schema.field_count(schema) == expected.columns else {
    return Err(ForeignContract)
  }
  if expected.rows < 0 ||
    expected.rows > max_rows ||
    expected.bytes < 0 ||
    expected.bytes > wire.max_bytes ||
    expected.nodes < 0 ||
    expected.nodes > wire.max_nodes ||
    expected.depth < 0 ||
    expected.depth > wire.max_depth ||
    expected.values.nodes < 0 ||
    expected.values.nodes > values.max_nodes ||
    expected.values.text_bytes < 0 ||
    expected.values.text_bytes > values.max_text_bytes ||
    expected.values.work < 0 ||
    expected.values.work > values.max_work {
    return Err(MetadataLimit)
  }
  match
    prepare_admitted_output_stream(
      owner,
      Step(expected.output_step),
      max_rows,
      values,
      wire,
      max_batch_bytes,
    ) {
    Err(issue) => Err(Encoding(issue))
    Ok(stream) =>
      Ok({
        expected,
        stream,
        open: true,
        capture: if retain_rows {
          Some({ rows: [], receipt: None, })
        } else {
          None
        },
      })
  }
}

///|
pub fn cancel_retained_content_read(value : RetainedContentRead) -> Bool {
  if !value.open {
    return false
  }
  value.open = false
  value.capture = None
  cancel_admitted_output_stream(value.stream) |> ignore
  true
}

///|
/// Actual logical admission work owned by this reader, including a partial
/// failed row. Cancellation and finish do not erase the cumulative counter.
/// This observation is not content admission or completion authority.
pub fn retained_content_read_cumulative_work(
  value : RetainedContentRead,
) -> Int64 {
  let budget = value.stream.buffer.budget
  budget.work.to_int64() + budget.external_work.to_int64()
}

///|
/// The same typed decoder and canonical encoder as representation conversion.
/// Canonical text batches are discarded here: the immutable source already
/// exists, and validation must not require an additional full-body copy.
/// An optional trusted current reissuer admits exact opaque stored references;
/// row JSON alone never issues reference authority.
pub fn append_retained_content_read(
  value : RetainedContentRead,
  row : String,
  limits : RetainedRowDecodeLimits,
  reference_issuer? : @admitted.ReferenceIssuer,
) -> Result[Unit, RetainedContentReadIssue] {
  if !value.open {
    return Err(Closed)
  }
  let cells = match
    decode_retained_row(
      value.stream.buffer.schema,
      row,
      limits,
      reference_issuer?,
    ) {
    Ok(cells) => cells
    Err(issue) => {
      cancel_retained_content_read(value) |> ignore
      return Err(Row(issue))
    }
  }
  match
    append_admitted_output_stream_row(
      value.stream,
      cells.length(),
      column => cells.get(column),
      true,
      retained?=value.capture.map(capture => capture.rows),
    ) {
    Ok(_) => Ok(())
    Err(issue) => {
      cancel_retained_content_read(value) |> ignore
      Err(Encoding(issue))
    }
  }
}

///|
/// Exact ordered content verification is still not proof of computation, nor
/// permission to substitute equal contents for a different producer/attempt.
pub fn finish_retained_content_read(
  value : RetainedContentRead,
) -> Result[AdmittedOutputStreamReceipt, RetainedContentReadIssue] {
  if !value.open {
    return Err(Closed)
  }
  value.open = false
  let (receipt, _) = match finish_admitted_output_stream(value.stream) {
    Ok(receipt) => receipt
    Err(issue) => {
      value.capture = None
      return Err(Encoding(issue))
    }
  }
  if !receipt.matches_retained_descriptor(value.expected) {
    value.capture = None
    return Err(IdentityMismatch)
  }
  if value.capture is Some(capture) {
    capture.receipt = Some(receipt)
  }
  Ok(receipt)
}

///|
fn AdmittedOutputStreamReceipt::matches_retained_descriptor(
  self : Self,
  expected : RetainedCompletionDescriptor,
) -> Bool {
  self.cid == expected.rows_cid &&
  self.rows == expected.rows &&
  self.bytes == expected.bytes &&
  self.nodes == expected.nodes &&
  self.depth == expected.depth &&
  self.usage == expected.values
}
