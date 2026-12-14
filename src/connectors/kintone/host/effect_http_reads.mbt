///|
pub(all) struct EffectHttpReadPorts[Form, Target, Issue] {
  before : async (Int32) -> Result[Form, Issue]
  target : async (Int32) -> Result[Target, Issue]
  after : async (Int32, Form) -> Result[Unit, Issue]
}

///|
/// Retain each row's original Form recheck through the Target response.
/// A Target is published only after the trailing Form check succeeds.
pub async fn[Form, Target, Issue] observe_effect_http_targets(
  rows : Int32,
  ports : EffectHttpReadPorts[Form, Target, Issue],
) -> Result[Array[Target], Issue] {
  let observed = []
  match
    @io.drive_http_pages(
      index => Ok(if index < rows { Some(index) } else { None }),
      async fn(index, _) {
        let form = match (ports.before)(index) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let target = match (ports.target)(index) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        (ports.after)(index, form).map(_ => observed.push(target))
      },
    ) {
    Ok(_) => Ok(observed)
    Err(issue) => Err(issue)
  }
}
