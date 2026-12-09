///|
/// The original Result receipt owns both fields. This read-only projection
/// retains the original preflight/Result relation and current Run/Source checks;
/// neither field is Store completion or current publisher authority.
pub(all) enum LocalResultSchemaIssue {
  Preflight(LocalPublicationIntentIssue)
  Output(@host.PublicationOutputExportIssue)
}

///|
pub(all) enum LocalResultSchemaField {
  Identity
  Wire
}
