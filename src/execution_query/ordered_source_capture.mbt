///|
/// Output verified by the installed Source reader. Complete input admission,
/// key validation, the match count and the ordered slice belong to the same
/// authorized read view. The verifier must remain current for both statements.
pub(all) struct VerifiedOrderedSourceOutput {
  input : @execution.SuppliedRelationRead
  output : @execution.CompletedOutput
  matching_rows : Int64
  wire_bytes : Int32
}

///|
pub(all) struct CapturedSourcePushdown {
  registration : String
  steps : ArrayView[@environment.SourcePushdownStepDecision]
}

///|
priv struct OrderedTarget {
  program : @context.ProgramSourceIdentity
  owner : @lower.BoundPrepared
  input : Int32
  target : @pipeline.Target
  sort_step : Int32
  take_step : Int32
  count : Int64
  offset : Int64
}

///|
struct OrderedSourceCapturePort[Proof] {
  checked : OrderedTarget
  verify : (Proof) -> VerifiedOrderedSourceOutput?
  pushdown : CapturedSourcePushdown?
}

///|
/// Install the receiving port for a direct Source -> Sort -> Take prefix.
/// The installed verifier owns physical read and completion admission. The
/// existing ordered Take position is the receiving port for the slice, so its
/// consumers do not bind the slice as an unfiltered Source input.
pub fn[Proof] prepare_trusted_ordered_source_capture(
  source : @acquisition.SourceAcquisition,
  program : @context.ProgramSourceIdentity,
  sequence : @lower.PreparedSequence,
  take : @lower.PreparedKernel,
  max_work : Int32,
  verify : (Proof) -> VerifiedOrderedSourceOutput?,
  pushdown~ : CapturedSourcePushdown? = None,
) -> Result[OrderedSourceCapturePort[Proof], CapturedSourceIssue] {
  ordered_target(source, program, sequence, take, max_work, false).map(checked => {
    checked,
    verify,
    pushdown,
  })
}

///|
pub struct OrderedSourceSteps {
  sort : Int32
  take : Int32
  output : Int32
}

///|
/// The terminal chain may include name-preserving column selection. The input
/// has one consumer, no intermediate Result, and no operation that can change
/// the rows or their order apart from the selected Sort and Take.
pub fn ordered_source_steps(
  source : @acquisition.SourceAcquisition,
  prefix : Array[Int32],
) -> OrderedSourceSteps? {
  let pipeline = @acquisition.source_acquisition_pipeline(source)
  guard prefix.length() == @pipeline.step_count(pipeline) &&
    @pipeline.input_count(pipeline) == 1 else {
    return None
  }
  let mut sort = None
  let mut take = None
  let mut previous = @acquisition.source_acquisition_input(source)
  for position, index in prefix {
    guard index == position &&
      @pipeline.step_at(pipeline, index)
      is Some({ operation: @pipeline.Unary(operation), input: Some(input), .. }) &&
      input == previous else {
      return None
    }
    match @relation.operation(operation) {
      Select =>
        for field in 0..<@relation.projection_field_count(operation) {
          let projection = @relation.projection_field_at(operation, field).unwrap()
          guard projection.input == projection.output else { return None }
        }
      Sort if sort is None => {
        guard @pipeline.sort_order(pipeline, index) is Some(_) else {
          return None
        }
        sort = Some(index)
      }
      Take if sort is Some(_) && take is None => {
        guard @pipeline.take_order(pipeline, index) is Some(order) &&
          @pipeline.order_predecessor(order) == Some(previous) else {
          return None
        }
        take = Some(index)
      }
      _ => return None
    }
    previous = @pipeline.Step(index)
  }
  guard sort is Some(sort) &&
    take is Some(take) &&
    previous is @pipeline.Step(output) else {
    return None
  }
  Some({ sort, take, output, })
}

///|
fn ordered_target(
  source : @acquisition.SourceAcquisition,
  program : @context.ProgramSourceIdentity,
  sequence : @lower.PreparedSequence,
  take : @lower.PreparedKernel,
  max_work : Int32,
  exclusive : Bool,
) -> Result[OrderedTarget, CapturedSourceIssue] {
  let owner = @lower.sequence_owner(sequence)
  let pipeline = @acquisition.source_acquisition_pipeline(source)
  guard source_input_capture_preparation_matches(sequence, source, program) &&
    @acquisition.source_acquisition_input(source) is @pipeline.Input(input) &&
    physical_equal(owner, @lower.kernel_owner(take)) &&
    @lower.kernel_take(take) is Some((count, offset)) &&
    @acquisition.source_acquisition_unary_steps(source, max_work) is Ok(prefix) else {
    return Err(Unavailable)
  }
  let steps = match ordered_source_steps(source, prefix) {
    Some(steps) => steps
    None if !exclusive => {
      // The whole-read verifier can still supply the original unmodified input
      // independently of any later use of its direct Sort/Take.
      guard prefix.get(0) is Some(sort) &&
        prefix.get(1) is Some(take) &&
        @pipeline.sort_order(pipeline, sort) is Some(_) &&
        @pipeline.take_order(pipeline, take) is Some(order) &&
        @pipeline.order_predecessor(order) == Some(@pipeline.Step(sort)) else {
        return Err(Unavailable)
      }
      { sort, take, output: take, }
    }
    None => return Err(Unavailable)
  }
  let target = @pipeline.Step(steps.output)
  guard @lower.kernel_step(take) == steps.take &&
    @lower.preparation_output_target(@lower.bound_preparation(owner)) ==
    Some(target) else {
    return Err(Unavailable)
  }
  Ok({
    program,
    owner,
    input,
    target,
    sort_step: steps.sort,
    take_step: steps.take,
    count,
    offset,
  })
}

