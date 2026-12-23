///|
pub(all) struct InstalledJsonSourceReaderLimits {
  response_bytes : Int32
  total_response_bytes : Int64
  response_nodes : Int32
  response_depth : Int32
  page_rows : Int32
  max_rows : Int32
  quoted_responses : Int32
  page_size : Int32
  cursor_bytes : Int64
  identity_bytes : Int32
  target_bytes : Int32
  value_nodes : Int32
  value_text_bytes : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
}

///|
pub struct InstalledJsonSourceReaderPolicy {
  limits : InstalledJsonSourceReaderLimits
  columns : Int32
  catalog_fields : Int32
  name_bytes : Int32
  members : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
  secret_bytes : Int32
}

///|
fn InstalledJsonSourceReaderLimits::legacy_fields(self : Self) -> Array[Int32] {
  [
    self.response_bytes,
    self.total_response_bytes.to_int(),
    self.response_nodes,
    self.response_depth,
    self.page_rows,
    self.max_rows,
    self.quoted_responses,
    self.page_size,
    self.cursor_bytes.to_int(),
    self.identity_bytes,
    self.target_bytes,
    self.value_nodes,
    self.value_text_bytes,
    self.wire_bytes,
    self.wire_nodes,
    self.wire_depth,
  ]
}

///|
fn InstalledJsonSourceReaderLimits::from_legacy_fields(
  fields : Array[Int32],
) -> Self? {
  guard fields
    is [
      response_bytes,
      total_response_bytes,
      response_nodes,
      response_depth,
      page_rows,
      max_rows,
      quoted_responses,
      page_size,
      cursor_bytes,
      identity_bytes,
      target_bytes,
      value_nodes,
      value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
    ] else {
    return None
  }
  Some({
    response_bytes,
    total_response_bytes: total_response_bytes.to_int64(),
    response_nodes,
    response_depth,
    page_rows,
    max_rows,
    quoted_responses,
    page_size,
    cursor_bytes: cursor_bytes.to_int64(),
    identity_bytes,
    target_bytes,
    value_nodes,
    value_text_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
  })
}

///|
fn InstalledJsonSourceReaderLimits::positive(self : Self) -> Bool {
  self.response_bytes > 0 &&
  self.total_response_bytes > 0L &&
  self.response_nodes > 0 &&
  self.response_depth > 0 &&
  self.page_rows > 0 &&
  self.max_rows > 0 &&
  self.quoted_responses > 0 &&
  self.page_size > 0 &&
  self.cursor_bytes > 0L &&
  self.identity_bytes > 0 &&
  self.target_bytes > 0 &&
  self.value_nodes > 0 &&
  self.value_text_bytes > 0 &&
  self.wire_bytes > 0 &&
  self.wire_nodes > 0 &&
  self.wire_depth > 0
}

///|
fn InstalledJsonSourceReaderLimits::within(self : Self, max : Self) -> Bool {
  self.response_bytes <= max.response_bytes &&
  self.total_response_bytes <= max.total_response_bytes &&
  self.response_nodes <= max.response_nodes &&
  self.response_depth <= max.response_depth &&
  self.page_rows <= max.page_rows &&
  self.max_rows <= max.max_rows &&
  self.quoted_responses <= max.quoted_responses &&
  self.page_size <= max.page_size &&
  self.cursor_bytes <= max.cursor_bytes &&
  self.identity_bytes <= max.identity_bytes &&
  self.target_bytes <= max.target_bytes &&
  self.value_nodes <= max.value_nodes &&
  self.value_text_bytes <= max.value_text_bytes &&
  self.wire_bytes <= max.wire_bytes &&
  self.wire_nodes <= max.wire_nodes &&
  self.wire_depth <= max.wire_depth
}

