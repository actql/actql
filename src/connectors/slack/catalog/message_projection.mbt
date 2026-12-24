///|
pub(all) struct SlackMessageProjectionLimits {
  max_rows : Int32
  max_occurrences : Int32
  comparison : @admitted.Limits
}

///|
// Original completed acquisition DATA. This retains every selected protocol
// prefix and the first checked row for each key. It is not a complete workspace
// inventory, current Source authority, reservation or physical cleanup ACK.
// Keep original acquisition dependencies alive with this projection, even
// though getters only read the checked rows; this is not a cleanup ACK.
#warnings("-unused_field")
pub struct SlackMessageProjection {
  priv _history : SlackMessageHistory
  priv _replies : Array[SlackMessageReplies]
  priv rows : Array[Array[@admitted.CheckedValue]]
}

///|
priv struct SlackMessageOccurrence {
  page : SlackMessagePage
  index : Int32
}

///|
fn slack_checked_values_equal(
  left : @admitted.CheckedValue,
  right : @admitted.CheckedValue,
  limits : @admitted.Limits,
) -> Result[Bool, SlackMessagePageIssue] {
  guard @admitted.start_complete_equality(left, right, limits) is Ok(equality) else {
    return Err(BudgetExceeded)
  }
  while true {
    match @admitted.advance_complete_equality(equality, 1) {
      EqualityContinue(work=_) => ()
      EqualityComplete(equal~, work=_) => return Ok(equal)
      EqualityFailed(_, work=_) => return Err(BudgetExceeded)
    }
  }
  Err(BudgetExceeded)
}

///|
fn projection_reaction_field(
  comparison : @admitted.Limits,
  value : @admitted.Value,
  name : String,
) -> Result[@admitted.CheckedValue, SlackMessagePageIssue] {
  guard value is @admitted.Object(fields) else {
    return Err(InconsistentThread)
  }
  for index in 0..<@admitted.element_count(fields) {
    let (key, original) = @admitted.element_at(fields, index).unwrap()
    if key == name {
      let contract = match name {
        "name" => @contract.primitive(@contract.StringType, nullable=false)
        "count" => @contract.primitive(@contract.Signed64Type, nullable=false)
        _ =>
          @contract.array_contract(
            @contract.primitive(@contract.StringType, nullable=false),
            nullable=true,
          ).unwrap()
      }
      // Rebind the checked reaction member for the bounded value comparison.
      guard @admitted.recheck_runtime_value(original, contract, comparison)
        is Some(checked) else {
        return Err(BudgetExceeded)
      }
      return Ok(checked)
    }
  }
  Err(InconsistentThread)
}

///|
fn projection_reactions_equal(
  comparison : @admitted.Limits,
  left : @admitted.CheckedValue,
  right : @admitted.CheckedValue,
  left_presence : Array[Bool],
  right_presence : Array[Bool],
) -> Result[Bool, SlackMessagePageIssue] {
  match (left.value, right.value) {
    (@admitted.Array(a), @admitted.Array(b)) => {
      let count = @admitted.element_count(a)
      if count != @admitted.element_count(b) {
        return Ok(false)
      }
      for index in 0..<count {
        let x = @admitted.element_at(a, index).unwrap()
        let y = @admitted.element_at(b, index).unwrap()
        for name in ["name", "count", "users"] {
          if name == "users" && !(left_presence[index] && right_presence[index]) {
            continue
          }
          let first = match projection_reaction_field(comparison, x, name) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          let second = match projection_reaction_field(comparison, y, name) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          match slack_checked_values_equal(first, second, comparison) {
            Ok(true) => ()
            result => return result
          }
        }
      }
      Ok(true)
    }
    _ => slack_checked_values_equal(left, right, comparison)
  }
}

///|
fn projection_occurrences_equal(
  comparison : @admitted.Limits,
  left : SlackMessageOccurrence,
  right : SlackMessageOccurrence,
) -> Result[Bool, SlackMessagePageIssue] {
  let a = left.page.rows[left.index]
  let b = right.page.rows[right.index]
  let af = left.page.facts[left.index]
  let bf = right.page.facts[right.index]
  for index in 0..<a.length() {
    if !(af.established[index] && bf.established[index]) {
      continue
    }
    let result = if index == 7 {
      projection_reactions_equal(
        comparison,
        a[index],
        b[index],
        af.reaction_users,
        bf.reaction_users,
      )
    } else {
      slack_checked_values_equal(a[index], b[index], comparison)
    }
    match result {
      Ok(true) => ()
      _ => return result
    }
  }
  Ok(true)
}

