///|
struct SortCompletion {
  key : @evidence.KeyedRelation
  appended : Array[@evidence.KeyField]
}

///|
pub fn order_sort_completion(order : LogicalOrder) -> SortCompletion? {
  order.completion
}

///|
pub fn sort_completion_key(c : SortCompletion) -> @evidence.KeyedRelation {
  c.key
}

///|
pub fn sort_completion_count(c : SortCompletion) -> Int32 {
  c.appended.length()
}

///|
/// Appended identity terms are ascending with nulls last, not authored keys.
pub fn sort_completion_field(
  c : SortCompletion,
  index : Int32,
) -> @schema.FieldName? {
  c.appended.get(index).map(field => field.name)
}

///|
/// Only a checked producer's canonical completion carries a positional domain.
pub fn sort_completion_positional_count(
  c : SortCompletion,
  index : Int32,
) -> Int32 {
  c.appended
  .get(index)
  .bind(field => field.positional_identity)
  .map(@carrier.vector_identity_count)
  .unwrap_or(0)
}

///|
fn order_field_key(f : @schema.FieldName) -> String {
  match f {
    Unqualified(n) => "u:" + n
    Qualified(Left, n) => "l:" + n
    Qualified(Right, n) => "r:" + n
  }
}

///|
fn select_order_key(
  b : Budget,
  op : @relation.CheckedOperation,
  keys : @evidence.KeySet?,
) -> @evidence.KeyedRelation? raise Stop {
  guard keys is Some(keys) else { return None }
  let source = @relation.source(op)
  guard @carrier.complete_schema(@evidence.key_set_records(keys)) is Some(input) &&
    physical_equal(input, @relation.input_schema(op)) else {
    fail(source, KeyEvidence(InputContractMismatch))
  }
  let selected = match
    @evidence.select_key(source, keys, CanonicalOrder, {
      max_work: b.work,
      max_name_bytes: b.text,
    }) {
    Ok(v) => v
    Err(e) =>
      raise Stop({
        kind: KeyEvidence(e.kind),
        source,
        path: e.path.copy(),
        span: e.span,
        range: None,
      })
  }
  b.work -= selected.work
  b.text -= selected.name_bytes
  selected.key
}

///|
fn complete_sort(
  b : Budget,
  op : @relation.CheckedOperation,
  keys : @evidence.KeySet?,
) -> SortCompletion? raise Stop {
  guard select_order_key(b, op, keys) is Some(key) else { return None }
  let source = @relation.source(op)
  let lag = @relation.operation(op) == @relation.Lag
  let analytic = @relation.operation(op) == @relation.Analytic
  let partition_count = if lag {
    @relation.lag_partition_count(op)
  } else if analytic {
    @relation.analytic_partition_count(@relation.analytic(op).unwrap())
  } else {
    @relation.top_k_partition_count(op)
  }
  let n = if lag {
    @relation.lag_term_count(op)
  } else if analytic {
    @relation.analytic_term_count(op)
  } else {
    @relation.ranking_term_count(op)
  }
  Some(
    complete_key_order(
      b,
      source,
      key,
      n,
      i => {
        if lag {
          @relation.lag_term_at(op, i)
        } else if analytic {
          @relation.analytic_term_at(op, i)
        } else {
          @relation.ranking_term_at(op, i)
        }
      },
      partition_count~,
      partition_at=i => {
        if lag {
          @relation.lag_partition_at(op, i)
        } else if analytic {
          @relation.analytic_partition_at(@relation.analytic(op).unwrap(), i)
        } else {
          @relation.top_k_partition_at(op, i)
        }
      },
    ),
  )
}

///|
fn complete_key_order(
  b : Budget,
  source : @decode.Cursor,
  key : @evidence.KeyedRelation,
  n : Int32,
  term_at : (Int32) -> @relation.OrderTerm?,
  partition_count~ : Int32 = 0,
  partition_at~ : (Int32) -> @relation.KeyField? = _ => None,
) -> SortCompletion raise Stop {
  let seen : Map[String, Bool] = Map([])
  // Partition terms are fixed within this comparison scope, not extra output
  // ordering terms. Keep their authored order/duplicates on the operation.
  spend(b, source, partition_count)
  for i in 0..<partition_count {
    let field = partition_at(i).unwrap()
    charge(b, source, @schema.reference_name(field.field))
    seen[order_field_key(field.field)] = true
  }
  spend(b, source, n)
  for i in 0..<n {
    let term = term_at(i).unwrap()
    charge(b, term.source, @schema.reference_name(term.field))
    seen[order_field_key(term.field)] = true
  }
  let appended : Array[@evidence.KeyField] = []
  spend(b, source, @evidence.key_field_count(key))
  for i in 0..<@evidence.key_field_count(key) {
    let mut covered = false
    let aliases = @evidence.key_alias_count(key, i)
    spend(b, source, aliases)
    for j in 0..<aliases {
      let field = @evidence.key_alias_at(key, i, j).unwrap().name
      charge(b, source, @schema.reference_name(field))
      if seen.contains(order_field_key(field)) {
        covered = true
      }
    }
    if !covered {
      let field = @evidence.key_field_at(key, i).unwrap()
      charge(b, source, @schema.reference_name(field.name))
      appended.push(field)
    }
  }
  { key, appended, }
}
