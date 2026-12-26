///|
#derive(Eq, Debug)
pub(all) enum EffectItemProgress {
  ItemUnattempted
  ItemSending
  ItemApplied
  ItemAccepted
  ItemFailed
  ItemUnknown
}

///|
#derive(Eq, Debug)
pub(all) enum EffectItemFailurePolicy {
  HaltMember
  ContinueMember
}

///|
pub(all) struct EffectMemberProgress {
  effect_id : String
  policy : EffectItemFailurePolicy
  rows : Array[EffectItemProgress]
}

///|
#derive(Eq, Debug)
pub(all) enum EffectSetOutcome {
  SetRunning
  SetSucceeded
  SetFailed
  SetNeedsReconciliation
}

///|
#derive(Eq, Debug)
pub(all) enum EffectSetProgressIssue {
  InvalidLimits
  InvalidMember
  CapacityExceeded
  InvalidHistory
  ForeignLedgerEntry(Int32, Int32)
  ForeignPreviewRow(Int32, Int32)
}

///|
pub(all) struct EffectSetFrontier {
  ready : Array[(Int32, Int32)]
  outcome : EffectSetOutcome
}

///|
// A member has an attempted prefix and an unattempted suffix. A saved
// response is still in flight until its own receipt has been observed.
priv struct EffectMemberPosition {
  effect_id : String
  policy : EffectItemFailurePolicy
  count : Int32
  mut next : Int32
  mut pending : Int32
  mut blocked : Bool
}

///|
fn EffectMemberPosition::ready(self : Self) -> Bool {
  !self.blocked && self.pending == 0 && self.next < self.count
}

///|
/// Serial progress over an admitted Set. The caller still owns the original
/// dispatch/receipt checks. Neither this cursor nor a snapshot grants a send.
struct EffectSetProgress {
  members : Array[EffectMemberPosition]
  responses : Array[(Int32, Int32)]
  sort_work : Int32
  mut restored : Int32
  mut active : Int32
  mut unknown : Bool
  mut failed : Bool
}

