///|
pub(all) struct NodeEffectTableSourceMember {
  source : NodeEffectResumeReference
  artifact : NodeEffectResumeReference
  holding_cid : String
}

///|
#external
priv type NodeEffectTableSourceIndex

///|
extern "js" fn new_effect_table_source_index() -> NodeEffectTableSourceIndex = "() => new Map()"

///|
extern "js" fn NodeEffectTableSourceIndex::add(
  self : Self,
  source : NodeEffectResumeReference,
  entry : NodeEffectTableSourceMember,
) -> Unit = "(index, source, entry) => { index.set(source, entry); }"

///|
extern "js" fn NodeEffectTableSourceIndex::get(
  self : Self,
  source : NodeEffectResumeReference,
) -> NodeEffectTableSourceMember? = "(index, source) => index.get(source)"

///|
struct NodeEffectTableSourceRead {
  roster : NodeEffectTableSourceIndex
  mut generations : Map[String, ClientNodeEffectPayloadGeneration]?
}

///|
#export_name("clientOwnNodeEffectTableSourceRead")
pub fn client_own_node_effect_table_source_read(
  members : FixedArray[NodeEffectTableSourceMember],
) -> NodeEffectTableSourceRead {
  let roster = new_effect_table_source_index()
  for entry in members {
    roster.add(entry.source, entry)
  }
  { roster, generations: None, }
}

///|
fn NodeEffectTableSourceRead::generations(
  self : Self,
  load : () -> FixedArray[ClientNodeEffectSourceGeneration],
) -> Map[String, ClientNodeEffectPayloadGeneration] raise NodeEffectRestoreFailure {
  if self.generations is Some(generations) {
    return generations
  }
  let generations : Map[String, ClientNodeEffectPayloadGeneration] = Map([])
  for item in restore_effect_port(load) {
    generations[item.holding_cid] = item.generation
  }
  self.generations = Some(generations)
  generations
}

///|
pub(all) struct NodeEffectTableSourceReadPlan {
  original : ClientNodeEffectPayloadGeneration
  bytes : Double
  max_read_bytes : Double
  window_bytes : Int32
  digest : String
}

///|
pub(all) struct NodeEffectTableSourceReadPorts {
  assert_current : () -> Unit
  generations : () -> FixedArray[ClientNodeEffectSourceGeneration]
  max_bytes : () -> Int64
  unavailable : () -> @node_journal.HostError
  read : (NodeEffectTableSourceReadPlan) -> @js_async.Promise[NodeQueryValue]
}

///|
#export_name("clientReadNodeEffectTableSource")
pub fn NodeEffectTableSourceRead::read(
  self : Self,
  source : NodeEffectResumeReference,
  artifact : NodeEffectResumeReference,
  ports : NodeEffectTableSourceReadPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(ports.assert_current)
      guard self.roster.get(source) is Some(selected) &&
        physical_equal(selected.artifact, artifact) else {
        return reject_node_query(restore_effect_port(ports.unavailable))
      }
      let generations = self.generations(ports.generations)
      guard generations.get(selected.holding_cid) is Some(original) &&
        original.file.size <= restore_effect_port(ports.max_bytes) else {
        return reject_node_query(restore_effect_port(ports.unavailable))
      }
      let bytes = original.file.size.to_double()
      let result = await_effect_restore_port(() => {
        (ports.read)({
          original,
          bytes,
          max_read_bytes: 2.0 * bytes,
          window_bytes: 16384,
          digest: original.digest[7:].to_owned(),
        })
      })
      restore_effect_port(ports.assert_current)
      result
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}
