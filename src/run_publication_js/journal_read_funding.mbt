///|
#external
pub type JsJournalReadFunding

///|
type JsJournalDecodeFunding = (String, Int32, Double, Double, Int32, Int32) -> Bool

///|
pub type JsJournalReserveDecode = (Bool, String, Int32, Int64, Int32, Int32) -> Bool

///|
extern "js" fn client_node_journal_funding_object(
  submission : JsJournalDecodeFunding,
  run : JsJournalDecodeFunding,
  construction : (Int64) -> Bool,
  nested : (Int32, Int32, Int32) -> Bool,
  body : (Int64) -> Bool,
) -> JsJournalReadFunding = "(submission, run, construction, nested, body) => ({submission, run, construction, nested, body})"

///|
extern "js" fn client_node_invalid_journal_read_word() -> Bool = "() => { throw new TypeError('InvalidJournalWord64'); }"

///|
pub fn journal_read_nonnegative_word64(low : Double, high : Double) -> Int64? {
  guard low >= 0.0 && low <= 4294967295.0 && high >= 0.0 && high <= 2147483647.0 else {
    return None
  }
  let low_word = low.to_uint()
  let high_word = high.to_uint()
  guard low_word.to_double() == low && high_word.to_double() == high else {
    return None
  }
  Some((high_word.to_int64() << 32) | low_word.to_int64())
}

///|
fn client_node_read_funding_decode(
  reserve : JsJournalReserveDecode,
  submission : Bool,
) -> JsJournalDecodeFunding {
  (phase, bytes, low, high, nodes, depth) => {
    guard journal_read_nonnegative_word64(low, high) is Some(retained) else {
      return client_node_invalid_journal_read_word()
    }
    reserve(submission, phase, bytes, retained, nodes, depth)
  }
}

///|
fn client_node_read_funding_bytes(
  reserve : (Double) -> Unit,
) -> (Int64) -> Bool {
  extent => {
    if extent > 2147483647L {
      return false
    }
    reserve(extent.to_double())
    true
  }
}

///|
pub fn bind_journal_read_funding_js(
  decode : JsJournalReserveDecode,
  reserve_construction : (Double) -> Unit,
  reserve_nested : (Int32, Int32, Int32) -> Bool,
  reserve_body : (Double) -> Unit,
) -> JsJournalReadFunding {
  client_node_journal_funding_object(
    client_node_read_funding_decode(decode, true),
    client_node_read_funding_decode(decode, false),
    client_node_read_funding_bytes(reserve_construction),
    reserve_nested,
    client_node_read_funding_bytes(reserve_body),
  )
}
