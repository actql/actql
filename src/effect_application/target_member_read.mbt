///|
/// Select one Effect member, then admit its read before it can enter any row.
/// The admission port can await its original decision on asynchronous Hosts.
/// The caller may advance to the next member after this member's work returns.
pub fn[Member, Decision, Work] read_effect_target_member(
  index : Int32,
  authorize : (Member, (Decision) -> Work raise?) -> Work raise?,
  select : (Int32) -> Member raise?,
  observe : (Member, Decision) -> Work raise?,
) -> Work raise? {
  let selected = select(index)
  authorize(selected, decision => observe(selected, decision))
}
