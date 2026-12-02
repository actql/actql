///|
/// Policy output only, not proof that its inputs belong to a checked pipeline.
#derive(Eq, Debug)
pub(all) enum Strategy {
  Authored
  Inherited
  CandidateKey
  ProjectedFields
}

///|
pub(all) struct AuthoredTerm {
  field : String
  direction : @order.Direction
  nulls : @order.NullPlacement
  source : @decode.Cursor
}

///|
pub struct Term {
  field : @schema.FieldName
  direction : @order.Direction
  nulls : @order.NullPlacement
  authored : Bool
}

///|
pub struct Decision[T] {
  strategy : Strategy
  terms : Array[Term]
  inherited : T?
  key : @evidence.KeyedRelation?
  work : Int32
  text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum IssueKind {
  InvalidLimits
  InvalidInput
  BudgetExceeded
  UnresolvedOrder
}

///|
pub struct Issue {
  kind : IssueKind
  source : @decode.Cursor
}

///|
priv suberror Stop {
  Stop(Issue)
}

///|
priv struct Budget {
  mut work : Int32
  mut text : Int32
}

///|
fn[T] fail(source : @decode.Cursor, kind : IssueKind) -> T raise Stop {
  raise Stop({ source, kind, })
}

///|
fn spend(
  b : Budget,
  source : @decode.Cursor,
  amount : Int32,
) -> Unit raise Stop {
  if amount < 0 || amount > b.work {
    fail(source, BudgetExceeded)
  }
  b.work -= amount
}

///|
fn charge(
  b : Budget,
  source : @decode.Cursor,
  value : String,
) -> Unit raise Stop {
  match @scalar.admit_utf8_length(value, b.text) {
    Ok(n) => b.text -= n
    Err(_) => fail(source, BudgetExceeded)
  }
}

///|
/// A bounded policy resolution. Pending order is not permission to consume rows.
pub struct Resolution[T] {
  decision : Decision[T]?
  pending : @decode.Cursor?
  work : Int32
  text_bytes : Int32
}

///|
/// Derive a conditional policy plan from supplied, previously admitted facts.
/// Only the owning checker may bind this plan to authoritative source evidence.
pub fn[T] decide(
  source : @decode.Cursor,
  input : @schema.Schema,
  output : @schema.Schema,
  selected_fields : Array[String],
  authored_order : Array[AuthoredTerm]?,
  keys : @evidence.KeySet?,
  prior_order : T?,
  max_work~ : Int32,
  max_text_bytes~ : Int32,
) -> Result[Decision[T], Issue] {
  match
    resolve(
      source,
      input,
      output,
      selected_fields,
      authored_order,
      keys,
      prior_order,
      max_work~,
      max_text_bytes~,
    ) {
    Err(issue) => Err(issue)
    Ok(resolved) =>
      match resolved.decision {
        Some(decision) => Ok(decision)
        None =>
          Err({ kind: UnresolvedOrder, source: resolved.pending.unwrap(), })
      }
  }
}

///|
/// Resolve the same policy while retaining an unavailable order as an obligation.
/// Only the owning checker may bind this plan to authoritative source evidence.
pub fn[T] resolve(
  source : @decode.Cursor,
  input : @schema.Schema,
  output : @schema.Schema,
  selected_fields : Array[String],
  authored_order : Array[AuthoredTerm]?,
  keys : @evidence.KeySet?,
  prior_order : T?,
  max_work~ : Int32,
  max_text_bytes~ : Int32,
) -> Result[Resolution[T], Issue] {
  try {
    if max_work < 0 || max_text_bytes < 0 {
      fail(source, InvalidLimits)
    }
    let b : Budget = { work: max_work, text: max_text_bytes, }
    spend(b, source, 1)
    let mut inherited = if authored_order is None { prior_order } else { None }
    let terms : Array[Term] = []
    let mut selected : @evidence.KeyedRelation? = None
    let strategy = if inherited is Some(_) {
      Inherited
    } else {
      if keys is Some(keys) {
        let selection = match
          @evidence.select_key(source, keys, CanonicalOrder, {
            max_work: b.work,
            max_name_bytes: b.text,
          }) {
          Ok(v) => v
          Err(_) => fail(source, BudgetExceeded)
        }
        b.work -= selection.work
        b.text -= selection.name_bytes
        selected = selection.key
      }
      let seen : Map[String, Bool] = Map([])
      if authored_order is Some(authored) {
        let fields : Map[String, @schema.FieldName] = Map([])
        spend(b, source, @schema.field_count(input))
        for i in 0..<@schema.field_count(input) {
          let field = @schema.field_at(input, i).unwrap().name
          let name = @schema.reference_name(field)
          charge(b, source, name)
          fields[name] = field
        }
        spend(b, source, authored.length())
        for term in authored {
          let resolved_field = match fields.get(term.field) {
            Some(f) => f
            None => fail(term.source, InvalidInput)
          }
          charge(b, term.source, term.field)
          seen[field_key(resolved_field)] = true
          terms.push({
            field: resolved_field,
            direction: term.direction,
            nulls: term.nulls,
            authored: true,
          })
        }
        // Authored order takes priority: never replace it with projected-field
        // fallback or inherited order when its ties remain unresolved.
        if selected is None {
          inherited = prior_order
          if inherited is None {
            return Ok({
              decision: None,
              pending: Some(source),
              work: max_work - b.work,
              text_bytes: max_text_bytes - b.text,
            })
          }
        }
      }
      if selected is Some(key) {
        spend(b, source, @evidence.key_field_count(key))
        for i in 0..<@evidence.key_field_count(key) {
          let mut covered = false
          let n = @evidence.key_alias_count(key, i)
          spend(b, source, n)
          for j in 0..<n {
            let field = @evidence.key_alias_at(key, i, j).unwrap().name
            let name = @schema.reference_name(field)
            charge(b, source, name)
            if seen.contains(field_key(field)) {
              covered = true
            }
          }
          if !covered {
            let field = @evidence.key_field_at(key, i).unwrap().name
            charge(b, source, @schema.reference_name(field))
            terms.push({ field, direction: Asc, nulls: Last, authored: false, })
          }
        }
        if authored_order is Some(_) {
          Authored
        } else {
          CandidateKey
        }
      } else if authored_order is Some(_) {
        // The authored terms are primary; the retained sequence breaks ties
        // under stable sorting, without becoming a replacement order.
        Authored
      } else {
        spend(b, source, @schema.field_count(output))
        let projected : Map[String, @schema.Field] = Map([])
        for i in 0..<@schema.field_count(output) {
          let field = @schema.field_at(output, i).unwrap()
          let name = @schema.reference_name(field.name)
          charge(b, source, name)
          projected[name] = field
        }
        spend(b, source, selected_fields.length())
        for name in selected_fields {
          let field = match projected.get(name) {
            Some(f) => f
            None => fail(source, InvalidInput)
          }
          match field.contract.shape {
            Text(_)
            | Number
            | Boolean
            | Decimal(..)
            | Date
            | Timestamp
            | Signed64
            | ResourceRef(..)
            | ContentRef(..) => ()
            _ =>
              return Ok({
                decision: None,
                pending: Some(source),
                work: max_work - b.work,
                text_bytes: max_text_bytes - b.text,
              })
          }
          charge(b, source, @schema.reference_name(field.name))
          terms.push({
            field: field.name,
            direction: Asc,
            nulls: Last,
            authored: false,
          })
        }
        ProjectedFields
      }
    }
    let decision = {
      strategy,
      terms,
      inherited,
      key: selected,
      work: max_work - b.work,
      text_bytes: max_text_bytes - b.text,
    }
    Ok({
      decision: Some(decision),
      pending: None,
      work: decision.work,
      text_bytes: decision.text_bytes,
    })
  } catch {
    Stop(e) => Err(e)
  }
}

///|
fn field_key(field : @schema.FieldName) -> String {
  match field {
    Unqualified(name) => "u:" + name
    Qualified(Left, name) => "l:" + name
    Qualified(Right, name) => "r:" + name
  }
}
