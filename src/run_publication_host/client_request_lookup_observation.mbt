///|
pub fn client_request_lookup_label_valid(value : String) -> Bool {
  value.length() > 0 &&
  value.length() <= 256 &&
  value.iter().all(character => character >= '\u{20}' && character != '\u{7f}')
}
