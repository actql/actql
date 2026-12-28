///|
/// DuckDB adapter types, not additions to the common Carrier or value contract.
#derive(Eq, Debug)
pub(all) enum PhysicalType {
  Boolean
  Varchar
  Integer(bits~ : Int32, signed~ : Bool)
  Float32
  Float64
  Decimal(precision~ : Int32, scale~ : Int32)
  Date
  TimestampTZ
  NaiveTimestamp
}

///|
struct ValueMapping {
  physical : PhysicalType
  contract : @contract.Contract
}

///|
#derive(Eq, Debug)
pub(all) enum ValueIssue {
  InputUnavailable
  InvalidLimits
  UnsupportedType
  TypeMismatch
  InvalidPhysicalValue
  LossyInteger
  LossyTimestamp
  ImplicitTimezone
  OutOfRange
  Signed64SumOutOfRange
  Decode(@decode.Issue)
  Admission(@admitted.Issue)
}

///|
/// Match types before reading data, including empty and all-NULL results.
/// Transport support is not evidence of native predicate support.
pub fn prepare_value_mapping(
  physical : PhysicalType,
  contract : @contract.Contract,
) -> Result[ValueMapping, ValueIssue] {
  match physical {
    NaiveTimestamp => return Err(ImplicitTimezone)
    Integer(bits~, ..) =>
      if ![8, 16, 32, 64, 128].contains(bits) {
        return Err(UnsupportedType)
      }
    Decimal(precision~, scale~) =>
      if precision < 1 || precision > 38 || scale < 0 || scale > precision {
        return Err(UnsupportedType)
      }
    _ => ()
  }
  let matches = match (physical, contract.shape) {
    (Boolean, @contract.Boolean)
    | (Varchar, @contract.Text(_))
    | (Integer(..), @contract.Number)
    | (Float32, @contract.Number)
    | (Float64, @contract.Number)
    | (Date, @contract.Date)
    | (TimestampTZ, @contract.Timestamp) => true
    (Decimal(precision~, scale~), @contract.Decimal(precision=p, scale=s)) =>
      precision == p && scale == s
    _ => false
  }
  if !matches {
    return Err(TypeMismatch)
  }
  Ok({ physical, contract, })
}
