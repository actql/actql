///|
/// Compare complete admitted values using exact decoded keys and text.
/// Object order and source spans are immaterial. Array positions and scalar
/// types are significant. No canonicalization or numeric coercion occurs.
///
/// Each visited pair costs one unit. Charge pending children before queuing
/// them in source order. None means that the comparison cannot fit. Without
/// an explicit allowance the admitted left tree bounds every possible walk.
pub fn compare_values(
  left : Cursor,
  right : Cursor,
  max_work? : Int32,
) -> (Bool, Int32)? {
  let limit = max_work.unwrap_or(left.usage.nodes)
  guard limit > 0 else { return None }
  let mut work = 0
  let pending = [(left.index, right.index)]
  while pending.pop() is Some((a, b)) {
    work += 1
    let available = limit - work - pending.length()
    match (left.tree[a].value, right.tree[b].value) {
      (Null, Null) => ()
      (Bool(x), Bool(y)) if x == y => ()
      (Number(x), Number(y)) if x == y => ()
      (Text(x), Text(y)) if x == y => ()
      (ArrayValue(xs), ArrayValue(ys)) => {
        let count = xs.length()
        guard count == ys.length() else { return Some((false, work)) }
        guard count <= available else { return None }
        for index in 0..<count {
          pending.push((xs[index], ys[index]))
        }
      }
      (ObjectValue(xs), ObjectValue(ys)) => {
        let count = xs.length()
        guard count == ys.length() else { return Some((false, work)) }
        guard count <= available else { return None }
        // Equal key order is common for two reads of the same original.
        // Only a permutation needs a field index, shared by all its keys.
        let mut by_name : Map[String, Int32]? = None
        for index in 0..<count {
          let field = xs[index]
          let peer = ys[index]
          if field.key == peer.key {
            pending.push((field.index, peer.index))
          } else {
            let fields = match by_name {
              Some(fields) => fields
              None => {
                let fields = open_object({ ..right, index: b, }).unwrap().fields
                by_name = Some(fields)
                fields
              }
            }
            guard fields.get(field.key) is Some(other) else {
              return Some((false, work))
            }
            pending.push((field.index, other))
          }
        }
      }
      _ => return Some((false, work))
    }
  }
  Some((true, work))
}
