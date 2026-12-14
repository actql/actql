///|
pub fn rest_check_success_fields(
  root : @decode.ObjectView,
  ok : String,
  error : String,
) -> Result[Unit, RestPageIssue] {
  guard @decode.lookup(root, ok) is Some(success) else {
    return Err(InvalidResponse)
  }
  match (@decode.boolean(success), @decode.lookup(root, error)) {
    (Ok(true), None) => Ok(())
    (Ok(false), Some(error)) if @decode.text(error) is Ok(code) =>
      Err(ProviderError(code))
    _ => Err(InvalidResponse)
  }
}
