///|
#external
type NodeKeyedJournalWrite

///|
#external
priv type NodeKeyedJournalOriginal

///|
#external
type NodeKeyedJournalUsage

///|
#export_name("clientNodePrepareKeyedRunJournalActivation")
pub fn client_node_prepare_keyed_run_journal_activation(
  activation : @publication_host.ClientKeyedNativeActivation,
  compiled : @publication_host.ClientCompiledRun,
  limit : Int32,
) -> Result[NodeKeyedJournalWrite, @publication_host.ClientKeyedRequestIssue] {
  @publication_host.prepare_client_keyed_run_journal_activation(
    activation, compiled, limit,
  ).map(project_keyed_run_journal_write)
}

///|
#export_name("clientNodePrepareKeyedRunJournalPage")
pub fn client_node_prepare_keyed_run_journal_page(
  page : @publication_host.ClientKeyedNativeCapturedPage,
  lookup : @publication_host.ClientKeyedRequest,
  activation : @publication_host.ClientKeyedRunJournalWrite,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  limit : Int32,
) -> Result[NodeKeyedJournalWrite, @publication_host.ClientKeyedRequestIssue] {
  @publication_host.prepare_client_keyed_run_journal_page(
    page, lookup, activation, request, compiled, definition, limit,
  ).map(project_keyed_run_journal_write)
}

///|
fn project_keyed_run_journal_write(
  plan : @publication_host.ClientKeyedRunJournalWrite,
) -> NodeKeyedJournalWrite {
  let target = plan.mutation.target
  let original = match plan.activation {
    None => missing_keyed_journal_original()
    Some(original) =>
      keyed_journal_original(
        original.namespace_name,
        original.row.key,
        original.row.body,
      )
  }
  keyed_journal_write(
    plan,
    plan.wire,
    plan.run.key,
    target.namespace_name,
    target.key,
    plan.mutation.body,
    plan.usage.key,
    plan.other_usage.namespace_name,
    original,
    @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES,
  )
}

///|
extern "js" fn missing_keyed_journal_original() -> NodeKeyedJournalOriginal = "() => undefined"

///|
extern "js" fn keyed_journal_original(
  namespace_name : String,
  key : String,
  body : Bytes,
) -> NodeKeyedJournalOriginal = "(namespace,key,body) => ({key:{namespace,key},revision:0n,body})"

///|
extern "js" fn keyed_journal_write(
  plan : @publication_host.ClientKeyedRunJournalWrite,
  wire : String,
  run : String,
  namespace_name : String,
  key : String,
  body : Bytes,
  usage : String,
  other : String,
  original : NodeKeyedJournalOriginal,
  max_run_bytes : Int32,
) -> NodeKeyedJournalWrite = "(plan,wire,run,namespace,key,body,usage,other,original,maxRunBytes) => ({plan,wire,run:{namespace:'client_runs',key:run},target:{namespace,key},body,usage:{namespace,key:usage},other:{namespace:other,key:usage},original,maxRunBytes})"

///|
#export_name("clientNodeCheckKeyedRunJournalWrite")
pub fn client_node_check_keyed_run_journal_write(
  plan : @publication_host.ClientKeyedRunJournalWrite,
  run_body : Bytes,
  used_bytes : Int64,
  used_objects : Int64,
  other_objects : Int64,
  max_bytes : Int64,
) -> NodeKeyedJournalUsage {
  guard @publication_host.client_keyed_run_journal_current(plan, run_body) else {
    return missing_keyed_journal_usage()
  }
  match
    @publication_host.client_keyed_run_journal_usage(
      plan,
      { reserved_bytes: used_bytes, reserved_objects: used_objects, },
      other_objects,
      max_bytes,
    ) {
    None => missing_keyed_journal_usage()
    Some(next) =>
      keyed_journal_usage(next.reserved_bytes, next.reserved_objects)
  }
}

///|
extern "js" fn missing_keyed_journal_usage() -> NodeKeyedJournalUsage = "() => undefined"

///|
extern "js" fn keyed_journal_usage(
  bytes : Int64,
  objects : Int64,
) -> NodeKeyedJournalUsage = "(bytes,objects) => ({bytes,objects})"
