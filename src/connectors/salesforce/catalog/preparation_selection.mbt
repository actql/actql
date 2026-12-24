///|
// A finite explicitly selected installation original, not metadata evidence,
// a secret, an issuer decision or a permission inferred from a CLI flag.
pub(all) struct SalesforcePreparationSelection {
  connection_revision : String
  connector_registration : String
  connector_revision : String
  environment : String
  namespace_id : String
  org_id : String
  resource_origin : String
}

///|
pub(all) enum SalesforcePreparationSelectionIssue {
  InvalidSelection
}

///|
priv suberror InvalidPreparationSelection {
  InvalidPreparationSelection
}

///|
fn[T] preparation_decoded(
  value : Result[T, @decode.Issue],
) -> T raise InvalidPreparationSelection {
  match value {
    Ok(value) => value
    Err(_) => raise InvalidPreparationSelection
  }
}

///|
fn preparation_field(
  object : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise InvalidPreparationSelection {
  preparation_decoded(@decode.required(object, name))
}

///|
fn preparation_text(
  object : @decode.ObjectView,
  name : String,
  limit : Int32,
) -> String raise InvalidPreparationSelection {
  let value = preparation_decoded(@decode.text(preparation_field(object, name)))
  guard !value.is_empty() && value.length() <= limit && !value.contains("\u{0}") else {
    raise InvalidPreparationSelection
  }
  value
}

///|
// Reuse the bounded value-preserving Local setting decoder. The public
// identity of this file never authorizes its installation or protected I/O.
pub fn admit_salesforce_preparation_selection(
  text : String,
) -> Result[SalesforcePreparationSelection, SalesforcePreparationSelectionIssue] {
  try {
    let node = match
      @source.parse_json_bytes_preserving(@utf8.encode(text), {
        max_input_bytes: 8192,
        max_nodes: 32,
        max_depth: 4,
      }) {
      Ok(value) => value
      Err(_) => return Err(InvalidSelection)
    }
    let cursor = preparation_decoded(
      @decode.admit(node, {
        max_nodes: 32,
        max_depth: 4,
        max_string_bytes: 2048,
        max_total_string_bytes: 4096,
      }),
    )
    let root = preparation_decoded(
      @decode.closed_object(cursor, ["version", "native"]),
    )
    if preparation_text(root, "version", 32) != "actql-config/0.1" {
      return Err(InvalidSelection)
    }
    let native = preparation_decoded(
      @decode.closed_object(preparation_field(root, "native"), ["salesforce"]),
    )
    let fields = preparation_decoded(
      @decode.closed_object(preparation_field(native, "salesforce"), [
        "connection_revision", "connector_registration", "connector_revision", "environment",
        "namespace_id", "org_id", "resource_origin",
      ]),
    )
    let selection : SalesforcePreparationSelection = {
      connection_revision: preparation_text(fields, "connection_revision", 512),
      connector_registration: preparation_text(
        fields, "connector_registration", 512,
      ),
      connector_revision: preparation_text(fields, "connector_revision", 512),
      environment: preparation_text(fields, "environment", 512),
      namespace_id: preparation_text(fields, "namespace_id", 512),
      org_id: preparation_text(fields, "org_id", 18),
      resource_origin: preparation_text(fields, "resource_origin", 2048),
    }
    if selection.connector_registration != "salesforce" ||
      salesforce_implementation(selection.connector_revision) is None ||
      !selection.resource_origin.has_prefix("https://") ||
      selection.resource_origin.length() <= 8 ||
      selection.resource_origin[8:].contains("/") ||
      selection.resource_origin.contains("@") ||
      selection.resource_origin.contains(" ") ||
      selection.resource_origin.contains("\r") ||
      selection.resource_origin.contains("\n") ||
      selection.resource_origin.contains("\t") ||
      selection.resource_origin.contains("?") ||
      selection.resource_origin.contains("#") {
      return Err(InvalidSelection)
    }
    Ok(selection)
  } catch {
    InvalidPreparationSelection => Err(InvalidSelection)
  }
}
