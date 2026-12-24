///|
/// Shared logical checks, independent of the algorithm that produces pairs.
/// Both Local execution and native preflight use this exact failure ordering.
fn[L : IndexedRows, R : IndexedRows] validate_join_obligations(
  profile : @lower.PreparedInnerJoin,
  left : L,
  right : R,
  keys : Array[(Int32, Int32)],
  orders : Array[Array[ColumnOrder]],
  control : ControlBudget,
  workspace : RowWorkspace,
) -> Result[Unit, RowIssue] {
  let assertion = @lower.inner_join_assertion(profile)
  let fail_null = @lower.inner_join_fails_null(profile)
  if validate_join_index_input(left, keys, true, fail_null, control) is Err(e) {
    return Err(join_index_failure(e))
  }
  if assertion is Some(OneToOne | OneToMany) &&
    validate_join_unique_indices(left, orders[0], true, control, workspace)
    is Err(e) {
    return Err(join_index_failure(e))
  }
  if validate_join_index_input(right, keys, false, fail_null, control) is Err(e) {
    return Err(join_index_failure(e))
  }
  if assertion is Some(OneToOne | ManyToOne) &&
    validate_join_unique_indices(right, orders[1], false, control, workspace)
    is Err(e) {
    return Err(join_index_failure(e))
  }
  Ok(())
}

///|
pub(all) struct FixedJoinValidationLimits {
  max_rows : Int32
  max_work : Int32
  max_entries : Int32
}

///|
/// Preflight evidence for exact immutable fixed inputs, not a Compute result or
/// proof of output guards. It retains liveness until execution has completed.
struct FixedJoinValidation {
  owner : @lower.BoundPrepared
  profile : @lower.PreparedInnerJoin
  inputs : Array[FixedRelationRead]
  work : Int32
  peak : Int32
}

///|
priv struct FixedJoinValidationLayout {
  left : Int32
  right : Int32
  keys : Array[(Int32, Int32)]
  orders : Array[Array[ColumnOrder]]
  control : ControlBudget
  workspace : RowWorkspace
}

///|
fn prepare_fixed_join_validation_layout(
  owner : @lower.BoundPrepared,
  profile : @lower.PreparedInnerJoin,
  inputs : Array[FixedRelationRead],
  limits : FixedJoinValidationLimits,
) -> Result[FixedJoinValidationLayout, RowIssue] {
  if limits.max_rows < 0 || limits.max_work < 0 || limits.max_entries < 0 {
    return Err(InvalidRowLimits)
  }
  let prepared = @lower.bound_preparation(owner)
  let count = @lower.preparation_input_count(prepared)
  if count < 1 ||
    count > 2 ||
    inputs.length() != count ||
    @lower.node_count(prepared) != 1 {
    return Err(InputMismatch)
  }
  let step = @lower.node_at(prepared, 0).unwrap()
  guard @lower.inner_join_matches_node(profile, step) &&
    @lower.node_input_target(step, 0) is Some(@pipeline.Input(li)) &&
    @lower.node_input_target(step, 1) is Some(@pipeline.Input(ri)) else {
    return Err(OwnerMismatch)
  }
  let control = ControlBudget::{ remaining: limits.max_work, max_frames: 0, }
  let workspace = row_workspace(limits.max_entries)
  if !reserve_slots(workspace, count + 2) || !spend_control(control, count) {
    return Err(RowLimit)
  }
  for port in 0..<count {
    let input = inputs[port]
    if !physical_equal(fixed_relation_read_receiver(input), owner) {
      return Err(OwnerMismatch)
    }
    if !fixed_relation_read_matches_input(input, owner, port) {
      return Err(InputMismatch)
    }
    if fixed_relation_read_row_count(input) > limits.max_rows {
      return Err(RowLimit)
    }
  }
  let resolve = fn(
    input : FixedRelationRead,
    field : @schema.FieldName,
  ) -> Int32? {
    let schema = fixed_relation_read_schema(input)
    let name = @schema.reference_name(field)
    for column in 0..<@schema.field_count(schema) {
      let candidate = @schema.field_at(schema, column).unwrap().name
      if !spend_control(control, 1) ||
        !spend_control_text(control, name) ||
        !spend_control_text(control, @schema.reference_name(candidate)) {
        return None
      }
      if candidate == field {
        return Some(column)
      }
    }
    None
  }
  let keys = []
  let orders : Array[Array[ColumnOrder]] = [[], []]
  for index in 0..<@lower.inner_join_key_count(profile) {
    if !reserve_slots(workspace, 4) || !spend_control(control, 1) {
      return Err(RowLimit)
    }
    let (lf, rf) = @lower.inner_join_key_at(profile, index).unwrap()
    guard resolve(inputs[li], lf) is Some(lc) &&
      resolve(inputs[ri], rf) is Some(rc) else {
      return Err(RowLimit)
    }
    keys.push((lc, rc))
    orders[0].push({ column: lc, descending: false, nulls_first: true, })
    orders[1].push({ column: rc, descending: false, nulls_first: true, })
  }
  Ok({ left: li, right: ri, keys, orders, control, workspace, })
}

