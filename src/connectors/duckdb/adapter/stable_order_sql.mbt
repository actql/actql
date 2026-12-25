///|
priv struct NativeStableOrderTerm {
  field : String
  descending : Bool
  nulls_first : Bool
  text : Bool
}

///|
fn native_stable_order_term(
  kernel : @lower.PreparedKernel,
  index : Int32,
  schema : @schema.Schema,
) -> Result[NativeStableOrderTerm, NativeQueryIssue] {
  guard @lower.kernel_sort_term_at(kernel, index)
    is Some((@schema.Unqualified(field), descending, nulls_first)) &&
    @schema.lookup(schema, @schema.Unqualified(field)) is Some(contract) else {
    return Err(UnsupportedField)
  }
  let text = contract.shape is @contract.Text(_)
  if !text && !(contract.shape is @contract.Number) {
    return Err(UnsupportedField)
  }
  Ok({ field, descending, nulls_first, text, })
}

///|
fn emit_native_stable_order_term(
  sql : SqlText,
  term : NativeStableOrderTerm,
  source_alias : String,
  column : String,
) -> Unit raise SqlFailure {
  if term.text {
    emit_utf16_order_key_from(sql, source_alias, column)
  } else {
    physical_input_identifier(sql, source_alias, column)
  }
  sql_text(sql, if term.descending { " DESC" } else { " ASC" })
  sql_text(sql, if term.nulls_first { " NULLS FIRST" } else { " NULLS LAST" })
}
