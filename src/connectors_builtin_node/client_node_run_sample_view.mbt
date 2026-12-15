///|
#external
pub type NodeRunSampleData

///|
extern "js" fn node_run_sample_metadata(original : NodeRunSampleData) -> String =
  #|original => {
  #|  const {source, capture, emission, reference, receipt} = original;
  #|  return JSON.stringify({source, capture, emission, reference, receipt});
  #|}

///|
extern "js" fn node_run_sample_attach_data(
  metadata : String,
  original : NodeRunSampleData,
) -> NodeRunSampleData = "(metadata, original) => ({...JSON.parse(metadata), data: original.relation})"

///|
extern "js" fn node_run_sample_selected(
  original : @publication.ClientRunSamplePortSelection,
  coordinates : String,
) -> NodeRunSampleData = "(original, coordinates) => ({original, coordinates: JSON.parse(coordinates)})"

///|
extern "js" fn node_run_sample_unavailable(
  reason : String,
) -> NodeRunSampleData = "reason => ({reason})"

///|
extern "js" fn node_run_sample_failure(code : String) -> NodeRunSampleData = "code => ({failure: Object.assign(new Error(code), {code})})"

///|
#export_name("clientNodeSelectRunSample")
pub fn client_node_select_run_sample(
  plan : String,
  selector : String,
  next : Bool,
) -> NodeRunSampleData {
  match @publication.select_client_run_sample_port(plan, selector, next) {
    Ok(selection) =>
      node_run_sample_selected(
        selection,
        selection.read_coordinates().stringify(),
      )
    Err("ForeignClientRunSampleOutput") =>
      node_run_sample_failure("ForeignClientRunSampleOutput")
    Err(reason) => node_run_sample_unavailable(reason)
  }
}

///|
#export_name("clientNodeBindRunSampleProducer")
pub fn client_node_bind_run_sample_producer(
  selection : @publication.ClientRunSamplePortSelection,
  step_id : String,
  port_id : String,
  contract_cid : String,
) -> Bool {
  selection.bind_producer(step_id, port_id, contract_cid)
}

///|
#export_name("clientNodeProjectRunSample")
pub fn client_node_project_run_sample(
  selection : @publication.ClientRunSamplePortSelection,
  original : NodeRunSampleData,
) -> NodeRunSampleData {
  let metadata = @json.parse(node_run_sample_metadata(original)) catch {
    _ => return node_run_sample_failure("ForeignClientRunSampleOutput")
  }
  guard selection.view_metadata(metadata) is Some(view) else {
    return node_run_sample_failure("ForeignClientRunSampleOutput")
  }
  node_run_sample_attach_data(view.stringify(), original)
}
