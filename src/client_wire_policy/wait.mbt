///|
pub fn valid_wait_condition_text(value : String) -> Bool {
  request_text(value, maximum=128)
}

///|
pub fn valid_wait_revision(value : Double) -> Bool {
  value >= 0.0 && value <= 9007199254740991.0 && value.floor() == value
}
