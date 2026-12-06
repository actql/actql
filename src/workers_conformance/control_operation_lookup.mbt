///|
#export_name("workersControlOperationLookup")
pub fn workers_control_operation_lookup(
  reference_wire : String,
  selected_history : String,
  receipt_wire : String,
  max_nodes : Int32,
) -> String {
  let reference = @publication.parse_interactive_run_control_shape(
    "control_operation_ref", reference_wire, 65536, 1000, 32,
  ).unwrap()
  let history = match selected_history {
    "unobserved" => @publication.ControlOperationUnobserved
    "unavailable" => @publication.ControlOperationReceiptUnavailable
    "retained" =>
      @publication.ControlOperationReceiptRetained(
        @publication.admit_run_evidence_value(
          "control_operation_receipt", receipt_wire, 65536, 1000, 32,
        ).unwrap(),
      )
    _ => abort("Unexpected control history fixture")
  }
  match
    @publication.project_control_operation_lookup(
      reference, history, 65536, max_nodes, 32,
    ) {
    Ok(wire) => wire
    Err(ControlReadContract(Encoding)) => "{\"error\":\"RunControlReadLimit\"}"
    Err(_) => "{\"error\":\"InvalidClientHostControlOperationLookup\"}"
  }
}
