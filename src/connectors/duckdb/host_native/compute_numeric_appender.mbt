///|
/// Use column batches for DOUBLE inputs, including nullable columns.
/// Other column types and inputs with a physical ordinal use typed INSERT.
fn numeric_compute_import_stride(
  database : @native_duckdb.Database,
  plan : NativeComputeImportPlan,
) -> Int32 {
  if plan.rows == 0 ||
    plan.columns != @duckdb.fixed_import_logical_column_count(plan.imported) {
    return 0
  }
  let schema = @execution.fixed_relation_read_schema(
    @duckdb.fixed_import_input(plan.imported),
  )
  for column in 0..<plan.columns {
    guard @schema.field_at(schema, column) is Some(field) &&
      field.contract.shape is @contract.Number else {
      return 0
    }
  }
  let capacity = database.numeric_vector_size()
  let stride = numeric_compute_batch_stride(
    plan.rows,
    plan.max_batch_rows,
    capacity,
  )
  if stride <= 0 || plan.columns > 2147483647 / stride {
    return 0
  }
  // Both copies of the column batch, their validity bits and the fixed writer
  // controls fit within the already quoted statement scratch. The Appender
  // does not hold an executing or bound INSERT alongside these buffers.
  let bytes_per_column = (capacity.to_int64() + stride.to_int64()) * 9L + 1024L
  let available = plan.unused_statement_bytes - 16384L
  if available < 0L || plan.columns.to_int64() > available / bytes_per_column {
    0
  } else {
    stride
  }
}

///|
fn numeric_compute_batch_stride(
  rows : Int32,
  max_batch_rows : Int32,
  vector_rows : Int32,
) -> Int32 {
  Int32::min(Int32::min(1024, max_batch_rows), Int32::min(rows, vector_rows))
}

///|
priv struct NumericComputeBatch {
  appender : @native_duckdb.NumericAppender
  columns : Int32
  stride : Int32
  mask_stride : Int32
  values : FixedArray[Double]
  valid : FixedArray[UInt64]
  mut rows : Int32
}

///|
fn with_numeric_compute_batch(
  database : @native_duckdb.Database,
  table : String,
  columns : Int32,
  stride : Int32,
  body : (NumericComputeBatch) -> Result[Unit, NativeComputeExecutionIssue],
) -> Result[Unit, NativeComputeExecutionIssue] {
  let appender = match database.open_numeric_appender(table, columns) {
    Ok(value) => value
    Err(issue) => return Err(Runtime(issue))
  }
  let mask_stride = (stride + 63) / 64
  let batch = {
    appender,
    columns,
    stride,
    mask_stride,
    values: FixedArray::make(stride * columns, 0.0),
    valid: FixedArray::make(mask_stride * columns, 18446744073709551615UL),
    rows: 0,
  }
  let result = match body(batch) {
    Ok(_) => batch.flush()
    Err(issue) => Err(issue)
  }
  let closed = appender.close()
  match result {
    Err(issue) => Err(issue)
    Ok(_) => closed.map_err(issue => Runtime(issue))
  }
}

///|
fn NumericComputeBatch::flush(
  self : NumericComputeBatch,
) -> Result[Unit, NativeComputeExecutionIssue] {
  if self.rows == 0 {
    return Ok(())
  }
  match
    self.appender.append_columns(
      self.values,
      self.valid,
      self.stride,
      self.rows,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Runtime(issue))
  }
  for i in 0..<self.valid.length() {
    self.valid[i] = 18446744073709551615UL
  }
  self.rows = 0
  Ok(())
}

///|
fn NumericComputeBatch::append(
  self : NumericComputeBatch,
  read : (Int32) -> Result[
    @duckdb.PhysicalParameter,
    NativeComputeExecutionIssue,
  ],
) -> Result[Unit, NativeComputeExecutionIssue] {
  for column in 0..<self.columns {
    let parameter = match read(column) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match @duckdb.physical_parameter_binding(parameter) {
      Ok(BindDouble(value)) =>
        self.values[column * self.stride + self.rows] = value
      Ok(BindNull) => {
        let word = column * self.mask_stride + self.rows / 64
        self.valid[word] = self.valid[word] & (1UL << (self.rows % 64)).lnot()
      }
      Ok(_) =>
        return Err(
          Parameter(NativeParameterBindingIssue::Parameter(UnsupportedType)),
        )
      Err(issue) =>
        return Err(Parameter(NativeParameterBindingIssue::Parameter(issue)))
    }
  }
  self.rows += 1
  if self.rows == self.stride {
    self.flush()
  } else {
    Ok(())
  }
}
