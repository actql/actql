///|
/// Adopted AoA law manifests only, not complete profile or Unit dependencies.
#derive(Eq, Debug)
pub(all) enum AdoptedOperationLaw {
  RelaScalar
  RelaPrimitive
  SgaStructural
  SgaIdentity
  GraphLaw
  VecaNumeric
}

///|
/// Reuse the checked operation profile classification. ActQL-owned rules,
/// selected profile data, expression laws, and shared identity rules are separate.
pub fn operation_profile_adopted_law_count(profile : OperationProfile) -> Int32 {
  match profile {
    RelA | SGA => 2
    VecA | GraphProfile => 1
    TEA | CalendarProfile | TextRankProfile => 0
  }
}

///|
pub fn operation_profile_adopted_law_at(
  profile : OperationProfile,
  index : Int32,
) -> AdoptedOperationLaw? {
  match profile {
    RelA =>
      match index {
        0 => Some(RelaScalar)
        1 => Some(RelaPrimitive)
        _ => None
      }
    SGA =>
      match index {
        0 => Some(SgaStructural)
        1 => Some(SgaIdentity)
        _ => None
      }
    VecA => if index == 0 { Some(VecaNumeric) } else { None }
    GraphProfile => if index == 0 { Some(GraphLaw) } else { None }
    TEA | CalendarProfile | TextRankProfile => None
  }
}
