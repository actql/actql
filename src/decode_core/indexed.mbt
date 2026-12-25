///|
/// Container lengths do not allocate detached child arrays or field maps.
pub fn array_length(cursor : Cursor) -> Int32? {
  match cursor.tree[cursor.index].value {
    ArrayValue(items) => Some(items.length())
    _ => None
  }
}

///|
/// Wrong container kinds and out-of-range indices return None; null is a cursor.
pub fn element_at(cursor : Cursor, position : Int32) -> Cursor? {
  match cursor.tree[cursor.index].value {
    ArrayValue(items) => items.get(position).map(index => { ..cursor, index, })
    _ => None
  }
}

///|
pub fn object_length(cursor : Cursor) -> Int32? {
  match cursor.tree[cursor.index].value {
    ObjectValue(fields) => Some(fields.length())
    _ => None
  }
}

///|
/// Field order is admitted source order, not canonical key order.
pub fn field_at(cursor : Cursor, position : Int32) -> (String, Cursor)? {
  match cursor.tree[cursor.index].value {
    ObjectValue(fields) =>
      fields
      .get(position)
      .map(field => (field.key, { ..cursor, index: field.index, }))
    _ => None
  }
}

///|
/// Borrow one field of a small original object without building a field map.
/// Missing fields and other container kinds return None; null is a cursor.
pub fn lookup_original_field(cursor : Cursor, name : String) -> Cursor? {
  guard cursor.tree[cursor.index].value is ObjectValue(fields) else {
    return None
  }
  for field in fields {
    if field.key == name {
      return Some({ ..cursor, index: field.index, })
    }
  }
  None
}

///|
/// Read a nonempty text field without control characters.
pub fn nonempty_text_field(object : ObjectView, key : String) -> String? {
  required(object, key)
  .bind(text)
  .to_option()
  .filter(value => {
    !value.is_empty() &&
    value.iter().all(character => character >= ' ' && character != '\u{7F}')
  })
}

///|
/// Tests a validated field order without constructing an object index.
pub fn object_matches_field_order(
  cursor : Cursor,
  names : Array[String],
) -> Bool {
  match cursor.tree[cursor.index].value {
    ObjectValue(entries) => {
      guard entries.length() == names.length() else { return false }
      for index in 0..<entries.length() {
        if entries[index].key != names[index] {
          return false
        }
      }
      true
    }
    _ => false
  }
}
