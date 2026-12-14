///|
pub fn valid_spreadsheet_id(id : String) -> Bool {
  !id.is_empty() &&
  id.length() <= 128 &&
  id
  .iter()
  .all(character => {
    (character >= 'A' && character <= 'Z') ||
    (character >= 'a' && character <= 'z') ||
    (character >= '0' && character <= '9') ||
    character == '_' ||
    character == '-'
  })
}