///|
pub fn coalesce_slack_message_originals(
  history : SlackMessageHistory,
  replies : Array[SlackMessageReplies],
  limits : SlackMessageProjectionLimits,
) -> Result[SlackMessageProjection, SlackMessagePageIssue] {
  coalesce_slack_message_originals_view(history, replies[:], limits)
}

///|
pub fn coalesce_slack_message_originals_view(
  history : SlackMessageHistory,
  replies : ArrayView[SlackMessageReplies],
  limits : SlackMessageProjectionLimits,
) -> Result[SlackMessageProjection, SlackMessagePageIssue] {
  if limits.max_rows <= 0 ||
    limits.max_occurrences <= 0 ||
    limits.comparison.max_nodes <= 0 ||
    limits.comparison.max_depth <= 0 ||
    limits.comparison.max_text_bytes <= 0 {
    return Err(InvalidLimits)
  }
  if !history.completed {
    return Err(HistoryUnavailable)
  }
  let pages = []
  for page in history.pages {
    if pages.length() >= limits.max_occurrences {
      return Err(BudgetExceeded)
    }
    pages.push(page)
  }
  for protocol in replies {
    guard protocol.completed else { return Err(HistoryUnavailable) }
    for page in protocol.pages {
      if pages.length() >= limits.max_occurrences {
        return Err(BudgetExceeded)
      }
      pages.push(page.original)
    }
  }
  let rows = []
  let occurrences : Map[String, Array[SlackMessageOccurrence]] = Map([])
  let children : Map[String, Map[String, Bool]] = Map([])
  let mut total = 0
  for page in pages {
    for index in 0..<page.rows.length() {
      if total >= limits.max_occurrences {
        return Err(BudgetExceeded)
      }
      total += 1
      let row = page.rows[index]
      guard row[0].value is @admitted.Text(id) &&
        row[2].value is @admitted.Text(ts) else {
        return Err(InvalidCell("id"))
      }
      let occurrence = { page, index, }
      match occurrences.get(id) {
        Some(previous) => {
          // Compare all established observations, including later facts absent
          // from the first row. Omission never erases a previous observation.
          for before in previous {
            match
              projection_occurrences_equal(
                limits.comparison,
                before,
                occurrence,
              ) {
              Ok(true) => ()
              Ok(false) => return Err(InconsistentThread)
              Err(issue) => return Err(issue)
            }
          }
          previous.push(occurrence)
        }
        None => {
          if rows.length() >= limits.max_rows {
            return Err(BudgetExceeded)
          }
          occurrences[id] = [occurrence]
          rows.push(row)
        }
      }
      if row[5].value is @admitted.Text(root) && root != ts {
        let members = match children.get(root) {
          Some(value) => value
          None => {
            let value = Map([])
            children[root] = value
            value
          }
        }
        members[id] = true
      }
    }
  }
  // A retained established zero cannot coexist with actual distinct children.
  // More generally, an observed count cannot be less than the selected known
  // children. This is consistency, not an atomic/latest snapshot assertion.
  for page in pages {
    for index in 0..<page.rows.length() {
      let row = page.rows[index]
      if row[2].value is @admitted.Text(ts) &&
        children.get(ts) is Some(members) &&
        page.facts[index].established[6] &&
        row[6].value is @admitted.Signed64(count) &&
        count < members.length().to_int64() {
        return Err(InconsistentThread)
      }
    }
  }
  Ok({ _history: history, _replies: replies.to_owned(), rows, })
}

///|
pub fn slack_message_projection_row_count(
  projection : SlackMessageProjection,
) -> Int32 {
  projection.rows.length()
}

///|
pub fn slack_message_projection_values(
  projection : SlackMessageProjection,
) -> (Array[Array[@admitted.CheckedValue]], Array[String]) {
  let keys = projection.rows.map(row => {
    match row[0].value {
      @admitted.Text(id) => id
      _ => abort("checked Slack message id")
    }
  })
  (projection.rows, keys)
}
