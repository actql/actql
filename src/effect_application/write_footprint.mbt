///|
#derive(Eq, Debug)
pub(all) enum EffectFootprintKind {
  ExactTargets
  Collection
  Opaque
}

///|
pub(all) struct EffectMemberFootprint {
  effect_id : String
  kind : EffectFootprintKind
  provider_namespace : String
  provider_boundary_cid : String
  resource_identity_scheme_cid : String
  resource_kind : String
  provider_object_identity_cids : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum EffectFootprintIssue {
  InvalidLimits
  InvalidMember
  InvalidFootprint
  CapacityExceeded
  UnprovenIndependence
  OverlappingTarget
}

///|
/// Check every member's footprint as one set before any mutation. This is
/// neither Preview admission nor authorization. A single opaque or collection
/// footprint is valid, but coexistence within one provider boundary requires
/// separate admitted independence evidence not represented here.
pub fn check_effect_set_footprint_conflicts(
  members : Array[EffectMemberFootprint],
  max_members : Int32,
  max_targets : Int32,
  max_work : Int32,
) -> Result[Unit, EffectFootprintIssue] {
  check_effect_footprint_work(members, max_members, max_targets, max_work).map(_ => {
    ()
  })
}

///|
fn check_effect_footprint_work(
  members : Array[EffectMemberFootprint],
  max_members : Int32,
  max_targets : Int32,
  max_work : Int32,
) -> Result[Int32, EffectFootprintIssue] {
  if max_members < 1 ||
    max_members > 1000 ||
    max_targets < 0 ||
    max_work < 1 ||
    max_work > 100000000 ||
    members.is_empty() ||
    members.length() > max_members {
    return Err(InvalidLimits)
  }
  // Keep the original member and target charges. Each charge now covers its
  // index operations, so even the smallest valid inputs keep their budget.
  let mut remaining = max_work
  let effect_ids : Map[String, Int32] = Map([])
  let boundaries : Map[String, Int32] = Map([])
  // The first index identifies a cross-member overlap. The last index
  // distinguishes a duplicate in the current member from an earlier owner.
  let owners : Map[(String, String, String, String), (Int32, Int32)] = Map([])
  let mut targets = 0
  for index, current in members {
    guard remaining > 0 else { return Err(CapacityExceeded) }
    remaining -= 1
    if !canonical_bounded_text(current.effect_id, 4096) {
      return Err(InvalidMember)
    }
    if !canonical_bounded_text(current.provider_namespace, 4096) ||
      !canonical_bounded_text(current.resource_kind, 4096) ||
      !effect_cid_valid(current.provider_boundary_cid) ||
      !effect_cid_valid(current.resource_identity_scheme_cid) {
      return Err(InvalidFootprint)
    }
    if current.provider_object_identity_cids.length() > max_targets - targets {
      return Err(CapacityExceeded)
    }
    targets += current.provider_object_identity_cids.length()
    let mut first_overlap = None
    for target in current.provider_object_identity_cids {
      guard remaining > 0 else { return Err(CapacityExceeded) }
      remaining -= 1
      if !effect_cid_valid(target) {
        return Err(InvalidFootprint)
      }
      let key = (
        current.provider_boundary_cid,
        current.provider_namespace,
        current.resource_identity_scheme_cid,
        target,
      )
      let first_owner = match owners.get(key) {
        Some((_, last)) if last == index => return Err(OverlappingTarget)
        Some((first, _)) => {
          first_overlap = Some(
            first_overlap.map_or(first, earlier => Int32::min(earlier, first)),
          )
          first
        }
        None => index
      }
      owners[key] = (first_owner, index)
    }
    // All accepted members in a shared boundary agree with its first member.
    // Only that member can be the earliest independence failure.
    let first_boundary = boundaries.get(current.provider_boundary_cid)
    let conflict = match first_boundary {
      Some(first) => {
        let prior = members[first]
        if prior.provider_namespace != current.provider_namespace ||
          prior.resource_identity_scheme_cid !=
          current.resource_identity_scheme_cid ||
          prior.kind != ExactTargets ||
          current.kind != ExactTargets {
          Some((first, UnprovenIndependence))
        } else {
          first_overlap.map(first => (first, OverlappingTarget))
        }
      }
      None => None
    }
    let duplicate_id = effect_ids.get(current.effect_id)
    // The old traversal reported the first offending prior member. A reused
    // effect ID wins over a footprint conflict with that same member.
    if conflict is Some((first, issue)) &&
      duplicate_id.map_or(true, earlier => first < earlier) {
      return Err(issue)
    }
    if duplicate_id is Some(_) {
      return Err(InvalidMember)
    }
    effect_ids[current.effect_id] = index
    if first_boundary is None {
      boundaries[current.provider_boundary_cid] = index
    }
  }
  Ok(max_work - remaining)
}

///|
pub fn check_effect_set_footprint_conflicts_from_codes(
  effect_ids : Array[String],
  kinds : Array[Int32],
  namespaces : Array[String],
  boundary_cids : Array[String],
  scheme_cids : Array[String],
  resource_kinds : Array[String],
  target_cids : Array[Array[String]],
  max_members : Int32,
  max_targets : Int32,
  max_work : Int32,
) -> Result[Unit, EffectFootprintIssue] {
  let length = effect_ids.length()
  if kinds.length() != length ||
    namespaces.length() != length ||
    boundary_cids.length() != length ||
    scheme_cids.length() != length ||
    resource_kinds.length() != length ||
    target_cids.length() != length ||
    length > max_members {
    return Err(InvalidLimits)
  }
  let members : Array[EffectMemberFootprint] = []
  for index in 0..<length {
    let kind = match kinds[index] {
      0 => ExactTargets
      1 => Collection
      2 => Opaque
      _ => return Err(InvalidFootprint)
    }
    members.push({
      effect_id: effect_ids[index],
      kind,
      provider_namespace: namespaces[index],
      provider_boundary_cid: boundary_cids[index],
      resource_identity_scheme_cid: scheme_cids[index],
      resource_kind: resource_kinds[index],
      provider_object_identity_cids: target_cids[index],
    })
  }
  check_effect_set_footprint_conflicts(
    members, max_members, max_targets, max_work,
  )
}
