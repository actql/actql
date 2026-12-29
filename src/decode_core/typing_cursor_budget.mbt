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
/// Scan the original Cursor with the typing checkers' shared budget. Object
/// keys are charged at the object before values are visited in source order.
pub fn[Limits] TypingCursorBudget::scan(
  self : Self[Limits],
  source : Cursor,
  max_depth : Int32,
) -> Result[Unit, TypingCursorBudgetIssue] {
  let stack = [(source, 0)]
  while stack.pop() is Some((cursor, depth)) {
    guard self.nodes != 0 else {
      return Err(TypingCursorBudgetExceeded(cursor))
    }
    self.nodes -= 1
    guard self.spend_work(1) else {
      return Err(TypingCursorBudgetExceeded(cursor))
    }
    match view(cursor) {
      TextValue(text) =>
        if !self.charge_text(text) {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
      ArrayValue(items) => {
        guard depth < max_depth && items.length() <= self.nodes else {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
        for item in items.rev_iter() {
          stack.push((item, depth + 1))
        }
      }
      ObjectValue(object) => {
        let keys = match object_field_names(cursor) {
          Ok(keys) => keys
          Err(issue) => return Err(TypingCursorDecodeIssue(issue))
        }
        guard depth < max_depth && keys.length() <= self.nodes else {
          return Err(TypingCursorBudgetExceeded(cursor))
        }
        for key in keys.rev_iter() {
          guard self.charge_text(key) else {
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
