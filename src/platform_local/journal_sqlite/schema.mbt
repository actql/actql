///|
pub fn LocalJournalSqlite::observe_schema(
  self : LocalJournalSqlite,
  schema : @host.ClientJournalPhysicalSchema,
) -> Result[Int32, LocalJournalSqliteIssue] {
  let definitions = @batch.local_sqlite_catalog("combined").definitions
  match schema {
    @host.SubmittedNameSchema => self.observe_submitted_name_schema(definitions)
    @host.RunDefinitionSchema | @host.ReadEvidenceSchema => {
      let name = match schema {
        @host.RunDefinitionSchema => "actql_client_run_definition_unique"
        _ => "actql_client_read_evidence_request"
      }
      guard catalog_entry(definitions, name) is Some(expected) else {
        return Err(ProfileUnavailable)
      }
      self.with_statement(
        "SELECT type, tbl_name, sql FROM main.sqlite_schema WHERE name = ?1 COLLATE NOCASE",
        [journal_text(name)],
        statement => {
          match self.step_row(statement) {
            Ok(false) => return Ok(0)
            Err(issue) => return Err(issue)
            Ok(true) => ()
          }
          guard catalog_column(statement, 0, expected.kind) &&
            catalog_column(statement, 1, expected.table) &&
            catalog_column(statement, 2, expected.ddl) else {
            return Err(ProfileUnavailable)
          }
          self
          .step_row(statement)
          .bind(extra => if extra { Err(ProfileUnavailable) } else { Ok(1) })
        },
      )
    }
  }
}

///|
fn catalog_column(
  statement : @sqlite.Statement,
  column : Int32,
  text : String,
) -> Bool {
  statement.column(column) is @sqlite.Text(value) && value == @utf8.encode(text)
}

///|
fn LocalJournalSqlite::observe_submitted_name_schema(
  self : LocalJournalSqlite,
  catalog : Array[@batch.SqliteCatalogEntry],
) -> Result[Int32, LocalJournalSqliteIssue] {
  let names = ["actql_submission_names_delete", "actql_submission_names_insert"]
  self
  .with_statement(
    "SELECT name, sql FROM main.sqlite_schema WHERE type = 'trigger' AND tbl_name = 'actql_records' ORDER BY name COLLATE BINARY",
    [],
    statement => {
      let mut names_seen = 0
      while true {
        match self.step_row(statement) {
          Ok(false) => break
          Err(issue) => return Err(issue)
          Ok(true) => ()
        }
        guard statement.column(0) is @sqlite.Text(raw_name) else {
          return Err(ProfileUnavailable)
        }
        let name = @utf8.decode(raw_name[:]) catch {
          _ => return Err(ProfileUnavailable)
        }
        guard catalog_entry(catalog, name) is Some(entry) &&
          entry.kind == "trigger" &&
          entry.table == "actql_records" &&
          catalog_column(statement, 1, entry.ddl) else {
          return Err(ProfileUnavailable)
        }
        if name == "actql_client_effect_run_explanation_delete" {
          continue
        }
        guard names_seen < names.length() && name == names[names_seen] else {
          return Err(ProfileUnavailable)
        }
        names_seen += 1
      }
      if names_seen == 0 {
        Ok(0)
      } else if names_seen == names.length() {
        Ok(1)
      } else {
        Err(ProfileUnavailable)
      }
    },
  )
  .bind(status => {
    if status == 0 {
      return Ok(0)
    }
    self.with_statement(
      "SELECT 1 FROM main.actql_records WHERE namespace = 'client_submission_name_custody' AND record_key NOT IN ('issued','retained') LIMIT 1",
      [],
      statement => {
        self
        .step_row(statement)
        .bind(extra => if extra { Err(ProfileUnavailable) } else { Ok(1) })
      },
    )
  })
}

///|
fn catalog_entry(
  catalog : Array[@batch.SqliteCatalogEntry],
  name : String,
) -> @batch.SqliteCatalogEntry? {
  for entry in catalog {
    if entry.name == name {
      return Some(entry)
    }
  }
  None
}