///|
pub fn validate_fixed_join_inputs(
  owner : @lower.BoundPrepared,
  profile : @lower.PreparedInnerJoin,
  inputs : Array[ProducerRead],
  limits : FixedJoinValidationLimits,
) -> Result[FixedJoinValidation, RowIssue] {
  validate_fixed_relation_join_inputs(
    owner,
    profile,
    inputs.map(fixed_completed_relation_read),
    limits,
  )
}

///|
pub fn validate_fixed_relation_join_inputs(
  owner : @lower.BoundPrepared,
  profile : @lower.PreparedInnerJoin,
  inputs : Array[FixedRelationRead],
  limits : FixedJoinValidationLimits,
) -> Result[FixedJoinValidation, RowIssue] {
  let layout = match
    prepare_fixed_join_validation_layout(owner, profile, inputs, limits) {
    Ok(layout) => layout
    Err(issue) => return Err(issue)
  }
  let li = layout.left
  let ri = layout.right
  let keys = layout.keys
  let orders = layout.orders
  let control = layout.control
  let workspace = layout.workspace
  if !fixed_relation_read_has_cell_access(inputs[li]) ||
    !fixed_relation_read_has_cell_access(inputs[ri]) {
    // With no null-failure or uniqueness assertion, this preflight only checks
    // row shape. A genuinely admitted retained receipt already fixes that
    // shape; demanding cell access would force an unnecessary full copy.
    // Content integrity, import, demand and output guards remain separate and
    // mandatory before execution/completion. Value-sensitive join obligations
    // still require their existing validator and are not discharged here.
    if @lower.inner_join_fails_null(profile) ||
      @lower.inner_join_assertion(profile) is Some(_) {
      return Err(InputMismatch)
    }
    for input in [inputs[li], inputs[ri]] {
      if input is CompletedRelation(read) &&
        read.bound.output.table is None &&
        read.bound.output.representation is None {
        return Err(InputMismatch)
      }
      for row in 0..<fixed_relation_read_row_count(input) {
        if !spend_control(control, 1) {
          return Err(RowLimit)
        }
        if fixed_relation_read_has_cell_access(input) &&
          IndexedRows::row_width(input, row) != IndexedRows::column_count(input) {
          return Err(InvalidRows)
        }
      }
    }
    return Ok({
      owner,
      profile,
      inputs: inputs.copy(),
      work: limits.max_work - control.remaining,
      peak: workspace.peak,
    })
  }
  match
    validate_join_obligations(
      profile,
      inputs[li],
      inputs[ri],
      keys,
      orders,
      control,
      workspace,
    ) {
    Err(issue) => Err(issue)
    Ok(_) =>
      Ok({
        owner,
        profile,
        inputs: inputs.copy(),
        work: limits.max_work - control.remaining,
        peak: workspace.peak,
      })
  }
}

///|
pub fn fixed_join_validation_matches(
  validation : FixedJoinValidation,
  owner : @lower.BoundPrepared,
  profile : @lower.PreparedInnerJoin,
  inputs : Array[ProducerRead],
) -> Bool {
  fixed_relation_join_validation_matches(
    validation,
    owner,
    profile,
    inputs.map(fixed_completed_relation_read),
  )
}

///|
pub fn fixed_relation_join_validation_matches(
  validation : FixedJoinValidation,
  owner : @lower.BoundPrepared,
  profile : @lower.PreparedInnerJoin,
  inputs : Array[FixedRelationRead],
) -> Bool {
  if !physical_equal(owner, validation.owner) ||
    !physical_equal(profile, validation.profile) ||
    inputs.length() != validation.inputs.length() {
    return false
  }
  for port in 0..<inputs.length() {
    if !fixed_relation_read_exact(inputs[port], validation.inputs[port]) ||
      !fixed_relation_read_available(inputs[port]) {
      return false
    }
  }
  true
}

///|
/// Physical preflight work and peak scratch slots; not a language budget credit.
pub fn fixed_join_validation_usage(
  validation : FixedJoinValidation,
) -> (Int32, Int32) {
  (validation.work, validation.peak)
}
