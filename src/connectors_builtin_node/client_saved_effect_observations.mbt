///|
#external
pub type NodeSavedEffectObservationAuthorize

///|
#external
pub type NodeSavedEffectObservationSource

///|
#external
priv type NodeSavedEffectObservationSnapshot

///|
#external
priv type NodeSavedEffectHistoryReply

///|
extern "js" fn node_saved_effect_snapshot(
  wire : String,
) -> NodeSavedEffectObservationSnapshot = "wire => JSON.parse(wire)"

///|
extern "js" fn node_saved_effect_history(
  wire : String,
) -> NodeSavedEffectHistoryReply = "wire => JSON.parse(wire)"

///|
extern "js" fn node_saved_effect_formal_source(
  scope_cid : String,
  stream_cid : String,
  authorize : NodeSavedEffectObservationAuthorize,
  read_snapshot : () -> NodeSavedEffectObservationSnapshot,
  read_page : (String, Int32, Int32) -> NodeSavedEffectHistoryReply,
) -> NodeSavedEffectObservationSource =
  #|(scopeCid, streamCid, authorize, readSnapshot, readPage) => ({
  #|  owner: {kind: 'effect', scopeCid, streamCid}, authorize, readSnapshot,
  #|  history: 'formal',
  #|  readPage: ({after, maxEntries, maxWireBytes}) => readPage(JSON.stringify(after ?? null), maxEntries, maxWireBytes),
  #|})

///|
extern "js" fn node_saved_effect_snapshot_source(
  scope_cid : String,
  stream_cid : String,
  authorize : NodeSavedEffectObservationAuthorize,
  read_snapshot : () -> NodeSavedEffectObservationSnapshot,
) -> NodeSavedEffectObservationSource =
  #|(scopeCid, streamCid, authorize, readSnapshot) => ({
  #|  owner: {kind: 'effect', scopeCid, streamCid}, authorize, readSnapshot, history: 'not_provided',
  #|})

///|
extern "js" fn node_saved_effect_observation_problem(
  authorize : NodeSavedEffectObservationAuthorize,
) -> NodeSavedEffectObservationSource =
  #|authorize => ({kind: 'problem', ownerKind: 'effect', problem: 'limit_exceeded', authorize})

///|
fn node_saved_effect_observation_sources(
  inventory : @publication_host.ClientEffectOwnerInventory,
  authorize : NodeSavedEffectObservationAuthorize,
  signed : Bool,
) -> FixedArray[NodeSavedEffectObservationSource] {
  let sources = Array(capacity=inventory.streams.length())
  for stream in inventory.streams {
    let snapshot = () => {
      node_saved_effect_snapshot(stream.snapshot().stringify())
    }
    let source = if signed {
      node_saved_effect_formal_source(
        stream.scope_cid,
        stream.stream_cid,
        authorize,
        snapshot,
        (after, max_entries, max_wire_bytes) => {
          let position = @json.parse(after) catch { _ => Json::null() }
          node_saved_effect_history(
            stream.history(position, max_entries, max_wire_bytes).stringify(),
          )
        },
      )
    } else {
      node_saved_effect_snapshot_source(
        stream.scope_cid,
        stream.stream_cid,
        authorize,
        snapshot,
      )
    }
    sources.push(source)
  }
  if inventory.limited {
    sources.push(node_saved_effect_observation_problem(authorize))
  }
  FixedArray::from_array(sources)
}

///|
#export_name("clientNodeSavedEffectObservationSources")
pub fn client_node_saved_effect_observation_sources(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  max_wire_bytes : Int32,
  authorize : NodeSavedEffectObservationAuthorize,
  signed : Bool,
) -> FixedArray[NodeSavedEffectObservationSource] {
  node_saved_effect_observation_sources(
    @publication_host.client_effect_owner_inventory(
      saved.effect_ledger_entries(),
      max_wire_bytes,
    ),
    authorize,
    signed,
  )
}
