///|
pub let salesforce_query_read_operation : String = "salesforce:query:read"

///|
fn salesforce_scalar_column_source(
  name : String,
  metadata : FieldMetadata,
) -> @list.ColumnSource {
  match metadata.native_type {
    "datetime" => TimestampText([name], project=salesforce_datetime_utc)
    "multipicklist" => SplitText([name], separator=";")
    "double" | "currency" | "percent" => NumberTokenDecimal([name])
    _ => At([name])
  }
}

///|
/// Supply the provider's admitted field names, conversions and envelope.
/// The caller supplies the original output selection and owns continuation.
pub fn salesforce_declared_query_page(
  plan : ReadProjection,
  api_version : String,
) -> @list.ListSpec[Unit]? {
  guard salesforce_query_path(api_version) is Some(path) &&
    plan.fields.any(record_identity_field) else {
    return None
  }
  let columns : Array[@list.Column] = []
  for index, field in plan.fields {
    let name = field.name
    let components = plan.field_components[index]
    let source = if components.is_empty() {
      salesforce_scalar_column_source(name, field)
    } else {
      let children = Map([])
      for (role, component) in components {
        children[role] = salesforce_scalar_column_source(role, component)
      }
      @list.ColumnSource::ObjectFields([name], children)
    }
    columns.push({ name, contract: plan.contracts[index], source, })
  }
  let allowed_fields = read_projection_fields(plan)
  allowed_fields.push("attributes")
  Some({
    resource: plan.resource,
    request: {
      path,
      operation: salesforce_query_read_operation,
      fixed: [("q", plan.soql)],
      size_arg: None,
      cursor_arg: None,
    },
    rows_at: Required(["records"]),
    cursor: TokenAt(["nextRecordsUrl"]),
    columns,
    unique_key: Some("Id"),
    errors: Map([]),
    envelope_fields: None,
    check_page: Some((_, object) => {
      guard salesforce_query_page_header(object) is Ok((done, _)) else {
        return Err(InvalidResponse)
      }
      match salesforce_query_page_locator(object, done) {
        Ok(None) => Ok(())
        Ok(Some(locator)) if query_page_locator_valid(locator, path) => Ok(())
        _ => Err(InvalidCursor)
      }
    }),
    check_row: Some(row => {
      if @decode.object_has_only_fields(row, allowed_fields) {
        Ok(())
      } else {
        Err(InvalidResponse)
      }
    }),
  })
}
