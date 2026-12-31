///|
/// Remaining work, nodes and UTF-8 text for a checked syntax traversal.
pub(all) struct TypingCursorBudget[Limits] {
  limits : Limits
  mut work : Int32
  mut nodes : Int32
  mut text : Int32
}

///|
pub(all) enum TypingCursorBudgetIssue {
  TypingCursorBudgetExceeded(Cursor)
  TypingCursorDecodeIssue(Issue)
}

///|
pub fn[Limits] TypingCursorBudget::spend_work(
  self : Self[Limits],
  work : Int32,
) -> Bool {
  guard work <= self.work else { return false }
  self.work -= work
  true
}

///|
pub fn[Limits] TypingCursorBudget::charge_text(
  self : Self[Limits],
  text : String,
) -> Bool {
  guard @scalar.admit_utf8_length(text, self.text) is Ok(bytes) else {
    return false
  }
  self.text -= bytes
  true
}

///|
priv enum TypingCursorWork {
  NodeWork
  NodeAndEdgeWork
}

///|
fn[Limits] TypingCursorBudget::charge_node(
  self : Self[Limits],
  work : TypingCursorWork,
) -> Bool {
  if work is NodeAndEdgeWork && !self.spend_work(1) {
    return false
  }
  if self.nodes == 0 {
    return false
  }
  self.nodes -= 1
  work is NodeAndEdgeWork || self.spend_work(1)
}

///|
fn[Limits] TypingCursorBudget::admit_children(
  self : Self[Limits],
  depth : Int32,
  max_depth : Int32,
  count : Int32,
  work : TypingCursorWork,
) -> Bool {
  depth < max_depth &&
  (match work {
    NodeWork => count <= self.nodes
    NodeAndEdgeWork => self.spend_work(count)
  })
}

///|
fn typing_cursor_push_index(
  work : TypingCursorWork,
  count : Int32,
  index : Int32,
) -> Int32 {
  match work {
    NodeWork => count - index - 1
    NodeAndEdgeWork => index
  }
}

///|
/// Scan the original Cursor with a per-node budget and visit the values in
/// source order.
pub fn[Limits] TypingCursorBudget::scan(
  self : Self[Limits],
  source : Cursor,
  max_depth : Int32,
) -> Result[Unit, TypingCursorBudgetIssue] {
  self.scan_work(source, max_depth, NodeWork)
}

///|
/// Charge both node visits and child edges for a relation preflight. Children
/// are pushed in source order, preserving the original failure order.
pub fn[Limits] TypingCursorBudget::scan_charging_edges(
  self : Self[Limits],
  source : Cursor,
  max_depth : Int32,
) -> Result[Unit, TypingCursorBudgetIssue] {
  self.scan_work(source, max_depth, NodeAndEdgeWork)
}

///|
fn[Limits] TypingCursorBudget::scan_work(
  self : Self[Limits],
  source : Cursor,
  max_depth : Int32,
  work : TypingCursorWork,
) -> Result[Unit, TypingCursorBudgetIssue] {
  let stack = [(source, 0)]
  while stack.pop() is Some((cursor, depth)) {
    if !self.charge_node(work) {
      return Err(TypingCursorBudgetExceeded(cursor))
    }
    match view(cursor) {
      TextValue(text) =>
        if !self.charge_text(text) {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
      ArrayValue(items) => {
        let count = items.length()
        if !self.admit_children(depth, max_depth, count, work) {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
        for index in 0..<count {
          let child = items[typing_cursor_push_index(work, count, index)]
          stack.push((child, depth + 1))
        }
      }
      ObjectValue(object) => {
        let keys = match object_field_names(cursor) {
          Ok(keys) => keys
          Err(issue) => return Err(TypingCursorDecodeIssue(issue))
        }
        let count = keys.length()
        if !self.admit_children(depth, max_depth, count, work) {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
        for index in 0..<count {
          let key = keys[typing_cursor_push_index(work, count, index)]
          if !self.charge_text(key) {
            return Err(TypingCursorBudgetExceeded(cursor))
          }
          stack.push((lookup(object, key).unwrap(), depth + 1))
        }
      }
      _ => ()
    }
  }
  Ok(())
}
