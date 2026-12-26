///|
/// A connector declares the text it needs from the Project connection. The
/// Host validates that field and constructs the installed profile.
pub(all) struct ProjectHttpProfileParameter {
  field : String
  profile_key : String
  accepts : (String) -> Bool
}
