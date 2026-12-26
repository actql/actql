///|
#external
priv type InstalledSelectedRowsPort

///|
#external
priv type InstalledSelectedRowsReference

///|
#external
priv type InstalledSelectedRowsSnapshot

///|
extern "js" fn installed_selected_rows_reference(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
) -> InstalledSelectedRowsReference =
  #| (namespaceId, authorityScopeCid, runDefinitionCid) =>
  #|   ({namespaceId, authorityScopeCid, runDefinitionCid})

///|
extern "js" fn installed_selected_rows_snapshot(
  original : InstalledSelectedRowsReference,
  returned_rows : Double,
) -> InstalledSelectedRowsSnapshot =
  #| (ref, returnedRows) => ({ref, attributes: {
  #|   'actql.rows.selection': 'run-definition',
  #|   'actql.rows.kind': 'run',
  #|   'actql.rows.returned': returnedRows,
  #|   'actql.rows.coverage': 'selected-returned',
  #| }})

///|
extern "js" fn absent_installed_selected_rows_reference() -> InstalledSelectedRowsReference = "() => undefined"

///|
extern "js" fn absent_installed_selected_rows_snapshot() -> InstalledSelectedRowsSnapshot = "() => undefined"

///|
extern "js" fn installed_selected_rows_port(
  record : (String, String, String, Int32) -> Bool,
  reference : () -> InstalledSelectedRowsReference,
  snapshot : () -> InstalledSelectedRowsSnapshot,
) -> InstalledSelectedRowsPort = "(record, reference, snapshot) => ({record, reference, snapshot})"

///|
fn open_installed_selected_rows() -> InstalledSelectedRowsPort {
  let rows = @observation.selected_run_rows()
  let project_reference = (original : (String, String, String)?) => {
    match original {
      Some((namespace_id, scope, definition)) =>
        installed_selected_rows_reference(namespace_id, scope, definition)
      None => absent_installed_selected_rows_reference()
    }
  }
  installed_selected_rows_port(
    (namespace_id, scope, definition, returned_rows) => {
      rows.record((namespace_id, scope, definition), returned_rows.to_int64())
    },
    () => {
      match rows.observation() {
        Some(observed) => project_reference(observed.original)
        None => absent_installed_selected_rows_reference()
      }
    },
    () => {
      match rows.observation() {
        Some(observed) =>
          installed_selected_rows_snapshot(
            project_reference(observed.original),
            observed.returned_rows.to_double(),
          )
        None => absent_installed_selected_rows_snapshot()
      }
    },
  )
}
