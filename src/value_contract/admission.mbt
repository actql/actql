///|
priv struct Budget {
  mut nodes : Int32
  mut scheduled : Int32
  mut text : Int32
  max_depth : Int32
}

///|
fn[T] invalid(cursor : @decode.Cursor, issue : ContractIssue) -> T raise Abort {
  raise Abort(
    ContractIssue(
      issue,
      path=@decode.cursor_path(cursor),
      span=@decode.cursor_span(cursor),
    ),
  )
}

///|
fn[T] decoded(result : Result[T, @decode.Issue]) -> T raise Abort {
  match result {
    Ok(value) => value
    Err(issue) => raise Abort(Decode(issue))
  }
}

///|
fn required(
  view : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise Abort {
  decoded(@decode.required(view, name))
}

///|
// The field cursor is already admitted. Keep its path and use the key's span.
fn field_invalid(
  child : @decode.Cursor,
  issue : ContractIssue,
  path : Array[@decode.PathSegment],
) -> Unit raise Abort {
  let span = @decode.cursor_key_span(child).unwrap_or(
    @decode.cursor_span(child),
  )
  raise Abort(ContractIssue(issue, path~, span~))
}

///|
pub enum CanonicalTextChargeIssue {
  TextChargeInvalidUnicode
  TextChargeBudgetExceeded
  TextChargeNonCanonical
}

///|
/// Charge the original UTF-8 bytes before checking canonical identifier text.
pub fn canonical_text_charge(
  text : String,
  remaining : Int32,
) -> (Int32, Result[Unit, CanonicalTextChargeIssue]) {
  let size = match @scalar.admit_utf8_length(text, remaining) {
    Ok(size) => size
    Err(@scalar.MalformedUtf16(_)) =>
      return (remaining, Err(TextChargeInvalidUnicode))
    Err(_) => return (remaining, Err(TextChargeBudgetExceeded))
  }
  let canonical = match @canonical.normalize_nfc_lf(text) {
    Ok(normalized) if normalized == text => Ok(())
    Ok(_) => Err(TextChargeNonCanonical)
    Err(_) => Err(TextChargeInvalidUnicode)
  }
  (remaining - size, canonical)
}

///|
fn charge_text(
  text : String,
  cursor : @decode.Cursor,
  budget : Budget,
) -> Unit raise Abort {
  let (remaining, result) = canonical_text_charge(text, budget.text)
  budget.text = remaining
  match result {
    Ok(_) => ()
    Err(TextChargeInvalidUnicode) => invalid(cursor, InvalidUnicode)
    Err(TextChargeBudgetExceeded) => invalid(cursor, BudgetExceeded)
    Err(TextChargeNonCanonical) => invalid(cursor, NonCanonicalText)
  }
}

///|
fn text(cursor : @decode.Cursor, budget : Budget) -> String raise Abort {
  let value = decoded(@decode.text(cursor))
  charge_text(value, cursor, budget)
  if value.is_empty() {
    invalid(cursor, InvalidRange)
  }
  value
}

///|
fn content_media_descriptor(
  cursor : @decode.Cursor,
  budget : Budget,
) -> String raise Abort {
  let value = decoded(@decode.text(cursor))
  // Keep the existing aggregate UTF-8 text charge, but not identifier NFC.
  let size = match @scalar.admit_utf8_length(value, budget.text) {
    Ok(size) => size
    Err(@scalar.MalformedUtf16(_)) => invalid(cursor, InvalidUnicode)
    Err(_) => invalid(cursor, BudgetExceeded)
  }
  budget.text -= size
  if value.is_empty() {
    invalid(cursor, InvalidRange)
  }
  match admit_content_media_type_descriptor(value, size) {
    Ok(_) => value
    Err(NonCanonicalCase) => invalid(cursor, NonCanonicalText)
    Err(Utf8(@scalar.MalformedUtf16(_))) => invalid(cursor, InvalidUnicode)
    Err(_) => invalid(cursor, InvalidRange)
  }
}

///|
fn bound(view : @decode.ObjectView, name : String) -> Int64? raise Abort {
  match @decode.lookup(view, name) {
    None => None
    Some(cursor) => {
      let value = decoded(@decode.safe_integer(cursor))
      if value < 0L {
        invalid(cursor, InvalidRange)
      }
      Some(value)
    }
  }
}

///|
// ECMAScript whitespace, matching the schema's \S predicate, without trimming names.
fn nonblank(text : String) -> Bool {
  for unit in text {
    let cp = unit.to_int()
    if !(cp >= 0x2000 && cp <= 0x200a) &&
      ![
        9, 10, 11, 12, 13, 32, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000,
        0xfeff,
      ].contains(cp) {
      return true
    }
  }
  false
}

///|
priv enum Work {
  Read(@decode.Cursor, Int32)
  BuildArray(Bool, Int64?)
  BuildObject(Bool, Array[String], Int32)
}

///|
fn decode(
  root : @decode.Cursor,
  limits : Limits,
  checked : Bool,
  budget : Budget,
) -> (Contract, Int32, Int32) raise Abort {
  let work : Array[Work] = [Read(root, 0)]
  let values : Array[Contract] = []
  while !work.is_empty() {
    match work.pop().unwrap() {
      BuildArray(nullable, max_items) => {
        let child = values.pop().unwrap()
        values.push({ nullable, shape: Array(child, max_items~), })
      }
      BuildObject(nullable, names, name_bytes) => {
        let entries : Array[Field] = []
        for i = names.length() - 1; i >= 0; i = i - 1 {
          entries.push({ name: names[i], contract: values.pop().unwrap(), })
        }
        entries.sort_by((a, b) => @canonical.compare_utf16(a.name, b.name))
        values.push({
          nullable,
          shape: Object({ values: entries, name_bytes, }),
        })
      }
      Read(cursor, depth) => {
        budget.scheduled -= 1
        if budget.nodes == 0 || depth > budget.max_depth {
          invalid(cursor, BudgetExceeded)
        }
        budget.nodes -= 1
        let initial = decoded(@decode.open_object(cursor))
        let type_cursor = required(initial, read_contract_type_field)
        let kind = text(type_cursor, budget)
        let extras = match kind {
          "string" =>
            if checked {
              ["min_length", "max_codepoints", "max_utf8_bytes", "enum"]
            } else {
              ["enum"]
            }
          "number"
          | "boolean"
          | "timestamp"
          | "date"
          | "json"
          | "int64"
          | "bytes" => []
          "decimal" => ["precision", "scale"]
          "array" => ["items", "max_items"]
          "object" =>
            if checked {
              ["fields", "additional_properties"]
            } else {
              ["fields"]
            }
          "vector" =>
            if checked {
              ["dimensions", read_contract_element_type_field]
            } else {
              ["dimensions"]
            }
          "resource_ref" => [read_contract_resource_kind_field]
          "content_ref" => ["media_type"]
          _ => invalid(type_cursor, UnknownType(kind))
        }
        let allowed = [read_contract_type_field, "nullable"]
        for key in extras {
          allowed.push(key)
        }
        let view = decoded(@decode.closed_object(cursor, allowed))
        let nullable = decoded(@decode.boolean(required(view, "nullable")))
        let shape = match kind {
          "string" =>
            Text({
              min_length: bound(view, "min_length"),
              max_codepoints: bound(view, "max_codepoints"),
              max_utf8_bytes: bound(view, "max_utf8_bytes"),
              enumeration: read_text_enumeration(view, budget, depth),
            })
          "number" => Number
          "int64" => Signed64
          "bytes" => Bytes
          "boolean" => Boolean
          "timestamp" => Timestamp
          "date" => Date
          "json" => Json
          "decimal" => {
            let p = required(view, "precision")
            let precision = decoded(@decode.safe_integer(p))
            if precision < 1L || precision > 38L {
              invalid(p, InvalidRange)
            }
            let s = required(view, "scale")
            let scale = decoded(@decode.safe_integer(s))
            if scale < 0L || scale > precision {
              invalid(s, InvalidRange)
            }
            Decimal(precision=precision.to_int(), scale=scale.to_int())
          }
          "vector" => {
            let d = required(view, "dimensions")
            let dimensions = decoded(@decode.finite_number(d))
            if dimensions < 1.0 ||
              @scalar.read_integer_number(dimensions) is None {
              invalid(d, InvalidRange)
            }
            if checked {
              let e = required(view, read_contract_element_type_field)
              if text(e, budget) != "f32" {
                invalid(e, InvalidFixedField)
              }
            }
            Vector(dimensions~)
          }
          "resource_ref" =>
            ResourceRef(
              resource_kind=text(
                required(view, read_contract_resource_kind_field),
                budget,
              ),
            )
          "content_ref" =>
            ContentRef(
              media_type=match @decode.lookup(view, "media_type") {
                None => None
                Some(c) => Some(content_media_descriptor(c, budget))
              },
            )
          "array" => {
            let max_items = bound(view, "max_items")
            let child = required(view, "items")
            if budget.nodes == budget.scheduled || depth == budget.max_depth {
              invalid(child, BudgetExceeded)
            }
            budget.scheduled += 1
            work.push(BuildArray(nullable, max_items))
            work.push(Read(child, depth + 1))
            continue
          }
          "object" => {
            if checked {
              let a = required(view, "additional_properties")
              if decoded(@decode.boolean(a)) {
                invalid(a, InvalidFixedField)
              }
            }
            let f = required(view, "fields")
            let children = decoded(@decode.open_object(f))
            let names = decoded(@decode.object_field_names(f))
            if names.length() > budget.nodes - budget.scheduled ||
              (!names.is_empty() && depth == budget.max_depth) {
              invalid(f, BudgetExceeded)
            }
            let name_budget = budget.text
            for name in names {
              let child = required(children, name)
              charge_text(name, child, budget) catch {
                Abort(ContractIssue(issue, path~, ..)) =>
                  field_invalid(child, issue, path)
                error => raise error
              }
              if !nonblank(name) ||
                name.contains(".") ||
                name == "__cid" ||
                name.has_prefix("__actql_") {
                field_invalid(
                  child,
                  InvalidFieldName(name),
                  @decode.cursor_path(child),
                )
              }
            }
            work.push(BuildObject(nullable, names, name_budget - budget.text))
            budget.scheduled += names.length()
            for i = names.length() - 1; i >= 0; i = i - 1 {
              work.push(Read(required(children, names[i]), depth + 1))
            }
            continue
          }
          _ => invalid(type_cursor, UnknownType(kind))
        }
        values.push({ nullable, shape, })
      }
    }
  }
  (
    values.pop().unwrap(),
    limits.max_nodes - budget.nodes,
    limits.max_text_bytes - budget.text,
  )
}

///|
fn admit_usage(
  cursor : @decode.Cursor,
  limits : Limits,
  checked : Bool,
) -> Result[(Contract, Int32, Int32), AdmissionError] {
  if limits.max_nodes < 0 || limits.max_depth < 0 || limits.max_text_bytes < 0 {
    return Err(InvalidLimits)
  }
  Ok(decode(cursor, limits, checked, read_budget(limits))) catch {
    Abort(error) => Err(error)
  }
}

///|
/// Reads normalized authored contracts and expands fixed checked-only members.
pub fn read_author(
  cursor : @decode.Cursor,
  limits : Limits,
) -> Result[Contract, AdmissionError] {
  admit_usage(cursor, limits, false).map(v => v.0)
}

///|
/// Authored admission with the same complete semantic node/UTF-8 usage as
/// checked admission. This changes no grammar or default/nullability rules.
pub fn read_author_usage(
  cursor : @decode.Cursor,
  limits : Limits,
) -> Result[(Contract, Int32, Int32), AdmissionError] {
  admit_usage(cursor, limits, false)
}

///|
/// Validates checked contract values without repairing noncanonical strings.
/// This is not a canonical JSON byte, signature or issuer-admission boundary.
pub fn read_checked(
  cursor : @decode.Cursor,
  limits : Limits,
) -> Result[Contract, AdmissionError] {
  admit_usage(cursor, limits, true).map(v => v.0)
}

///|
/// Same checked admission, also returning consumed contract nodes and UTF-8
/// text bytes. Counts follow Limits, not serialized JSON size or heap usage.
pub fn read_checked_usage(
  cursor : @decode.Cursor,
  limits : Limits,
) -> Result[(Contract, Int32, Int32), AdmissionError] {
  admit_usage(cursor, limits, true)
}

///|
fn read_budget(limits : Limits) -> Budget {
  {
    nodes: limits.max_nodes,
    scheduled: 1,
    text: limits.max_text_bytes,
    max_depth: limits.max_depth,
  }
}

///|
/// Same checked reader and actual original node/UTF8 budget cells, even after
/// a typed refusal. This is not invocation count, NFC work or total CPU.
pub fn observe_checked_usage(
  cursor : @decode.Cursor,
  limits : Limits,
) -> (Result[(Contract, Int32, Int32), AdmissionError], Int32, Int32) {
  if limits.max_nodes < 0 || limits.max_depth < 0 || limits.max_text_bytes < 0 {
    return (Err(InvalidLimits), 0, 0)
  }
  let budget = read_budget(limits)
  let result = Ok(decode(cursor, limits, true, budget)) catch {
    Abort(issue) => Err(issue)
  }
  (result, limits.max_nodes - budget.nodes, limits.max_text_bytes - budget.text)
}
