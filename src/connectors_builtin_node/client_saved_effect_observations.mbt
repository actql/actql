///|
priv struct NodeSavedEffectStream {
  scopeCid : String
  streamCid : String
  entries : Array[@effect.EffectLedgerEntry]
}

///|
priv struct NodeSavedEffectInventory {
  streams : FixedArray[NodeSavedEffectStream]
  limited : Bool
}

///|
priv struct NodeSavedEffectPosition {
  generation : String
  revision : Int32
  entryCid : String
}

///|
priv struct NodeSavedEffectHistoryEntry {
  revision : Int32
  entryCid : String
  entryJson : String
}

///|
#external
priv type NodeSavedEffectHistoryReply

///|
fn client_node_saved_effect_inventory(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  max_wire_bytes : Int32,
) -> NodeSavedEffectInventory {
  let streams : Map[String, NodeSavedEffectStream] = Map([])
  for entry in saved.effect_ledger_entries() {
    let locator = entry.logical_item_locator_cid
    match streams.get(locator) {
      Some(stream) => stream.entries.push(entry)
      None =>
        streams[locator] = {
          scopeCid: entry.logical_request_scope_cid,
          streamCid: locator,
          entries: [entry],
        }
    }
  }
  let ordered = streams.keys().collect()
  ordered.sort()
  let selected = Array(capacity=3)
  let mut available = max_wire_bytes
  for locator in ordered[:Int32::min(3, ordered.length())] {
    let stream = streams[locator]
    let head = stream.entries[stream.entries.length() - 1]
    guard @publication_host.client_effect_observation_wire_bytes(
        head.wire,
        available,
      )
      is Some(bytes) else {
      return { streams: [], limited: true, }
    }
    available -= bytes
    selected.push(stream)
  }
  { streams: FixedArray::from_array(selected), limited: ordered.length() > 3, }
}

///|
fn client_node_saved_effect_snapshot(
  stream : NodeSavedEffectStream,
) -> NodeSavedEffectObservationSnapshot {
  let revision = stream.entries.length()
  let state = match stream.entries[revision - 1].state {
    @effect.Prepared => "prepared"
    @effect.Dispatching => "dispatching"
    @effect.Applied => "applied"
    @effect.Accepted => "accepted"
    @effect.Failed => "failed"
    @effect.Unknown => "unknown"
  }
  node_saved_effect_observation_snapshot(revision, state)
}

///|
extern "js" fn node_saved_effect_page(
  generation : String,
  revision : Int32,
  entry_cid : String,
  previous : NodeSavedEffectPosition?,
  entries : FixedArray[NodeSavedEffectHistoryEntry],
) -> NodeSavedEffectHistoryReply =
  #|(generation, revision, entryCid, previous, entries) => ({kind: 'page', generation, head: {revision, entryCid}, previous: previous ?? null, entries})

///|
extern "js" fn node_saved_effect_history_problem(
  kind : String,
) -> NodeSavedEffectHistoryReply = "kind => ({kind})"

///|
fn client_node_saved_effect_history(
  stream : NodeSavedEffectStream,
  previous : NodeSavedEffectPosition?,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> NodeSavedEffectHistoryReply {
  let revision = stream.entries.length()
  let generation = stream.entries[0].cid
  let start = match previous {
    None => 0
    Some({ generation: original, revision: position, entryCid, }) => {
      guard original == generation &&
        position > 0 &&
        position <= revision &&
        stream.entries[position - 1].cid == entryCid else {
        return node_saved_effect_history_problem("cursor_mismatch")
      }
      position
    }
  }
  let mut available = max_wire_bytes
  if start > 0 {
    guard @publication_host.client_effect_observation_wire_bytes(
        stream.entries[start - 1].wire,
        available,
      )
      is Some(bytes) else {
      return node_saved_effect_history_problem("limit_exceeded")
    }
    available -= bytes
  }
  let count = Int32::min(revision - start, max_entries)
  let entries = Array(capacity=count)
  for offset in 0..<count {
    let index = start + offset
    let entry = stream.entries[index]
    guard @publication_host.client_effect_observation_wire_bytes(
        entry.wire,
        available,
      )
      is Some(bytes) else {
      return node_saved_effect_history_problem("limit_exceeded")
    }
    available -= bytes
    entries.push({
      revision: index + 1,
      entryCid: entry.cid,
      entryJson: entry.wire,
    })
  }
  node_saved_effect_page(
    generation,
    revision,
    stream.entries[revision - 1].cid,
    previous,
    FixedArray::from_array(entries),
  )
}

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
extern "js" fn node_saved_effect_observation_snapshot(
  revision : Int32,
  state : String,
) -> NodeSavedEffectObservationSnapshot =
  #|(revision, state) => ({revision, value: {state}})

///|
extern "js" fn node_saved_effect_formal_source(
  scope_cid : String,
  stream_cid : String,
  authorize : NodeSavedEffectObservationAuthorize,
  read_snapshot : () -> NodeSavedEffectObservationSnapshot,
  read_page : (NodeSavedEffectPosition?, Int32, Int32) -> NodeSavedEffectHistoryReply,
) -> NodeSavedEffectObservationSource =
  #|(scopeCid, streamCid, authorize, readSnapshot, readPage) => ({
  #|  owner: {kind: 'effect', scopeCid, streamCid}, authorize, readSnapshot,
  #|  history: 'formal',
  #|  readPage: ({after, maxEntries, maxWireBytes}) => readPage(after ?? undefined, maxEntries, maxWireBytes),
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
  inventory : NodeSavedEffectInventory,
  authorize : NodeSavedEffectObservationAuthorize,
  signed : Bool,
) -> FixedArray[NodeSavedEffectObservationSource] {
  let sources = Array(capacity=inventory.streams.length())
  for stream in inventory.streams {
    let snapshot = () => client_node_saved_effect_snapshot(stream)
    let source = if signed {
      node_saved_effect_formal_source(
        stream.scopeCid,
        stream.streamCid,
        authorize,
        snapshot,
        (after, max_entries, max_wire_bytes) => {
          client_node_saved_effect_history(
            stream, after, max_entries, max_wire_bytes,
          )
        },
      )
    } else {
      node_saved_effect_snapshot_source(
        stream.scopeCid,
        stream.streamCid,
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
    client_node_saved_effect_inventory(saved, max_wire_bytes),
    authorize,
    signed,
  )
}
