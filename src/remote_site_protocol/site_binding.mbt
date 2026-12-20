///|
fn emit_site_journal_binding(
  site_key : String,
  site_generation : Int32,
  runtime_revision : String,
  protocol_version : String,
) -> Result[String, DispatchIssue] {
  if site_key.is_empty() ||
    site_generation < 0 ||
    !valid_cid(runtime_revision) ||
    protocol_version != "actql-remote-site/0.1" {
    return Err(InvalidJournal)
  }
  let writer = @encode.writer(4096, 8, 1) catch {
    _ => return Err(InvalidJournal)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "protocol_version")
    @encode.string_value(writer, protocol_version)
    @encode.key(writer, "runtime_revision")
    @encode.string_value(writer, runtime_revision)
    @encode.key(writer, "site_generation")
    @encode.number_value(writer, site_generation.to_double())
    @encode.key(writer, "site_key")
    @encode.string_value(writer, site_key)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-remote-site-binding/0.1")
    @encode.end_object(writer)
  } catch {
    _ => return Err(InvalidJournal)
  }
  Ok(@encode.finish(writer) catch { _ => return Err(InvalidJournal) })
}

///|
/// Canonical durable binding for the current Site journal authority.
pub fn site_dispatch_binding_json(
  journal : SiteDispatchJournal,
) -> Result[String, DispatchIssue] {
  emit_site_journal_binding(
    @site.site_key(journal.site),
    @site.site_generation(journal.site),
    @site.site_runtime_revision(journal.site),
    journal.protocol_version,
  )
}

///|
/// Canonical durable binding installed atomically with a generation restart.
pub fn site_restart_next_binding_json(
  restart : SiteRestartTransition,
) -> Result[String, DispatchIssue] {
  emit_site_journal_binding(
    @site.site_key(restart.replacement),
    @site.site_generation(restart.replacement),
    @site.site_runtime_revision(restart.replacement),
    restart.journal.protocol_version,
  )
}

///|
/// Identity retained by the Site Journal for one active generation.
pub struct SiteJournalBinding {
  site_key : String
  site_generation : Int32
  runtime_revision : String
}

///|
/// Admit the same canonical binding that the Site Journal writes.
pub fn admit_site_journal_binding_json(
  wire : String,
) -> Result[SiteJournalBinding, DispatchIssue] {
  try {
    let object = evidence_object(evidence_root(wire, 4096, 8, 1), [
      "protocol_version", "runtime_revision", "site_generation", "site_key", "version",
    ])
    let site_key = evidence_text(object, "site_key")
    let site_generation = evidence_int(object, "site_generation")
    let runtime_revision = evidence_text(object, "runtime_revision")
    let protocol = evidence_text(object, "protocol_version")
    if emit_site_journal_binding(
        site_key, site_generation, runtime_revision, protocol,
      ) !=
      Ok(wire) {
      return Err(InvalidJournal)
    }
    Ok({ site_key, site_generation, runtime_revision, })
  } catch {
    EvidenceJsonStop => Err(InvalidJournal)
  }
}
