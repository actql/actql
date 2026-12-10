///|
pub fn valid_wait_condition_text(value : String) -> Bool {
  if value.length() == 0 || value.length() > 128 {
    return false
  }
  for index = 0; index < value.length(); index = index + 1 {
    let unit = value[index].to_int()
    if unit < 32 || unit == 127 {
      return false
    }
  }
  true
}

///|
pub fn valid_wait_revision(value : Double) -> Bool {
  value >= 0.0 && value <= 9007199254740991.0 && value.floor() == value
}
