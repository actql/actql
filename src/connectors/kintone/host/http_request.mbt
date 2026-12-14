///|
pub(all) enum KintoneHttpRoute {
  FormRead
  RecordsRead
  TargetRead
  CreateRecord
  UpdateRecord
  DeleteRecord
}

///|
pub(all) struct KintoneHttpTarget {
  operation : String
  verb : @io.Method
  path : String
  method_override : String?
}

///|
pub fn kintone_http_route(operation : String) -> KintoneHttpRoute? {
  match operation {
    "kintone:form:read" => Some(FormRead)
    "kintone:records:read" => Some(RecordsRead)
    "kintone:records:target-read" => Some(TargetRead)
    "kintone:records:create" => Some(CreateRecord)
    "kintone:records:update" => Some(UpdateRecord)
    "kintone:records:delete" => Some(DeleteRecord)
    _ => None
  }
}

///|
pub fn kintone_http_target(
  route : KintoneHttpRoute,
  guest_space : String?,
) -> KintoneHttpTarget {
  let prefix = match guest_space {
    Some(guest) => "/k/guest/" + guest + "/v1/"
    None => "/k/v1/"
  }
  let (operation, verb, resource, method_override) = match route {
    FormRead =>
      ("kintone:form:read", @io.Post, "app/form/fields.json", Some("GET"))
    RecordsRead =>
      ("kintone:records:read", @io.Post, "records.json", Some("GET"))
    TargetRead =>
      ("kintone:records:target-read", @io.Post, "records.json", Some("GET"))
    CreateRecord => ("kintone:records:create", @io.Post, "records.json", None)
    UpdateRecord => ("kintone:records:update", @io.Put, "records.json", None)
    DeleteRecord =>
      ("kintone:records:delete", @io.Post, "records.json", Some("DELETE"))
  }
  { operation, verb, path: prefix + resource, method_override, }
}

///|
pub fn kintone_http_scope_matches(
  target : KintoneHttpTarget,
  expected_origin : String,
  origin : String?,
  registration : String?,
  operation : String?,
) -> Bool {
  origin == Some(expected_origin) &&
  registration == Some("kintone") &&
  operation == Some(target.operation)
}
