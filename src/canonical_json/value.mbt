///|
/// Read-only canonical tree. Only admission can construct values.
pub enum CanonicalValue {
  Null
  Bool(Bool)
  Number(Double)
  String(String)
  Array(FrozenArray[CanonicalValue])
  ReplayedArray(CanonicalArrayReplay)
  Object(FrozenArray[(String, CanonicalValue)])
}

///|
pub(all) enum CanonicalArrayReplayStep {
  ArrayReplayProgress
  ArrayReplayItem(CanonicalValue)
  ArrayReplayEnd
}

///|
pub(all) struct CanonicalArrayReader {
  poll : () -> CanonicalArrayReplayStep raise @encode.EncodeFailure
  close : () -> Unit
}

///|
/// A bounded view of one immutable canonical array. Each pass must open the
/// exact same original, check its end, and release its physical reader.
pub struct CanonicalArrayReplay {
  count : Int32
  open : () -> CanonicalArrayReader
}

///|
pub fn replayed_array(
  count : Int32,
  open : () -> CanonicalArrayReader,
) -> CanonicalValue {
  ReplayedArray({ count, open, })
}

///|
struct FrozenArray[T] {
  values : Array[T]
}

///|
/// Return a detached collection, never the canonical tree's backing array.
pub fn[T] array_values(value : FrozenArray[T]) -> Array[T] {
  value.values.copy()
}

///|
/// Indexed readers preserve ownership without copying an entire subtree.
pub fn[T] array_count(value : FrozenArray[T]) -> Int32 {
  value.values.length()
}

///|
pub fn[T] array_at(value : FrozenArray[T], index : Int32) -> T? {
  value.values.get(index)
}

///|
#derive(Debug)
pub(all) suberror CanonicalFailure {
  InvalidNumber
  InvalidUnicode(Int32)
  DuplicateKey(String)
  InputLimit
}

///|
priv struct InputBudget {
  mut nodes : Int32
  mut units : Int32
  depth : Int32
}

///|
fn normalize(
  text : String,
  budget : InputBudget,
  identifier~ : Bool = true,
) -> String raise CanonicalFailure {
  if text.length() > budget.units {
    raise InputLimit
  }
  budget.units -= text.length()
  if !identifier {
    return match @value.validate_scalar_text(text) {
      Ok(_) => text
      Err(UnpairedSurrogate(offset)) => raise InvalidUnicode(offset)
    }
  }
  match @value.normalize_nfc_lf(text) {
    Ok(value) => value
    Err(UnpairedSurrogate(offset)) => raise InvalidUnicode(offset)
  }
}

///|
priv enum BuildFrame {
  Visit(Json, Int32)
  ArrayNext(Array[Json], Int32, Array[CanonicalValue], Int32)
  ArrayAppend(Array[CanonicalValue])
  ObjectNext(
    Iter[(String, Json)],
    Array[(String, CanonicalValue)],
    Map[String, Unit],
    Int32,
  )
  ObjectAppend(Array[(String, CanonicalValue)], String)
}

///|
/// Normalize an in-memory JSON value into an owned immutable tree.
/// Input units count raw UTF-16 units in every visited key and string value.
/// Nodes include containers; root scalar depth is zero, root container depth one.
/// This is not JSON parsing or strict canonical-artifact admission.
pub fn from_json(
  json : Json,
  max_nodes : Int32,
  max_depth : Int32,
  max_utf16_units : Int32,
  data_keys~ : Bool = false,
) -> CanonicalValue raise CanonicalFailure {
  if max_nodes < 1 || max_depth < 0 || max_utf16_units < 0 {
    raise InputLimit
  }
  let budget = { nodes: max_nodes, units: max_utf16_units, depth: max_depth, }
  let pending : Array[BuildFrame] = [Visit(json, 0)]
  let mut result : CanonicalValue = Null
  while pending.pop() is Some(frame) {
    match frame {
      Visit(value, depth) => {
        if budget.nodes == 0 {
          raise InputLimit
        }
        budget.nodes -= 1
        match value {
          Null => result = Null
          True => result = Bool(true)
          False => result = Bool(false)
          Number(number, ..) => {
            if number.is_nan() ||
              number.is_inf() ||
              number.reinterpret_as_uint64() == 0x8000000000000000UL {
              raise InvalidNumber
            }
            result = Number(number)
          }
          String(text) =>
            result = String(normalize(text, budget, identifier=false))
          Array(items) => {
            if depth >= budget.depth {
              raise InputLimit
            }
            // Check minimum child cost before retaining an output collection.
            if items.length() > budget.nodes {
              raise InputLimit
            }
            pending.push(ArrayNext(items, 0, [], depth + 1))
          }
          Object(fields) => {
            if depth >= budget.depth {
              raise InputLimit
            }
            if fields.length() > budget.nodes {
              raise InputLimit
            }
            pending.push(ObjectNext(fields.iter(), [], Map([]), depth + 1))
          }
        }
      }
      ArrayNext(items, index, output, depth) =>
        if index < items.length() {
          pending.push(ArrayNext(items, index + 1, output, depth))
          pending.push(ArrayAppend(output))
          pending.push(Visit(items[index], depth))
        } else {
          result = Array({ values: output, })
        }
      ArrayAppend(output) => output.push(result)
      ObjectNext(entries, output, seen, depth) =>
        match entries.next() {
          Some((original_key, item)) => {
            // A key belongs to a value node; reject exhausted nodes before
            // spending the separate text budget on that key.
            if budget.nodes == 0 {
              raise InputLimit
            }
            let key = normalize(original_key, budget, identifier=!data_keys)
            if seen.contains(key) {
              raise DuplicateKey(key)
            }
            seen[key] = ()
            pending.push(ObjectNext(entries, output, seen, depth))
            pending.push(ObjectAppend(output, key))
            pending.push(Visit(item, depth))
          }
          None => {
            output.sort_by((a, b) => @value.compare_utf16(a.0, b.0))
            result = Object({ values: output, })
          }
        }
      ObjectAppend(output, key) => output.push((key, result))
    }
  }
  result
}