///|
fn ordered_source_count_matches(
  full : Int64,
  matching : Int64,
  count : Int64,
  offset : Int64,
  returned : Int64,
) -> Bool {
  // The first supported prefix has no Filter, so all admitted rows match.
  full >= 0L &&
  matching == full &&
  count > 0L &&
  offset >= 0L &&
  returned == Int64::min(count, matching - Int64::min(offset, matching))
}

///|
/// Receive only the exact retained output of this Take. In particular, an
/// empty slice with a nonempty, independently verified input is valid.
pub fn[Proof] capture_verified_ordered_source(
  port : OrderedSourceCapturePort[Proof],
  proof : Proof,
) -> Result[CapturedInputSource, CapturedSourceIssue] {
  guard (port.verify)(proof) is Some(receipt) &&
    receipt.wire_bytes >= 0 &&
    @execution.supplied_relation_read_available(receipt.input) &&
    @execution.supplied_relation_read_matches_input(
      receipt.input,
      port.checked.owner,
      port.checked.input,
    ) &&
    @execution.completed_output_matches_port(
      receipt.output,
      port.checked.owner,
      port.checked.target,
    ) &&
    ordered_source_count_matches(
      @execution.supplied_relation_read_row_count(receipt.input).to_int64(),
      receipt.matching_rows,
      port.checked.count,
      port.checked.offset,
      @execution.completed_row_count(receipt.output).to_int64(),
    ) else {
    return Err(Unavailable)
  }
  let live = fn() {
    match (port.verify)(proof) {
      Some(current) =>
        physical_equal(current.output, receipt.output) &&
        physical_equal(current.input, receipt.input) &&
        @execution.supplied_relation_read_available(current.input) &&
        current.matching_rows == receipt.matching_rows &&
        current.wire_bytes == receipt.wire_bytes &&
        @execution.completed_output_matches_port(
          current.output,
          port.checked.owner,
          port.checked.target,
        )
      None => false
    }
  }
  if !live() {
    return Err(Unavailable)
  }
  Ok({
    program: port.checked.program,
    owner: OrderedSourceCapture(
      port.checked.owner,
      WholeRead(receipt.input),
      port.pushdown,
    ),
    output: receipt.output,
    live,
    wire_bytes: receipt.wire_bytes,
    ordered_result: None,
  })
}

///|
/// Attach an admitted Take to its original whole input before handing the
/// capture to Compute. Ownership and cleanup stay with the installed reader.
pub fn retain_captured_ordered_source_result(
  input : CapturedInputSource,
  result : CapturedInputSource,
) -> Result[Unit, CapturedSourceIssue] {
  guard input.owner is InputCapture(original) &&
    input.ordered_result is None &&
    physical_equal(input.program, result.program) &&
    bind_captured_ordered_source_task(result, original.read) is Some(_) &&
    (input.live)() &&
    input.ordered_result is None else {
    return Err(Unavailable)
  }
  input.ordered_result = Some(result)
  Ok(())
}

///|
/// Read the Take associated with this original capture. None means that this
/// reader supplied only the ordinary whole input.
pub fn captured_source_ordered_result(
  source : CapturedInputSource,
) -> CapturedInputSource? {
  source.ordered_result
}

///|
/// Borrow the selected decision with the same custody as the original Take.
pub fn captured_ordered_source_pushdown(
  source : CapturedInputSource,
) -> CapturedSourcePushdown? {
  guard source.owner is OrderedSourceCapture(_, _, pushdown) && (source.live)() else {
    return None
  }
  pushdown
}

///|
/// Provide the completed Take to the existing retained-task path while its
/// original whole Source input is live. The ordered output alone cannot
/// replace that input or attest another read with equal rows.
pub fn bind_captured_ordered_source_task(
  source : CapturedInputSource,
  input : @execution.SuppliedRelationRead,
) -> @execution.CompletedOutput? {
  guard source.owner is OrderedSourceCapture(_, WholeRead(original), _) &&
    @execution.supplied_relation_read_same_binding(original, input) &&
    @execution.supplied_relation_read_available(input) &&
    (source.live)() else {
    return None
  }
  Some(
    @execution.restrict_completed_output(source.output, fn() {
      @execution.supplied_relation_read_available(input) && (source.live)()
    }),
  )
}
