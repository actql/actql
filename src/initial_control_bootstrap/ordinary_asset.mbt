///|
let ordinary_asset_file_bytes : Double = 8.0 * 1024.0 * 1024.0

///|
struct OrdinaryAssetBudget {
  mut text_code_units : Double
}

///|
pub fn create_ordinary_asset_budget() -> OrdinaryAssetBudget {
  { text_code_units: 0.0, }
}

///|
pub fn admit_ordinary_asset_entry(retained_entries : Double) -> Bool {
  retained_entries < 64.0
}

///|
pub fn read_ordinary_asset(
  regular_file : Bool,
  observed_size : Double,
  read_once : (Double) -> Double,
  retain_prefix : (Double) -> Unit,
) -> Double {
  guard regular_file && observed_size <= ordinary_asset_file_bytes else {
    return -1.0
  }
  let mut bytes = 0.0
  while true {
    // Keep the one-byte lookahead at the exact limit, so a growing file is
    // rejected before retaining any bytes beyond the existing allowance.
    let remaining = ordinary_asset_file_bytes - bytes + 1.0
    let requested = if remaining < 65536.0 { remaining } else { 65536.0 }
    let count = read_once(requested)
    if count == 0.0 {
      return bytes
    }
    bytes += count
    guard bytes <= ordinary_asset_file_bytes else { return -1.0 }
    retain_prefix(count)
  }
  bytes
}

///|
pub fn OrdinaryAssetBudget::retain_text(
  self : OrdinaryAssetBudget,
  text_code_units : Double,
) -> Bool {
  guard text_code_units <= 32.0 * 1024.0 * 1024.0 - self.text_code_units else {
    return false
  }
  self.text_code_units += text_code_units
  true
}