///|
/// Validate every history once, retaining only member positions and the
/// ordered coordinates of saved responses. Mutating the caller's row arrays
/// afterward cannot manufacture another ready item.
pub fn prepare_effect_set_progress(
  members : Array[EffectMemberProgress],
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[EffectSetProgress, EffectSetProgressIssue] {
  if max_members < 1 ||
    max_members > 1000 ||
    max_rows < 0 ||
    max_work < 1 ||
    members.length() > max_members {
    return Err(InvalidLimits)
  }
  let positions : Array[EffectMemberPosition] = Array(capacity=members.length())
  let responses = []
  let mut remaining = max_work
  let mut rows = 0
  let mut active = 0
  let mut unknown = false
  let mut failed = false
  for member_index, current in members {
    guard remaining > 0 else { return Err(CapacityExceeded) }
    remaining -= 1
    if current.effect_id.is_empty() {
      return Err(InvalidMember)
    }
    for prior in positions {
      guard remaining > 0 else { return Err(CapacityExceeded) }
      remaining -= 1
      if prior.effect_id == current.effect_id {
        return Err(InvalidMember)
      }
    }
    let position : EffectMemberPosition = {
      effect_id: current.effect_id,
      policy: current.policy,
      count: current.rows.length(),
      next: current.rows.length(),
      pending: 0,
      blocked: false,
    }
    for ordinal, state in current.rows {
      guard remaining > 0 && rows < max_rows else {
        return Err(CapacityExceeded)
      }
      remaining -= 1
      rows += 1
      if state is ItemUnattempted {
        if ordinal < position.next {
          position.next = ordinal
        }
        continue
      }
      if position.next < position.count ||
        position.blocked ||
        (position.policy is HaltMember && position.pending != 0) {
        return Err(InvalidHistory)
      }
      match state {
        ItemSending => {
          responses.push((member_index, ordinal))
          position.pending += 1
        }
        ItemUnknown | ItemFailed => {
          unknown = unknown || state is ItemUnknown
          failed = failed || state is ItemFailed
          position.blocked = position.policy is HaltMember
        }
        _ => ()
      }
    }
    if position.ready() {
      active += 1
    }
    positions.push(position)
  }
  if active * active > remaining {
    return Err(CapacityExceeded)
  }
  Ok({
    members: positions,
    responses,
    sort_work: remaining,
    restored: 0,
    active,
    unknown,
    failed,
  })
}

///|
/// Preserve Preview order for the ledger even when ready members are sorted.
pub fn EffectSetProgress::effect_ids(self : Self) -> Array[String] {
  self.members.map(position => position.effect_id)
}

///|
pub fn EffectSetProgress::outcome(self : Self) -> EffectSetOutcome {
  if self.restored < self.responses.length() || self.active > 0 {
    SetRunning
  } else if self.unknown {
    SetNeedsReconciliation
  } else if self.failed {
    SetFailed
  } else {
    SetSucceeded
  }
}

///|
/// Project only when choosing an order. A serial application can keep that
/// order and check subsequent ordinals with ready_at.
pub fn EffectSetProgress::frontier(self : Self) -> EffectSetFrontier {
  let ready : Array[(Int32, Int32)] = Array(capacity=self.active)
  for index, position in self.members {
    if position.ready() {
      ready.push((index, position.next))
    }
  }
  ready.sort_by((left, right) => {
    @canonical.compare_utf16(
      self.members[left.0].effect_id,
      self.members[right.0].effect_id,
    )
  })
  { ready, outcome: self.outcome(), }
}

///|
/// A projected sibling stays independently ready. Serial delivery must
/// observe every saved response before it can start any unsent row.
pub fn EffectSetProgress::ready_at(
  self : Self,
  member_index : Int32,
  row : Int32,
) -> Bool {
  self.restored == self.responses.length() &&
  self.members.get(member_index) is Some(position) &&
  position.ready() &&
  position.next == row
}

///|
/// Resolve stored responses in original order before advancing the unsent
/// suffix. Refusal leaves the cursor unchanged, including its sort budget.
pub fn EffectSetProgress::settle(
  self : Self,
  member_index : Int32,
  row : Int32,
  state : EffectItemProgress,
) -> Result[Unit, EffectSetProgressIssue] {
  guard self.members.get(member_index) is Some(position) else {
    return Err(InvalidMember)
  }
  if state is (ItemSending | ItemUnattempted) {
    return Err(InvalidHistory)
  }
  let restoring = self.restored < self.responses.length()
  if restoring {
    guard self.responses[self.restored] == (member_index, row) else {
      return Err(InvalidHistory)
    }
  } else if !self.ready_at(member_index, row) {
    return Err(InvalidHistory)
  }
  let blocked = position.policy is HaltMember &&
    state is (ItemFailed | ItemUnknown)
  let next = if restoring { position.next } else { row + 1 }
  let pending = if restoring { position.pending - 1 } else { 0 }
  let active = self.active -
    (if position.ready() { 1 } else { 0 }) +
    (if !blocked && pending == 0 && next < position.count { 1 } else { 0 })
  if active * active > self.sort_work {
    return Err(CapacityExceeded)
  }
  if restoring {
    self.restored += 1
  }
  position.next = next
  position.pending = pending
  position.blocked = blocked
  self.active = active
  self.failed = self.failed || state is ItemFailed
  self.unknown = self.unknown || state is ItemUnknown
  Ok(())
}

///|
/// A snapshot permits an independent ready member while another member
/// has a response in flight. Halt affects only the member that failed.
pub fn effect_set_frontier(
  members : Array[EffectMemberProgress],
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[EffectSetFrontier, EffectSetProgressIssue] {
  prepare_effect_set_progress(members, max_members, max_rows, max_work).map(progress => {
    progress.frontier()
  })
}

///|
pub fn effect_set_frontier_from_codes(
  effect_ids : Array[String],
  policies : Array[Int32],
  row_states : Array[Array[Int32]],
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[EffectSetFrontier, EffectSetProgressIssue] {
  if max_members < 1 ||
    max_rows < 0 ||
    max_work < 1 ||
    effect_ids.length() != policies.length() ||
    effect_ids.length() != row_states.length() ||
    effect_ids.length() > max_members {
    return Err(InvalidLimits)
  }
  let mut used = 0
  let mut total_rows = 0
  let members : Array[EffectMemberProgress] = []
  for index in 0..<effect_ids.length() {
    used += 1
    if used >= max_work {
      return Err(CapacityExceeded)
    }
    let policy = match policies[index] {
      0 => HaltMember
      1 => ContinueMember
      _ => return Err(InvalidMember)
    }
    let states : Array[EffectItemProgress] = []
    for code in row_states[index] {
      used += 1
      total_rows += 1
      if used >= max_work || total_rows > max_rows {
        return Err(CapacityExceeded)
      }
      let state = match code {
        0 => ItemUnattempted
        1 => ItemSending
        2 => ItemApplied
        3 => ItemAccepted
        4 => ItemFailed
        5 => ItemUnknown
        _ => return Err(InvalidHistory)
      }
      states.push(state)
    }
    members.push({ effect_id: effect_ids[index], policy, rows: states, })
  }
  effect_set_frontier(members, max_members, max_rows, max_work - used)
}

///|
/// Fold exact durable row heads after the public Preview-bound admission.
/// A dispatching head is active only with an exact physical owner observation;
/// otherwise it is possible dispatch and requires reconciliation. This
/// function never authorizes another physical send.
fn effect_set_frontier_from_ledger_entries(
  effect_ids : Array[String],
  policies : Array[Int32],
  locators : Array[Array[LogicalItemLocator]],
  expected_bases : Array[Array[EffectLedgerBasis]],
  heads : Array[Array[EffectLedgerEntry?]],
  active_owners : Array[Array[Bool]],
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[EffectSetFrontier, EffectSetProgressIssue] {
  if max_members < 1 ||
    max_rows < 0 ||
    max_work < 1 ||
    effect_ids.length() != policies.length() ||
    effect_ids.length() != locators.length() ||
    effect_ids.length() != expected_bases.length() ||
    effect_ids.length() != heads.length() ||
    effect_ids.length() != active_owners.length() ||
    effect_ids.length() > max_members {
    return Err(InvalidLimits)
  }
  let members : Array[EffectMemberProgress] = []
  let mut work = 0
  let mut total_rows = 0
  for member_index in 0..<effect_ids.length() {
    work += 1
    if work >= max_work {
      return Err(CapacityExceeded)
    }
    let policy = match policies[member_index] {
      0 => HaltMember
      1 => ContinueMember
      _ => return Err(InvalidMember)
    }
    let bases = expected_bases[member_index]
    let member_locators = locators[member_index]
    let current = heads[member_index]
    let active = active_owners[member_index]
    if bases.length() != current.length() ||
      bases.length() != member_locators.length() ||
      bases.length() != active.length() ||
      bases.length() > max_rows - total_rows {
      return Err(InvalidLimits)
    }
    total_rows += bases.length()
    let rows : Array[EffectItemProgress] = []
    let mut sending_request : String? = None
    for row_index in 0..<bases.length() {
      work += 1
      if work >= max_work {
        return Err(CapacityExceeded)
      }
      let locator = member_locators[row_index]
      if locator.effect_id != effect_ids[member_index] ||
        locator.cid != bases[row_index].logical_item_locator_cid {
        return Err(ForeignLedgerEntry(member_index, row_index))
      }
      let state = match current[row_index] {
        None => {
          if active[row_index] {
            return Err(InvalidHistory)
          }
          ItemUnattempted
        }
        Some(entry) => {
          if !effect_ledger_entry_matches_basis(entry, bases[row_index]) {
            return Err(ForeignLedgerEntry(member_index, row_index))
          }
          if active[row_index] &&
            entry.state != Dispatching &&
            entry.state != Unknown {
            return Err(InvalidHistory)
          }
          // Historical rows may use another request. Only a live owner
          // establishes the fence against later overlapping sends.
          match entry.state {
            Dispatching if active[row_index] =>
              match sending_request {
                None => sending_request = Some(entry.canonical_request_cid)
                Some(cid) if cid != entry.canonical_request_cid =>
                  return Err(InvalidHistory)
                _ => ()
              }
            Unknown if active[row_index] =>
              match sending_request {
                None => sending_request = Some(entry.canonical_request_cid)
                Some(cid) if cid != entry.canonical_request_cid =>
                  return Err(InvalidHistory)
                _ => ()
              }
            Applied | Accepted | Failed | Unknown | Dispatching =>
              match sending_request {
                Some(cid) if cid != entry.canonical_request_cid =>
                  return Err(InvalidHistory)
                _ => ()
              }
            Prepared => ()
          }
          match entry.state {
            Prepared => ItemUnattempted
            Dispatching | Unknown if active[row_index] =>
              if active[row_index] {
                ItemSending
              } else {
                ItemUnknown
              }
            Dispatching => ItemUnknown
            Applied => ItemApplied
            Accepted => ItemAccepted
            Failed => ItemFailed
            Unknown => ItemUnknown
          }
        }
      }
      rows.push(state)
    }
    members.push({ effect_id: effect_ids[member_index], policy, rows, })
  }
  effect_set_frontier(members, max_members, max_rows, max_work - work)
}

///|
/// Read-only progress for one admitted Preview. The Preview fixes the complete
/// member inventory, row order and failure policies; the supplied row owners
/// must match its exact keys and correlations before ledger state is interpreted.
/// Active-owner observations are physical facts, not new execution authority.
/// This is not current apply authorization or physical send admission.
pub fn effect_set_frontier_from_preview_ledger_entries(
  preview : @publication.EffectPreviewIdentity,
  scopes : Array[Array[LogicalRequestScope]],
  locators : Array[Array[LogicalItemLocator]],
  keys : Array[Array[EffectDispatchKey]],
  expected_bases : Array[Array[EffectLedgerBasis]],
  heads : Array[Array[EffectLedgerEntry?]],
  active_owners : Array[Array[Bool]],
  max_members : Int32,
  max_rows : Int32,
  max_work : Int32,
) -> Result[EffectSetFrontier, EffectSetProgressIssue] {
  let count = @publication.effect_preview_member_count(preview)
  if max_members < 1 ||
    max_rows < 0 ||
    max_work < 1 ||
    count < 1 ||
    count > max_members ||
    scopes.length() != count ||
    locators.length() != count ||
    keys.length() != count ||
    expected_bases.length() != count ||
    heads.length() != count ||
    active_owners.length() != count {
    return Err(InvalidLimits)
  }
  let effect_ids : Array[String] = []
  let policies : Array[Int32] = []
  let mut total_rows = 0
  let mut work = 0
  let preview_cid = @publication.effect_preview_semantic_identity(preview)
  for member_index in 0..<count {
    work += 1
    if work >= max_work {
      return Err(CapacityExceeded)
    }
    let effect_id = match
      @publication.effect_preview_member_effect_id(preview, member_index) {
      Some(value) => value
      None => return Err(InvalidMember)
    }
    let effect_kind = match
      @publication.effect_preview_member_kind(preview, member_index) {
      Some(value) => value
      None => return Err(InvalidMember)
    }
    let policy = match
      @publication.effect_preview_member_failure_policy(preview, member_index) {
      Some("halt") => 0
      Some("continue") => 1
      _ => return Err(InvalidMember)
    }
    let row_count = match
      @publication.effect_preview_row_count(preview, member_index) {
      Some(value) => value
      None => return Err(InvalidMember)
    }
    if row_count > max_rows - total_rows ||
      scopes[member_index].length() != row_count ||
      locators[member_index].length() != row_count ||
      keys[member_index].length() != row_count ||
      expected_bases[member_index].length() != row_count ||
      heads[member_index].length() != row_count ||
      active_owners[member_index].length() != row_count {
      return Err(InvalidLimits)
    }
    total_rows += row_count
    effect_ids.push(effect_id)
    policies.push(policy)
    for row_index in 0..<row_count {
      // The member-slice admission scans this exact row as well.
      work += 2
      if work >= max_work {
        return Err(CapacityExceeded)
      }
      let row_cid = @publication.effect_preview_ordered_row_identity(
        preview, member_index, row_index,
      ).unwrap()
      let scope = scopes[member_index][row_index]
      let locator = locators[member_index][row_index]
      let key = keys[member_index][row_index]
      let basis = expected_bases[member_index][row_index]
      if basis.effect_preview_cid != preview_cid ||
        basis.logical_request_scope_cid != logical_request_scope_cid(scope) ||
        basis.dispatch_key_cid != key.cid ||
        basis.logical_item_locator_cid != locator.cid ||
        admit_effect_member_slice(
          preview,
          member_index,
          row_index,
          effect_kind,
          false,
          scope,
          [row_cid],
          [locator],
          [key],
          1,
          2,
        )
        is Err(_) {
        return Err(ForeignPreviewRow(member_index, row_index))
      }
    }
  }
  effect_set_frontier_from_ledger_entries(
    effect_ids,
    policies,
    locators,
    expected_bases,
    heads,
    active_owners,
    max_members,
    max_rows,
    max_work - work,
  )
}

///|
pub fn effect_set_frontier_outcome_code(frontier : EffectSetFrontier) -> Int32 {
  match frontier.outcome {
    SetRunning => 0
    SetSucceeded => 1
    SetFailed => 2
    SetNeedsReconciliation => 3
  }
}

///|
pub fn effect_set_frontier_ready_count(frontier : EffectSetFrontier) -> Int32 {
  frontier.ready.length()
}

///|
pub fn effect_set_frontier_ready_member(
  frontier : EffectSetFrontier,
  index : Int32,
) -> Int32 {
  if index < 0 || index >= frontier.ready.length() {
    return -1
  }
  frontier.ready[index].0
}

///|
pub fn effect_set_frontier_ready_row(
  frontier : EffectSetFrontier,
  index : Int32,
) -> Int32 {
  if index < 0 || index >= frontier.ready.length() {
    return -1
  }
  frontier.ready[index].1
}
