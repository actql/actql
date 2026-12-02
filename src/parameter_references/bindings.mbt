///|
#derive(Eq, Debug)
pub(all) enum BindingIssue {
  InvalidLimits
  ForeignDeclarations
  WorkLimit
  MissingValue(String)
}

///|
struct BoundIndex {
  index : Index
  values : @parameter.BoundValues
  selected : Array[@parameter.BoundParameter]
  work : Int32
}

///|
struct PreparedValues {
  values : @parameter.BoundValues
  names : Map[String, @parameter.BoundParameter]
  work : Int32
}

///|
/// Build one reusable name index for an immutable admitted binding set.
pub fn prepare_values(
  values : @parameter.BoundValues,
  max_work~ : Int32,
) -> Result[PreparedValues, BindingIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let n = @parameter.bound_value_count(values)
  if n > max_work {
    return Err(WorkLimit)
  }
  let names : Map[String, @parameter.BoundParameter] = Map([])
  for i in 0..<n {
    let entry = @parameter.bound_value_at(values, i).unwrap()
    names[entry.name] = entry
  }
  Ok({ values, names, work: n, })
}

///|
pub fn prepared_work(value : PreparedValues) -> Int32 {
  value.work
}

///|
pub fn prepared_values(value : PreparedValues) -> @parameter.BoundValues {
  value.values
}

///|
/// Lookup retains the admitted binding owner; it does not establish usage.
pub fn prepared_value_for(
  value : PreparedValues,
  declarations : @parameter.Declarations,
  name : String,
) -> @parameter.BoundParameter? {
  if !physical_equal(@parameter.bound_declarations(value.values), declarations) {
    return None
  }
  value.names.get(name)
}

///|
/// Additional projection work only; preparation is charged by the caller once.
pub fn bind_prepared(
  index : Index,
  prepared : PreparedValues,
  max_work~ : Int32,
) -> Result[BoundIndex, BindingIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let values = prepared.values
  if !physical_equal(index.declarations, @parameter.bound_declarations(values)) {
    return Err(ForeignDeclarations)
  }
  if index.used.length() > max_work {
    return Err(WorkLimit)
  }
  let selected : Array[@parameter.BoundParameter] = []
  for i in index.used {
    let declaration = @parameter.declaration_at(index.declarations, i).unwrap()
    let entry = match prepared.names.get(declaration.name) {
      Some(v) => v
      None => return Err(MissingValue(declaration.name))
    }
    selected.push(entry)
  }
  Ok({ index, values, selected, work: selected.length(), })
}

///|
/// Bind an exact declaration owner to the names selected by this index.
/// Index completeness for a Program remains the enclosing compiler's duty.
pub fn bind_values(
  index : Index,
  values : @parameter.BoundValues,
  max_work~ : Int32,
) -> Result[BoundIndex, BindingIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  if !physical_equal(index.declarations, @parameter.bound_declarations(values)) {
    return Err(ForeignDeclarations)
  }
  let n = @parameter.bound_value_count(values)
  if n > max_work || index.used.length() > max_work - n {
    return Err(WorkLimit)
  }
  let prepared = prepare_values(values, max_work~).unwrap()
  match bind_prepared(index, prepared, max_work=max_work - n) {
    Err(issue) => Err(issue)
    Ok(bound) => Ok({ ..bound, work: n + bound.work, })
  }
}

///|
pub fn bound_index(v : BoundIndex) -> Index {
  v.index
}

///|
pub fn bound_values(v : BoundIndex) -> @parameter.BoundValues {
  v.values
}

///|
pub fn binding_work(v : BoundIndex) -> Int32 {
  v.work
}

///|
pub fn used_value_count(v : BoundIndex) -> Int32 {
  v.selected.length()
}

///|
pub fn used_value_at(
  v : BoundIndex,
  index : Int32,
) -> @parameter.BoundParameter? {
  v.selected.get(index)
}

///|
/// Exact Parameter Values preimage for this index's selected names. Repeated
/// occurrences select one map entry, but remain present in emit_references.
/// This is not a Program/stage/Invocation envelope or an execution wire value.
pub fn emit_used_values(
  v : BoundIndex,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(output)
  @encode.key(output, "values")
  @encode.begin_object(output)
  for entry in v.selected {
    @encode.construction_work_step(output, 1)
    @encode.key(output, entry.name)
    @parameter.emit_value_identity(entry, output)
  }
  @encode.end_object(output)
  @encode.key(output, "version")
  @encode.string_value(output, "actql-parameter-values/0.1")
  @encode.end_object(output)
}