///|
fn from_source_visit(
  node : @source.Node,
  budget : InputBudget,
  depth : Int32,
  data_keys : Bool,
) -> CanonicalValue raise CanonicalFailure {
  if budget.nodes == 0 {
    raise InputLimit
  }
  budget.nodes -= 1
  match node.value {
    Null => Null
    Bool(value) => Bool(value)
    Number(value) => {
      if value.is_nan() ||
        value.is_inf() ||
        value.reinterpret_as_uint64() == 0x8000000000000000UL {
        raise InvalidNumber
      }
      Number(value)
    }
    String(value) => String(normalize(value, budget, identifier=false))
    Array(items) => {
      if depth >= budget.depth || items.length() > budget.nodes {
        raise InputLimit
      }
      let values = items.map(item => {
        from_source_visit(item, budget, depth + 1, data_keys)
      })
      Array({ values, })
    }
    Object(fields) => {
      if depth >= budget.depth || fields.length() > budget.nodes {
        raise InputLimit
      }
      let seen : Map[String, Unit] = Map([])
      let values = fields.map(field => {
        if budget.nodes == 0 {
          raise InputLimit
        }
        let key = normalize(field.key, budget, identifier=!data_keys)
        if seen.contains(key) {
          raise DuplicateKey(key)
        }
        seen[key] = ()
        (key, from_source_visit(field.value, budget, depth + 1, data_keys))
      })
      values.sort_by((left, right) => @value.compare_utf16(left.0, right.0))
      Object({ values, })
    }
  }
}

///|
/// Convert an already bounded strict source tree into the common canonical
/// tree. The parser and this admission retain separate budgets so a caller
/// cannot turn a large mutable syntax tree into an unbounded identity value.
pub fn from_source(
  node : @source.Node,
  max_nodes : Int32,
  max_depth : Int32,
  max_utf16_units : Int32,
  data_keys~ : Bool = false,
) -> CanonicalValue raise CanonicalFailure {
  if max_nodes < 1 || max_depth < 0 || max_utf16_units < 0 {
    raise InputLimit
  }
  from_source_visit(
    node,
    { nodes: max_nodes, units: max_utf16_units, depth: max_depth, },
    0,
    data_keys,
  )
}

///|
/// Return detached sorted fields for a canonical object.
pub fn object_fields(
  value : CanonicalValue,
) -> Array[(String, CanonicalValue)]? {
  match value {
    Object(fields) => Some(fields.values.copy())
    _ => None
  }
}

///|
/// Inspect an admitted object's width without copying its field inventory.
pub fn object_field_count(value : CanonicalValue) -> Int32? {
  match value {
    Object(fields) => Some(fields.values.length())
    _ => None
  }
}

///|
pub fn object_field(value : CanonicalValue, name : String) -> CanonicalValue? {
  match value {
    Object(fields) => {
      for (key, item) in fields.values {
        if key == name {
          return Some(item)
        }
      }
      None
    }
    _ => None
  }
}

///|
/// Copy an object while removing one exact member. None distinguishes a
/// non-object or absent member from a successfully projected preimage.
pub fn object_without_field(
  value : CanonicalValue,
  name : String,
) -> CanonicalValue? {
  match value {
    Object(fields) => {
      let output : Array[(String, CanonicalValue)] = []
      let mut removed = false
      for entry in fields.values {
        if entry.0 == name {
          removed = true
        } else {
          output.push(entry)
        }
      }
      if removed {
        Some(Object({ values: output, }))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// Copy an object while inserting one canonical string member. Existing keys
/// are rejected so self-identity can never overwrite caller input silently.
pub fn object_with_string_field(
  value : CanonicalValue,
  name : String,
  item : String,
) -> CanonicalValue? {
  match value {
    Object(fields) => {
      let output = fields.values.copy()
      if output.any(entry => entry.0 == name) {
        return None
      }
      output.push((name, String(item)))
      output.sort_by((left, right) => @value.compare_utf16(left.0, right.0))
      Some(Object({ values: output, }))
    }
    _ => None
  }
}

///|
/// Insert or replace a canonical field while reusing the admitted children.
pub fn object_set_field(
  value : CanonicalValue,
  name : String,
  item : CanonicalValue,
) -> CanonicalValue? {
  guard value is Object(fields) else { return None }
  let output = []
  let mut written = false
  for entry in fields.values {
    if !written && @value.compare_utf16(name, entry.0) <= 0 {
      output.push((name, item))
      written = true
      if name == entry.0 {
        continue
      }
    }
    output.push(entry)
  }
  if !written {
    output.push((name, item))
  }
  Some(Object({ values: output, }))
}

///|
/// Copy an admitted object, replacing only existing members in their original
/// order. Children remain immutable; neither the root nor the supplied array is
/// borrowed. Unknown, repeated or out-of-order replacement keys are refused.
pub fn object_with_replaced_fields(
  value : CanonicalValue,
  replacements : Array[(String, CanonicalValue)],
) -> CanonicalValue? {
  guard value is Object(fields) else { return None }
  let output : Array[(String, CanonicalValue)] = []
  let mut next = 0
  for entry in fields.values {
    if next < replacements.length() && replacements[next].0 == entry.0 {
      output.push((entry.0, replacements[next].1))
      next += 1
    } else {
      output.push(entry)
    }
  }
  if next != replacements.length() {
    None
  } else {
    Some(Object({ values: output, }))
  }
}
