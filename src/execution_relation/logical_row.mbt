///|
fn emit_runtime_value(
  value : Value,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Null => @encode.null_value(writer)
    Number(n) => @encode.number_value(writer, n)
    Boolean(b) => @encode.bool_value(writer, b)
    Text(s) => @encode.string_value(writer, s)
    Captured(v) => @admitted.emit_wire_value(v, writer)
  }
}

///|
/// Measure a complete retained row, including its object and field names.
/// Names are already validated unique by the row layout, never reinterpreted.
fn[T : RowValues] charge_logical_row(
  b : LogicalBudget,
  names : Array[String],
  row : T,
) -> Result[LogicalValueMeasure, LogicalBudgetIssue] {
  if b.failed {
    return Err(FailedLogicalBudget)
  }
  if names.length() != row.value_count() || b.host_depth < 1 || b.host_nodes < 1 {
    b.failed = true
    return Err(ValueMeasure(HostMeasureLimit))
  }
  let mut remaining = b.limits.max_work - b.work
  if remaining == 0L {
    b.failed = true
    return Err(WorkLimit)
  }
  remaining -= 1L
  let mut storage_bytes = estimated_row_storage_bytes(names.length())
  let cap = Int64::min(b.limits.max_value_bytes, b.host_bytes.to_int64()).to_int()
  let bytes = try {
    let writer = @encode.measuring_writer(cap, b.host_nodes, b.host_depth)
    @encode.begin_object(writer)
    for i = 0; i < names.length(); i = i + 1 {
      // Omission is not a NULL value. Physical presence slots are charged by
      // the row owner; logical wire retention includes only present keys.
      if !row.value_present(i) {
        continue
      }
      if i >= b.host_nodes - 1 {
        b.failed = true
        return Err(ValueMeasure(HostMeasureLimit))
      }
      let key_cap = Int64::min(remaining, 2147483647L).to_int()
      let key_bytes = match @scalar.admit_utf8_length(names[i], key_cap) {
        Ok(n) => n
        Err(_) => {
          b.failed = true
          return Err(WorkLimit)
        }
      }
      remaining -= key_bytes.to_int64()
      let m = match
        measure_logical_value(
          row.value_at(i),
          remaining,
          cap,
          b.host_nodes - 1,
          b.host_depth - 1,
        ) {
        Ok(m) => m
        Err(e) => {
          b.failed = true
          return Err(ValueMeasure(e))
        }
      }
      remaining -= m.weight
      storage_bytes += m.storage_bytes
      @encode.key(writer, names[i])
      emit_runtime_value(row.value_at(i), writer)
    }
    @encode.end_object(writer)
    @encode.finish_measurement(writer)
  } catch {
    _ => {
      b.failed = true
      return Err(ValueMeasure(WireMeasureFailure))
    }
  }
  let weight = b.limits.max_work - b.work - remaining
  b.work += weight
  Ok({ wire_bytes: bytes, weight, storage_bytes, })
}

///|
fn[T : RowValues] retain_logical_row(
  b : LogicalBudget,
  names : Array[String],
  row : T,
) -> Result[LogicalRoot, LogicalBudgetIssue] {
  let m = match charge_logical_row(b, names, row) {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  reserve_logical_root(
    b,
    m.wire_bytes.to_int64(),
    None,
    estimated_storage=Some(m.storage_bytes),
  )
}

///|
/// The bounded reader borrows immutable cells from its still-retained input;
/// this root constructs no row body or canonical wire. Preserve the complete
/// logical occurrence/work/live-byte debit. Its registry slot is separately
/// funded by that same reader's workspace before either root array grows.
fn retain_bounded_input_logical_row(
  b : LogicalBudget,
  names : Array[String],
  row : BoundedBindingRow,
) -> Result[LogicalRoot, LogicalBudgetIssue] {
  let measured = match charge_logical_row(b, names, row) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  reserve_borrowed_input_logical_bytes(b, measured.wire_bytes.to_int64())
}

///|
fn reserve_borrowed_input_logical_bytes(
  budget : LogicalBudget,
  bytes : Int64,
) -> Result[LogicalRoot, LogicalBudgetIssue] {
  reserve_logical_root(budget, bytes, None, workspace_bytes=Some(0L))
}

///|
// The bounded builder has already reserved this exact pending row's complete
// DATA before root transfer or storage construction. Keep its semantic debit;
// a logical receipt constructs no second row body. Foreign/unfunded budgets
// retain the existing generic recipe rather than supplying a reuse proof.
fn[T : RowValues] retain_funded_output_logical_row(
  budget : LogicalBudget,
  names : Array[String],
  row : T,
  output : ValueBudget,
  usage : ValueUsage,
  sizing~ : ValueBudget? = None,
) -> Result[LogicalRoot, LogicalBudgetIssue] {
  let measured = match charge_logical_row(budget, names, row) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let workspace_bytes = if budget.growth is Some(original) &&
    output.retention is Some(funded) &&
    physical_equal(original, funded) &&
    funded.retained_outputs is Some(_) &&
    measured_output_retention_bytes(
      sizing.unwrap_or(output),
      usage.nodes,
      usage.text_bytes,
    )
    is Some(required) &&
    required <= output.retention_funded {
    Some(0L)
  } else {
    None
  }
  reserve_logical_root(
    budget,
    measured.wire_bytes.to_int64(),
    None,
    workspace_bytes~,
  )
}
