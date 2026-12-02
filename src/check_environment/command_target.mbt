///|
#derive(Eq, Debug)
pub(all) enum CommandTargetIssue {
  InvalidLimit
  WorkLimit
  MissingCommand(String)
  InvalidCommand(String)
}

///|
pub struct CommandTarget {
  catalog : Catalog
  item : Member
  command_id : String
  contract_cid : String
  resource_kind : String
  work : Int32
}

///|
pub fn command_target_catalog(value : CommandTarget) -> Catalog {
  value.catalog
}

///|
pub fn command_target_member(value : CommandTarget) -> Member {
  value.item
}

///|
pub fn command_target_id(value : CommandTarget) -> String {
  value.command_id
}

///|
/// The self identity checked by Catalog admission, excluding its CID field.
/// The Environment member identity instead hashes the complete envelope.
pub fn command_target_cid(value : CommandTarget) -> String {
  value.contract_cid
}

///|
pub fn command_target_resource_kind(value : CommandTarget) -> String {
  value.resource_kind
}

///|
pub fn command_target_work(value : CommandTarget) -> Int32 {
  value.work
}

///|
/// Select the exact Command Contract inside an identity-checked Catalog.
/// This admits only the target ResourceRef kind. Input, permission, recovery,
/// current authority, and execution admission remain separate obligations.
pub fn select_command_target(
  contents : CatalogContents,
  reference : String,
  max_work : Int32,
) -> Result[CommandTarget, CommandTargetIssue] {
  select_command_target_parts(contents, reference, max_work, false).map(v => v.0)
}

///|
// Both public selections keep the exact same original Command/Catalog walk.
// The legacy field/STORE entry does not silently accept a published mode.
fn select_command_target_parts(
  contents : CatalogContents,
  reference : String,
  max_work : Int32,
  published : Bool,
) -> Result[(CommandTarget, @decode.Cursor?), CommandTargetIssue] {
  if max_work < 0 {
    return Err(InvalidLimit)
  }
  let mut remaining = max_work
  for catalog in contents.entries {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    for item in catalog.commands {
      if remaining == 0 {
        return Err(WorkLimit)
      }
      remaining -= 1
      let root = member_body(item)
      let object = @decode.open_object(root).unwrap()
      let command = match @decode.lookup(object, "command_id") {
        Some(value) =>
          match @decode.text(value) {
            Ok(value) => value
            Err(_) => return Err(InvalidCommand(reference))
          }
        None => return Err(InvalidCommand(reference))
      }
      if command != reference {
        continue
      }
      let contract_cid = match @decode.lookup(object, "contract_cid") {
        Some(value) =>
          match @decode.text(value) {
            Ok(value) => value
            Err(_) => return Err(InvalidCommand(reference))
          }
        None => return Err(InvalidCommand(reference))
      }
      let target = match @decode.lookup(object, "target") {
        Some(value) => value
        None => return Err(InvalidCommand(reference))
      }
      let target = match
        @decode.closed_object(
          target,
          if published {
            ["resource_kind", "cardinality", "max_items", "binding"]
          } else {
            ["resource_kind", "cardinality", "max_items"]
          },
        ) {
        Ok(value) => value
        Err(_) => return Err(InvalidCommand(reference))
      }
      let kind = match @decode.lookup(target, "resource_kind") {
        Some(value) =>
          match @decode.text(value) {
            Ok(value) if !value.is_empty() => value
            _ => return Err(InvalidCommand(reference))
          }
        None => return Err(InvalidCommand(reference))
      }
      let cardinality = match @decode.lookup(target, "cardinality") {
        Some(value) =>
          match @decode.text(value) {
            Ok(value) => value
            Err(_) => return Err(InvalidCommand(reference))
          }
        None => return Err(InvalidCommand(reference))
      }
      if cardinality != "single" && cardinality != "bounded_many" {
        return Err(InvalidCommand(reference))
      }
      if @decode.lookup(target, "max_items") is Some(value) {
        match @decode.safe_integer(value) {
          Ok(n) if n > 0L => ()
          _ => return Err(InvalidCommand(reference))
        }
      }
      return Ok(
        (
          {
            catalog,
            item,
            command_id: command,
            contract_cid,
            resource_kind: kind,
            work: max_work - remaining,
          },
          @decode.lookup(target, "binding"),
        ),
      )
    }
  }
  Err(MissingCommand(reference))
}