///|
/// The selected standard JSON Source implementation's codec rejection bounds.
/// Metadata responses are declared by the installed sequence; the checked
/// original Run still owns real attempts, transfer and preparation admission.
/// The URI bound covers percent-encoded object, field and cursor text plus
/// the original origin and fixed path/query syntax. It grants no HTTP use.
pub fn installed_json_source_reader_policy(
  metadata_responses : Int32,
  origin_units : Int32,
) -> InstalledJsonSourceReaderPolicy? {
  if metadata_responses < 0 || origin_units < 0 {
    return None
  }
  let effect = @publication_host.client_standard_effect_computation_limits()
  let program = effect.program
  let values = @publication_host.client_standard_values_sequence_limits()
  let columns = values.max_cells / values.max_rows
  let max_response_bytes = program.checking.compilation.policy.bytes
  let pointer_units = program.checking.compilation.traversal.pointer_units
  let requests = values.max_rows.to_int64() + metadata_responses.to_int64()
  // The existing Site issuer's finite use law, not a whole-Run budget.
  if requests > 10000L {
    return None
  }
  let total = requests * max_response_bytes.to_int64()
  let cursor_bytes = 4L * pointer_units.to_int64()
  let target = origin_units.to_int64() +
    9L * (2L * values.max_name_bytes.to_int64() + pointer_units.to_int64()) +
    3L * columns.to_int64() +
    128L
  if total > 2147483647L || cursor_bytes > 2147483647L || target > 2147483647L {
    return None
  }
  Some({
    limits: {
      response_bytes: max_response_bytes,
      total_response_bytes: total,
      response_nodes: effect.effects.max_admission_nodes,
      response_depth: effect.effects.max_admission_depth,
      page_rows: values.max_rows,
      max_rows: values.max_rows,
      quoted_responses: requests.to_int(),
      page_size: values.max_rows,
      cursor_bytes,
      identity_bytes: program.checking.compilation.values.text_bytes,
      target_bytes: target.to_int(),
      value_nodes: values.expressions.max_literal_nodes,
      value_text_bytes: program.checking.compilation.values.text_bytes,
      wire_bytes: program.checking.compilation.artifacts.bytes,
      wire_nodes: effect.effects.max_admission_nodes,
      wire_depth: program.checking.compilation.values.depth,
    },
    columns,
    catalog_fields: values.max_cells,
    name_bytes: values.max_name_bytes,
    members: effect.max_members,
    declaration_bytes: program.checking.compilation.artifacts.bytes,
    declaration_nodes: effect.effects.max_admission_nodes,
    secret_bytes: program.checking.input.tree.max_string_bytes,
  })
}

///|
pub fn installed_json_source_reader_profile(
  metadata_responses : Int32,
  origin_units : Int32,
) -> Array[Int32]? {
  installed_json_source_reader_policy(metadata_responses, origin_units).map(policy => {
    policy.limits.legacy_fields() +
    [
      policy.columns,
      policy.catalog_fields,
      policy.name_bytes,
      policy.members,
      policy.declaration_bytes,
      policy.declaration_nodes,
      policy.secret_bytes,
    ]
  })
}

///|
pub fn installed_http_source_positive_int(
  fields : @decode.ObjectView,
  name : String,
) -> Int32? {
  guard @decode.required(fields, name).bind(@decode.int32) is Ok(value) &&
    value > 0 else {
    return None
  }
  Some(value)
}

///|
pub(all) struct InstalledHttpSourceFollowupSizing {
  max_children_per_page : Int32
  max_body_bytes : Int32
}

///|
pub(all) struct InstalledHttpSourceReaderSizing {
  limits : InstalledJsonSourceReaderLimits
  columns : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
  secret_bytes : Int32
  max_pages : Int32
  max_responses : Int32
  followups : InstalledHttpSourceFollowupSizing?
}

///|
pub struct InstalledHttpSourceReaderPlan {
  capacity : @execution.ExecutionCapacity
  input_limits : @row_source_host.RowInputLimits
  bounds : InstalledHttpSourceReadBounds
}

///|
pub fn InstalledJsonSourceReaderPolicy::plan(
  self : Self,
  sizing : InstalledHttpSourceReaderSizing,
) -> Result[InstalledHttpSourceReaderPlan, InstalledHttpSourceInstallationIssue] {
  let { limits, columns, secret_bytes, .. } = sizing
  guard limits.within(self.limits) &&
    sizing.columns <= self.columns &&
    sizing.declaration_bytes <= self.declaration_bytes &&
    sizing.declaration_nodes <= self.declaration_nodes &&
    secret_bytes <= self.secret_bytes &&
    secret_bytes <=
    @publication_host.client_standard_program_preparation_limits().checking.input.tree.max_string_bytes else {
    return Err(Limits)
  }
  let capacity = match sizing.followups {
    None =>
      installed_json_source_reader_capacity_for_limits(
        limits, columns, secret_bytes, installed_source_response_workspace,
      )
    Some(followups) =>
      installed_followup_source_reader_capacity(
        limits,
        columns,
        secret_bytes,
        followups.max_children_per_page,
        followups.max_body_bytes,
      )
  }
  guard capacity is Some(capacity) else { return Err(Limits) }
  let input_limits = installed_row_input_policy(
    limits.max_rows,
    limits.response_bytes,
    limits.response_nodes,
    limits.response_depth,
    limits.page_rows,
  )
  Ok({
    capacity,
    input_limits,
    bounds: {
      page: input_limits.page,
      max_rows: limits.max_rows,
      max_pages: sizing.max_pages,
      max_responses: sizing.max_responses,
      transfer_bytes: limits.total_response_bytes,
      execution_bytes: limits.response_bytes.to_int64(),
    },
  })
}
