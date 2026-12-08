///|
/// Drive the Form or other declared preflight read for one CREATE member.
/// The Account decision belongs to the member's exact declaration and
/// dispatch. Each issued grant covers only its group of original rows.
pub async fn[Decision, Grant, Issue] read_effect_create_checks(
  kind : String,
  declared : Bool,
  managed : Bool,
  physical_available : Bool,
  stage : String,
  rows : Int32,
  grant_limit : Int32,
  authorize : async () -> Result[Decision, Issue] noraise,
  issue : async (Decision, Int32) -> Result[Grant, Issue] noraise,
  read : async (Grant, String?, Int32) -> Result[Unit, Issue] noraise,
  invalid_plan : () -> Issue,
) -> Result[Unit, Issue] {
  if kind != "create" || !declared {
    return Ok(())
  }
  let phase = if managed {
    if !physical_available {
      return Err(invalid_plan())
    }
    match stage {
      "capture" => Some("capture-check")
      "apply" => Some("apply-check")
      "resume" => Some("resume-check")
      _ => return Err(invalid_plan())
    }
  } else {
    None
  }
  if rows < 0 || grant_limit < 1 {
    return Err(invalid_plan())
  }
  let decision = match authorize() {
    Ok(decision) => decision
    Err(issue) => return Err(issue)
  }
  for first = 0; first < rows; {
    let uses = Int32::min(grant_limit, rows - first)
    let grant = match issue(decision, uses) {
      Ok(grant) => grant
      Err(issue) => return Err(issue)
    }
    for index in first..<(first + uses) {
      if read(grant, phase, index) is Err(issue) {
        return Err(issue)
      }
    }
    continue first + uses
  }
  Ok(())
}
