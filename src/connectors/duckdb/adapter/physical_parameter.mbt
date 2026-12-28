///|
/// Exact scalar transport from an already admitted value. This handle carries
/// no source permission, acquisition evidence or successful Compute claim.
struct PhysicalParameter {
  id : String
  decimal : (Int32, Int32)?
  value : ParameterValue
}

///|
priv enum ParameterValue {
  Admitted(@admitted.Value)
  ScalarNumber(Double)
  ScalarBoolean(Bool)
  ScalarText(String)
  Null
}

///|
fn emit_parameter_wire_value(
  value : ParameterValue,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  match value {
    Admitted(value) => @admitted.emit_wire_value(value, writer)
    Null => @encode.null_value(writer)
    ScalarNumber(value) => @encode.number_value(writer, value)
    ScalarBoolean(value) => @encode.bool_value(writer, value)
    ScalarText(value) => @encode.string_value(writer, value)
  }
}

///|
/// Connector-owned physical projection of one already admitted parameter.
/// Environment adapters consume this value but do not reinterpret logical
/// ActQL values or repeat their admission rules.
#derive(Eq, Debug)
pub(all) enum PhysicalParameterBinding {
  BindNull
  BindBoolean(Bool)
  BindDouble(Double)
  BindText(String)
  BindDecimal(String, Int32, Int32)
  BindDate(Int32)
  BindTimestamp(Int64)
}

///|
/// Select an installed physical binding profile from the existing projection.
pub fn physical_parameter_type_id(parameter : PhysicalParameter) -> String {
  parameter.id
}

///|
fn parameter_type(
  contract : @contract.Contract,
) -> Result[(String, (Int32, Int32)?), ValueIssue] {
  match contract.shape {
    @contract.Boolean => Ok(("BOOLEAN", None))
    @contract.Text(_) => Ok(("VARCHAR", None))
    @contract.Number => Ok(("DOUBLE", None))
    @contract.Date => Ok(("DATE", None))
    @contract.Timestamp => Ok(("TIMESTAMP_TZ", None))
    @contract.Decimal(precision~, scale~) =>
      Ok(("DECIMAL", Some((precision, scale))))
    _ => Err(UnsupportedType)
  }
}

///|
// Fixed imports retain the exact integer as a Decimal coefficient. Keep the
// regular scalar parameter and output policy unchanged.
fn import_parameter_type(
  contract : @contract.Contract,
) -> Result[(String, (Int32, Int32)?), ValueIssue] {
  match contract.shape {
    @contract.Signed64 => Ok(("DECIMAL", Some((19, 0))))
    _ => parameter_type(contract)
  }
}

///|
pub fn prepare_physical_parameter(
  checked : @admitted.CheckedValue,
) -> Result[PhysicalParameter, ValueIssue] {
  let (id, decimal) = match parameter_type(checked.contract) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ id, decimal, value: Admitted(checked.value), })
}

///|
/// Physical row ordinal owned by the fixed import. It is not an ActQL value
/// and cannot be selected by an authored field reference.
pub fn prepare_physical_ordinal(
  row : Int32,
) -> Result[PhysicalParameter, ValueIssue] {
  if row < 0 {
    return Err(OutOfRange)
  }
  Ok({ id: "DOUBLE", decimal: None, value: ScalarNumber(row.to_double()), })
}

///|
/// Read one exact receiving cell from a bound immutable producer. This does not
/// repeat admission or grant receiving execution/guard credits. The caller must
/// account for import and transport independently of the producer's completion.
pub fn prepare_producer_parameter(
  input : @execution.ProducerRead,
  row : Int32,
  column : Int32,
) -> Result[PhysicalParameter, ValueIssue] {
  if !@execution.producer_read_available(input) {
    return Err(InputUnavailable)
  }
  guard @schema.field_at(@execution.producer_read_schema(input), column)
    is Some(field) else {
    return Err(OutOfRange)
  }
  guard @execution.producer_read_cell(input, row, column) is Some(cell) else {
    return Err(OutOfRange)
  }
  parameter_from_cell(field.contract, cell)
}

///|
fn parameter_from_cell(
  contract : @contract.Contract,
  cell : @execution.Value,
) -> Result[PhysicalParameter, ValueIssue] {
  let (id, decimal) = match import_parameter_type(contract) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let value = match cell {
    @execution.Null => Null
    @execution.Number(value) => ScalarNumber(value)
    @execution.Boolean(value) => ScalarBoolean(value)
    @execution.Text(value) => ScalarText(value)
    @execution.Captured(value) => Admitted(value)
  }
  Ok({ id, decimal, value, })
}

