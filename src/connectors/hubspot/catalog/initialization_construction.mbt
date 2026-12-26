///|
fn PropertyLimits::catalog_limits(
  self : PropertyLimits,
) -> @installed_effect.CatalogLimits {
  {
    max_bytes: self.max_bytes,
    max_nodes: self.max_nodes,
    max_depth: self.max_depth,
    max_fields: self.max_properties,
    max_name_units: self.max_name_units,
  }
}

///|
/// Account response projection/recheck and its fixed native JSON export. Input
/// Bytes/base64 comparison are included; credential/physical Site are not.
pub fn account_initialization_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  portal_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.numeric_identity_capacity(
    body_bytes,
    encoded_units,
    portal_units,
    max_bytes,
    max_nodes,
    max_depth,
    retain_identity=false,
  )
}

///|
/// ProjectProperties + names snapshot + ObjectSchemaWire for ONE original
/// properties body. Aggregate options belong to its input N, not F*N. The
/// native catalog stays in the provider runtime; only its schema DATA crosses
/// to the separately funded common declaration restore. No parse occurs here.
pub fn object_initialization_construction_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  object_units : Int32,
  limits : PropertyLimits,
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_schema_nodes : Int32,
  max_schema_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.option_schema_capacity(
    body_bytes,
    encoded_units,
    object_units,
    limits.catalog_limits(),
    max_columns,
    max_name_bytes,
    max_schema_bytes,
    max_schema_nodes,
    max_schema_depth,
  )
}
