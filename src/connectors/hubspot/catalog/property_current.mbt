///|
/// Recheck the original complete observation through its own metadata type.
/// Derived equality includes every PropertyMetadata field, including future
/// additions. Property listing order, labels and unselected transport metadata do not
/// replace the admitted property's meaning. This is not credential/current
/// permission or an acquisition/publication ACK.
pub fn recheck_property_catalog(
  original : PropertyCatalog,
  current : PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, PropertyIssue] {
  guard original.object_type == current.object_type else {
    return Err(ForeignCatalog)
  }
  recheck_property_fields(original, current.properties, max_properties)
}

///|
/// The installed exact path already binds this response to the original object.
pub fn recheck_projected_properties(
  original : PropertyCatalog,
  object : @decode.ObjectView,
  limits : PropertyLimits,
) -> Result[Unit, PropertyIssue] {
  project_property_fields(object, limits.max_properties, limits.max_name_units).bind(properties => {
      recheck_property_fields(original, properties, limits.max_properties)
    },
  )
}

///|
fn recheck_property_fields(
  original : PropertyCatalog,
  current : Array[PropertyMetadata],
  max_properties : Int32,
) -> Result[Unit, PropertyIssue] {
  if max_properties <= 0 {
    return Err(InvalidLimits)
  }
  if original.properties.length() > max_properties ||
    current.length() > max_properties {
    return Err(BudgetExceeded)
  }
  if original.properties.length() != current.length() {
    return Err(ForeignCatalog)
  }
  let by_name : Map[String, PropertyMetadata] = Map([])
  for property in original.properties {
    by_name[property.name] = property
  }
  for property in current {
    guard by_name.get(property.name) is Some(previous) && previous == property else {
      return Err(ForeignCatalog)
    }
  }
  Ok(())
}