///|
fn fixed_digits(text : String, start : Int32, end : Int32) -> Int32 {
  let mut value = 0
  for i in start..<end {
    value = value * 10 + text[i].to_int() - 48
  }
  value
}

///|
// Only called for the immutable Gregorian text admitted by value_admission.
fn admitted_date_days(text : String) -> Int32 {
  let year = fixed_digits(text, 0, 4)
  let month = fixed_digits(text, 5, 7)
  let day = fixed_digits(text, 8, 10)
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let lengths = [
    31,
    if leap {
      29
    } else {
      28
    },
    31,
    30,
    31,
    30,
    31,
    31,
    30,
    31,
    30,
    31,
  ]
  let mut days = year_start(year) + day - 1
  for i in 0..<(month - 1) {
    days += lengths[i]
  }
  days
}

///|
fn admitted_timestamp_micros(text : String) -> Int64 {
  let days = admitted_date_days(text).to_int64()
  let within = fixed_digits(text, 11, 13) * 3600000 +
    fixed_digits(text, 14, 16) * 60000 +
    fixed_digits(text, 17, 19) * 1000 +
    fixed_digits(text, 20, 23)
  (days * 86400000L + within.to_int64()) * 1000L
}

///|
fn double_bits_text(number : Double) -> String {
  let bits = number.reinterpret_as_uint64()
  let digits = "0123456789abcdef"
  let builder = StringBuilder()
  for i in 0..<16 {
    let digit = ((bits >> ((15 - i) * 4)) & 15UL).to_int()
    builder.write_char(digits[digit].to_int().unsafe_to_char())
  }
  builder.to_string()
}

///|
pub fn physical_parameter_binding(
  parameter : PhysicalParameter,
) -> Result[PhysicalParameterBinding, ValueIssue] {
  match parameter.value {
    Null => Ok(BindNull)
    ScalarNumber(value) => Ok(BindDouble(value))
    ScalarBoolean(value) => Ok(BindBoolean(value))
    ScalarText(value) => Ok(BindText(value))
    Admitted(value) =>
      match value {
        @admitted.Null => Ok(BindNull)
        @admitted.Boolean(value) => Ok(BindBoolean(value))
        @admitted.Text(value) => Ok(BindText(value))
        @admitted.Number(value) => Ok(BindDouble(value))
        @admitted.Signed64(value) => Ok(BindDecimal(value.to_string(), 19, 0))
        @admitted.Decimal(value) => {
          let (precision, scale) = parameter.decimal.unwrap()
          Ok(BindDecimal(value.coefficient, precision, scale))
        }
        @admitted.Date(value) => Ok(BindDate(admitted_date_days(value)))
        @admitted.Timestamp(value) =>
          Ok(BindTimestamp(admitted_timestamp_micros(value)))
        _ => Err(UnsupportedType)
      }
  }
}

///|
/// Emit one prepared parameter in the shared physical adapter format. The caller's
/// bounded writer counts transport construction; it is not a logical-work credit.
pub fn emit_physical_parameter(
  parameter : PhysicalParameter,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(output)
  @encode.key(output, "type")
  @encode.begin_object(output)
  @encode.key(output, "id")
  @encode.string_value(output, parameter.id)
  if parameter.decimal is Some((precision, scale)) {
    @encode.key(output, "precision")
    @encode.number_value(output, precision.to_double())
    @encode.key(output, "scale")
    @encode.number_value(output, scale.to_double())
  }
  @encode.end_object(output)
  @encode.key(output, "value")
  let binding = match physical_parameter_binding(parameter) {
    Ok(value) => value
    Err(_) => raise @encode.InvalidStructure
  }
  match binding {
    BindNull => @encode.null_value(output)
    BindBoolean(value) => @encode.bool_value(output, value)
    BindDouble(value) => @encode.string_value(output, double_bits_text(value))
    BindText(value) => @encode.string_value(output, value)
    BindDecimal(value, _, _) => @encode.string_value(output, value)
    BindDate(value) => @encode.string_value(output, value.to_string())
    BindTimestamp(value) => @encode.string_value(output, value.to_string())
  }
  @encode.end_object(output)
}
