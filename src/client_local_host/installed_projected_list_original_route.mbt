///|
/// An admitted UTF-16 cursor route with its derived escaped-target bound.
pub struct InstalledHttpListOriginalRoute {
  priv target_bytes : Int32
  priv metadata_limits : Array[String]
  priv row_key : String
}

///|
pub fn installed_http_list_original_route(
  origin : String,
  subject : String,
  objects : Array[(String, Array[String])],
  metadata_limits : Array[String],
  row_key~ : String,
) -> Result[
  InstalledHttpListOriginalRoute,
  InstalledHttpSourceInstallationIssue,
] {
  let mut object_units = 0L
  let mut field_units = 0L
  for (name, columns) in objects {
    object_units = object_units.max(name.length().to_int64())
    let units = columns
      .iter()
      .fold(init=0L, (sum, column) => sum + column.length().to_int64())
    field_units = field_units.max(units)
  }
  let prefix = origin.length().to_int64() +
    subject.length().to_int64() +
    object_units
  // Preserve the installed route's UTF-16 based escaping bound.
  guard @execution.checked_preparation_add_product(prefix, field_units, 1L)
    is Some(units) &&
    @execution.checked_preparation_add_product(1024L, units, 6L) is Some(target) &&
    target < 2147483647L else {
    return Err(Limits)
  }
  Ok({ target_bytes: target.to_int(), metadata_limits, row_key, })
}

///|
pub fn InstalledHttpListOriginalRoute::encode_segment(
  self : Self,
  segment : String,
) -> String? {
  @http.encode_async_query_component(segment, self.target_bytes)
}

///|
priv struct InstalledHttpListOriginalBounds {
  cursor_units : Int32
  row_key : String
  columns : Int32
  name_units : Int32
}

///|
fn InstalledHttpListOriginalBounds::accept_columns(
  self : Self,
  columns : Array[String],
) -> Bool {
  let mut fields = 0
  let mut units = self.name_units
  for column in columns {
    if column == self.row_key {
      continue
    }
    if fields == self.columns || column.length() > units {
      return false
    }
    fields += 1
    units -= column.length()
  }
  true
}

///|
fn installed_http_list_original_route_limits(
  adoption : InstalledHttpSourceAdoption,
  size : InstalledHttpSourceDimensions,
  route : InstalledHttpListOriginalRoute,
) -> Result[
  (InstalledJsonSourceReaderLimits, InstalledHttpListOriginalBounds),
  InstalledHttpSourceInstallationIssue,
] {
  guard adoption.profile.limits(
      route.metadata_limits +
      [
        "maxCursorUnits", "maxRowsWireBytes", "maxRowsWireNodes", "maxRowsWireDepth",
      ],
    )
    is Ok(fields) else {
    return Err(Limits)
  }
  let positive = name => {
    installed_http_source_positive_int(fields, name).filter(value => {
      value < 2147483647
    })
  }
  guard positive("maxCursorUnits") is Some(cursor_units) &&
    positive("maxColumns") is Some(columns) &&
    positive("maxNameUnits") is Some(name_units) &&
    positive("maxRowsWireBytes") is Some(wire_bytes) &&
    positive("maxRowsWireNodes") is Some(wire_nodes) &&
    positive("maxRowsWireDepth") is Some(wire_depth) else {
    return Err(Limits)
  }
  // One UTF-16 unit needs at most three UTF-8 bytes. The original unit limit
  // is still enforced when the token is projected, before URL encoding.
  let cursor_bytes = (3L * cursor_units.to_int64()).min(2147483647L).to_int()
  let limits = installed_declared_http_list_dimensions(
    size,
    cursor_bytes,
    size.value_text_bytes.max(1),
    route.target_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
    size.rows.min(size.page_size),
    false,
    false,
  )
  Ok((limits, { cursor_units, row_key: route.row_key, columns, name_units, }))
}
