///|
/// A connector observation for one exact Preview row. The Site remains
/// responsible for obtaining this value under current authority; constructing
/// this record does not turn an untrusted observation into evidence.
#derive(Eq, Debug)
pub(all) struct EffectTargetVersionObservation {
  row_preview_cid : String
  version_cid : String
}

///|
#derive(Eq, Debug)
pub(all) enum EffectPreviewTargetGuardIssue {
  InvalidLimits
  CapacityExceeded
  InvalidObservation(Int32)
  DuplicateObservation(Int32)
  MissingObservation(Int32, Int32)
  StalePreview(Int32, Int32)
  ForeignObservation
  ForeignRecoveryEvidence
}

///|
/// Compare every admitted version/content guard before the first mutation.
/// The caller must supply current, authorized connector observations keyed by
/// row Preview CID. A missing value is stale, not a waiver. This check is one
/// apply-admission obligation, not a complete EffectApplyPermit: source,
/// capability, authority, policy, and whole-set footprint admission remain.
pub fn check_effect_preview_target_guards(
  preview : @publication.EffectPreviewIdentity,
  observations : Array[EffectTargetVersionObservation],
  max_rows : Int32,
  max_work : Int32,
) -> Result[Unit, EffectPreviewTargetGuardIssue] {
  check_effect_preview_target_guards_selected(
    preview,
    observations,
    None,
    max_rows,
    max_work,
  )
}

///|
fn check_effect_preview_target_guards_selected(
  preview : @publication.EffectPreviewIdentity,
  observations : Array[EffectTargetVersionObservation],
  required_rows : Map[String, Bool]?,
  max_rows : Int32,
  max_work : Int32,
  selected_member? : Int32,
) -> Result[Unit, EffectPreviewTargetGuardIssue] {
  if max_rows < 0 || max_work < 0 {
    return Err(InvalidLimits)
  }
  if observations.length() > max_rows || observations.length() > max_work {
    return Err(CapacityExceeded)
  }
  let mut remaining = max_work - observations.length()
  let current : Map[String, String] = Map([])
  for index in 0..<observations.length() {
    let observed = observations[index]
    if !effect_cid_valid(observed.row_preview_cid) ||
      !effect_cid_valid(observed.version_cid) {
      return Err(InvalidObservation(index))
    }
    if current.contains(observed.row_preview_cid) {
      return Err(DuplicateObservation(index))
    }
    current[observed.row_preview_cid] = observed.version_cid
  }
  let mut total_rows = 0
  let mut known_observations = 0
  let (first_member, past_member) = match selected_member {
    Some(selected) => (selected, selected + 1)
    None => (0, @publication.effect_preview_member_count(preview))
  }
  for member_index in first_member..<past_member {
    let count = @publication.effect_preview_row_count(preview, member_index).unwrap()
    if count > max_rows - total_rows || count > remaining {
      return Err(CapacityExceeded)
    }
    total_rows += count
    remaining -= count
    for row_index in 0..<count {
      match
        @publication.effect_preview_row_guard_version_cid(
          preview, member_index, row_index,
        ) {
        Some(expected) => {
          let row = @publication.effect_preview_row_identity(
            preview, member_index, row_index,
          ).unwrap()
          if current.contains(row) {
            known_observations += 1
          }
          if required_rows is Some(required) && !required.contains(row) {
            continue
          }
          match current.get(row) {
            None => return Err(MissingObservation(member_index, row_index))
            Some(actual) =>
              if actual != expected {
                return Err(StalePreview(member_index, row_index))
              }
          }
        }
        None => ()
      }
    }
  }
  if observations.length() != known_observations {
    return Err(ForeignObservation)
  }
  Ok(())
}
