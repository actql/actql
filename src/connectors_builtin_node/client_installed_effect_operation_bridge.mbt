///|
// The selected existing managed Run retains the same B reservation. These
// bridges project no Ledger and supply no grant, new Root or cleanup ACK.

///|
#export_name("clientProgramInstalledEffectCapturedInputInventoryRetain")
pub fn client_program_installed_effect_captured_input_inventory_retain(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retain_installed_effect_captured_input_inventory(
    owner, prepared, request, plan, inputs,
  )
}

///|
#export_name("clientProgramInstalledEffectRecoveredInputInventoryRetain")
pub fn client_program_installed_effect_recovered_input_inventory_retain(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  allowed : @publication_host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  preview : @publication.EffectPreviewIdentity,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retain_installed_effect_recovered_input_inventory(
    owner, prepared, request, plan, allowed, definition, invocation, preview,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationBorrow")
pub fn client_program_installed_effect_operation_borrow(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  member_index : Int32,
  per_row : Bool,
  operation_index : Int32,
  row_index : Int32,
  operation : String,
) -> Result[
  @client_local_host.ClientInstalledEffectOperationBorrow,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.borrow_installed_effect_operation(
    owner, prepared, request, plan, member_index, per_row, operation_index, row_index,
    operation,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationStart")
pub fn client_program_installed_effect_operation_start(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.start_installed_effect_operation(original)
}

///|
#export_name("clientProgramInstalledEffectOperationCharge")
pub fn client_program_installed_effect_operation_charge(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  bytes : Int64,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.charge_installed_effect_operation(original, bytes)
}

///|
#export_name("clientProgramInstalledEffectOperationTransferUncertain")
pub fn client_program_installed_effect_operation_transfer_uncertain(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  bytes : Int64,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.mark_installed_effect_operation_transfer_uncertain(
    original, bytes,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationRetire")
pub fn client_program_installed_effect_operation_retire(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  original_cleanup_confirmed : Bool,
) -> Result[Bool, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retire_installed_effect_operation(
    original, original_cleanup_confirmed,
  )
}

///|
#export_name("clientProgramInstalledJsonEffectRequestConstructionCapacity")
pub fn client_program_installed_json_effect_request_construction_capacity(
  provider : @execution.ExecutionCapacity,
  max_input_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_effect_request_construction_capacity(
    provider, max_input_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramInstalledJsonEffectResponseConstructionCapacity")
pub fn client_program_installed_json_effect_response_construction_capacity(
  provider : @execution.ExecutionCapacity,
  max_response_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_effect_response_construction_capacity(
    provider, max_response_bytes, max_nodes, max_depth,
  )
}

///|
// Preserve the original native capacity value instead of projecting/copying
// its byte fields through JavaScript. This remains immutable demand DATA.
#export_name("clientProgramInstalledEffectOperationExtentFromCapacity")
pub fn client_program_installed_effect_operation_extent_from_capacity(
  operation : String,
  capacity : @execution.ExecutionCapacity,
  transfer_bytes : Int64,
  physical_attempt : Bool,
) -> Result[
  @client_local_host.ClientInstalledEffectOperationExtent,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_operation_extent(
    operation, capacity, transfer_bytes, physical_attempt,
  )
}

///|
#export_name("clientProgramInstalledEffectResponseBufferConstructionCapacity")
pub fn client_program_installed_effect_response_buffer_construction_capacity(
  max_response_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_effect_response_buffer_construction_capacity(
    max_response_bytes,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationResponseBackingFits")
pub fn client_program_installed_effect_operation_response_backing_fits(
  original : @client_local_host.ClientInstalledEffectOperationExtent,
  max_response_bytes : Int32,
  max_header_bytes : Int32,
  response_read_quantum : Int32,
) -> Bool {
  @client_local_host.installed_effect_operation_response_backing_fits(
    original,
    max_response_bytes,
    max_header_bytes,
    response_read_quantum~,
  )
}

///|
#export_name("clientProgramInstalledEffectHttpResponseConstructionCapacity")
pub fn client_program_installed_effect_http_response_construction_capacity(
  max_response_bytes : Int32,
  max_header_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_effect_http_response_construction_capacity(
    max_response_bytes, max_header_bytes,
  )
}

///|
// Original selected extent DATA, checked before binding allocation. These
// projections neither admit a transfer nor turn a quota into observed bytes.
#export_name("clientProgramInstalledEffectOperationExtentPhysical")
pub fn client_program_installed_effect_operation_extent_physical(
  original : @client_local_host.ClientInstalledEffectOperationExtent,
) -> Bool {
  @client_local_host.installed_effect_operation_extent_physical(original)
}

///|
#export_name("clientProgramInstalledEffectOperationExtentTransfer")
pub fn client_program_installed_effect_operation_extent_transfer(
  original : @client_local_host.ClientInstalledEffectOperationExtent,
) -> Int64 {
  @client_local_host.installed_effect_operation_extent_transfer(original)
}

///|
#export_name("clientProgramInstalledEffectOperationControlsBegin")
pub fn client_program_installed_effect_operation_controls_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_installed_effect_operation_controls(
    owner, prepared, request, plan,
  )
}

///|
// Forward the original provider-native Option/Array/tuple profile into the
// existing Core JSON constructor owner. JavaScript supplies no ABI layout or
// replacement quantities; this result is still constructor DATA only.

pub fn client_program_installed_standard_create_constructor_capacities(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
) -> Result[
  Array[@execution.ExecutionCapacity],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.installed_standard_create_constructor_capacities(original)
}

///|
#export_name("clientProgramInstalledEffectOperationConstructionComplete")
pub fn client_program_installed_effect_operation_construction_complete(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_operation_construction(original)
}

///|
#export_name("clientProgramInstalledEffectOperationConstructionRetain")
pub fn client_program_installed_effect_operation_construction_retain(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  member_index : Int32,
  per_row : Bool,
  operation_index : Int32,
  row_index : Int32,
  operation : String,
) -> Result[
  @client_local_host.ClientInstalledEffectOperationBorrow,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.retain_installed_effect_operation_construction(
    owner, prepared, request, plan, member_index, per_row, operation_index, row_index,
    operation,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationConstructionBegin")
pub fn client_program_installed_effect_operation_construction_begin(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_construction(original)
}

///|
#export_name("clientProgramInstalledEffectOperationControlsRetain")
pub fn client_program_installed_effect_operation_controls_retain(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[
  @client_local_host.ClientInstalledEffectManagedPlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.retain_installed_effect_operation_controls_before_construction(
    owner, prepared, request, plan,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationControlConstructionBegin")
pub fn client_program_installed_effect_operation_control_construction_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  )
}

///|
// Exported functions cannot have optional arguments. Keep the original
// four-argument ABI intact and connect only this typed Unit scratch quote.
#export_name("clientProgramInstalledEffectOperationNativeConstructionBegin")
pub fn client_program_installed_effect_operation_native_construction_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  native : @execution.ExecutionCapacity,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_control_construction(
    owner,
    prepared,
    request,
    plan,
    native=Some(native),
  )
}

///|
#export_name("clientProgramInstalledEffectOperationMemberReceiptConstructionBegin")
pub fn client_program_installed_effect_operation_member_receipt_construction_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  scratch : @execution.ExecutionCapacity,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_member_receipt_construction(
    owner, prepared, request, plan, scratch,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationGrantConstructionBegin")
pub fn client_program_installed_effect_operation_grant_construction_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_grant_construction(
    owner, prepared, request, plan,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationRequestProjectionBegin")
pub fn client_program_installed_effect_operation_request_projection_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  member_index : Int32,
  operation_index : Int32,
  row_index : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_request_projection(
    owner, prepared, request, plan, member_index, operation_index, row_index,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationControlInputBegin")
pub fn client_program_installed_effect_operation_control_input_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  wire : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_control_input(
    owner, prepared, request, plan, wire,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationControlConstructionComplete")
pub fn client_program_installed_effect_operation_control_construction_complete(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_operation_control_construction(
    owner, prepared, request, plan,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationInputBegin")
pub fn client_program_installed_effect_operation_input_begin(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  input : @client_local_host.ClientInstalledEffectOperationExtent,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_input(original, input)
}

///|
#export_name("clientProgramInstalledEffectOperationInputGrow")
pub fn client_program_installed_effect_operation_input_grow(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  input : @client_local_host.ClientInstalledEffectOperationExtent,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.grow_installed_effect_operation_input(original, input)
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerCodecBegin")
pub fn client_program_installed_effect_operation_ledger_codec_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  wire : String?,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_ledger_codec(
    owner, prepared, request, plan, wire, nodes, depth,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerCodecComplete")
pub fn client_program_installed_effect_operation_ledger_codec_complete(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_operation_ledger_codec(
    owner, prepared, request, plan,
  )
}

///|
/// Same owned constructor's detached output after actual physical close.
#export_name("clientProgramInstalledEffectOperationConstructionCompleteOutput")
pub fn client_program_installed_effect_operation_construction_complete_output(
  value : @client_local_host.ClientInstalledEffectOperationBorrow,
  wire : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_operation_construction_output(
    value, wire,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationResponseProjectionComplete")
pub fn client_program_installed_effect_operation_response_projection_complete(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_operation_response_projection(
    original,
  )
}

///|
#export_name("clientProgramInstalledEffectOwnedPhysicalOperationComplete")
pub fn client_program_installed_effect_owned_physical_operation_complete(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_owned_physical_operation(
    original,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationEmptyResponseHeadersExtentPrepare")
pub fn client_program_installed_effect_operation_empty_response_headers_extent_prepare(
  original : @client_local_host.ClientInstalledEffectOperationExtent,
  max_header_bytes : Int32,
) -> Result[
  @client_local_host.ClientInstalledEffectOperationExtent,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_empty_response_headers_extent(
    original, max_header_bytes,
  )
}

///|
pub fn client_program_installed_effect_operation_response_headers_require(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
  selected_names : Array[String],
  max_header_bytes : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.require_installed_effect_operation_response_headers(
    original, selected_names, max_header_bytes,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationDiscardedProjectionExtentPrepare")
pub fn client_program_installed_effect_operation_discarded_projection_extent_prepare(
  original : @client_local_host.ClientInstalledEffectOperationExtent,
  remaining : @execution.ExecutionCapacity,
) -> Result[
  @client_local_host.ClientInstalledEffectOperationExtent,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_discarded_projection_extent(
    original, remaining,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationDiscardedResponseProjectionComplete")
pub fn client_program_installed_effect_operation_discarded_response_projection_complete(
  original : @client_local_host.ClientInstalledEffectOperationBorrow,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.complete_installed_effect_discarded_response_projection(
    original,
  )
}

///|
#export_name("clientProgramInstalledOpaqueBoundaryFootprintCapacity")
pub fn client_program_installed_opaque_boundary_footprint_capacity(
  origin : String,
  account : String,
  object_units : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_effect_opaque_boundary_footprint_capacity(
    origin, account, object_units,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationFootprintConstructionBegin")
pub fn client_program_installed_effect_operation_footprint_construction_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  member_index : Int32,
  operation_index : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_footprint_construction(
    owner, prepared, request, plan, member_index, operation_index,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerOpenBegin")
pub fn client_program_installed_effect_operation_ledger_open_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  root : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_ledger_open(
    owner, prepared, request, plan, root,
  )
}

///|
pub fn client_program_installed_effect_operation_ledger_family_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  counts : Array[Int32],
  max_entries : Int32,
  max_entry_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_ledger_family(
    owner, prepared, request, plan, counts, max_entries, max_entry_bytes, max_nodes,
    max_depth,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerRowBegin")
pub fn client_program_installed_effect_operation_ledger_row_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  kind : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  response_bytes : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_ledger_row(
    owner, prepared, request, plan, kind, bytes, nodes, depth, response_bytes,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerHistoryGrow")
pub fn client_program_installed_effect_operation_ledger_history_grow(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  count : Int32,
  wire_units : Int64,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.grow_installed_effect_operation_ledger_history(
    owner, prepared, request, plan, count, wire_units,
  )
}

///|
#export_name("clientProgramInstalledEffectOperationReceiptCodecBegin")
pub fn client_program_installed_effect_operation_receipt_codec_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  wire : String,
  nodes : Int32,
  depth : Int32,
  receipt_wire : Bool,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.begin_installed_effect_operation_receipt_codec(
    owner, prepared, request, plan, wire, nodes, depth, receipt_wire,
  )
}

///|
#export_name("clientProgramInstalledEffectDependencySourcesPin")
pub fn client_program_installed_effect_dependency_sources_pin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  source : ClientLocalEffectHost,
  max_pins : Int32,
) -> Result[
  @strategy.CapturedEffectInputs,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.pin_installed_effect_sources(
    owner,
    prepared,
    request,
    plan,
    source.run,
    max_pins,
  )
}

///|
pub fn client_program_installed_effect_static_dependency_bodies(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
  unit : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[(String, @program_check.CheckedLocalDependencyBody)],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_effect_dependency_bodies(
    owner, prepared, request, plan, inputs, unit, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramInstalledEffectDependencyGroupReserve")
pub fn client_program_installed_effect_dependency_group_reserve(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  entries : Int32,
  roots : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_dependency_group(
    owner, prepared, request, plan, entries, roots,
  )
}

///|
pub fn client_program_installed_effect_dependency_inventory_prepare(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  kinds : Array[String],
  identities : Array[String?],
  wires : Array[String],
  artifacts : Array[@publication_host.ClientEffectLocalResultArtifact],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  original_artifacts : Array[@publication_host.ClientEffectLocalResultArtifact],
) -> Result[String, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.prepare_installed_effect_dependency_inventory(
    owner,
    prepared,
    request,
    plan,
    kinds,
    identities,
    wires,
    artifacts,
    max_bytes,
    max_nodes,
    max_depth,
    original_artifacts~,
  )
}

///|
#export_name("clientProgramInstalledEffectDependencyTextRetain")
pub fn client_program_installed_effect_dependency_text_retain(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  text : String,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.retain_installed_effect_dependency_text(
    owner, prepared, request, plan, text,
  )
}

///|
#export_name("clientProgramInstalledEffectDependencyCaptureReserve")
pub fn client_program_installed_effect_dependency_capture_reserve(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  slots : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.reserve_installed_effect_dependency_capture(
    owner, prepared, request, plan, definition, invocation, slots,
  )
}

///|
pub fn client_program_installed_effect_dependency_capture_begin(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  expected_plan : @client_local_host.ClientInstalledEffectManagedPlan,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  snapshots : Array[@publication.CapturedResultSnapshot],
  sources : Array[@publication.CapturedEffectSourceArtifact],
  local_sources : Array[@publication.CapturedLocalEffectSourceEvidence],
  advances : Array[@publication.PendingSourceStateAdvance],
  authoring : @publication.RunEvidenceValue,
  models : Array[@publication.RunEvidenceValue],
  preview : @publication.EffectPreviewIdentity,
  plan_names : Array[String],
  plan_wires : Array[String],
  dependency_wire : String,
  content_generations : Array[@publication.BoundContentGeneration],
  max_body_bytes : Int32,
  max_body_nodes : Int32,
  max_body_depth : Int32,
) -> Result[
  @publication.CapturedRunIssuancePreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.begin_installed_effect_dependency_capture(
    owner, prepared, request, expected_plan, definition, invocation, definitions,
    artifacts, manifest, receipt, snapshots, sources, local_sources, advances, authoring,
    models, preview, plan_names, plan_wires, dependency_wire, content_generations,
    max_body_bytes, max_body_nodes, max_body_depth,
  )
}

///|
#export_name("clientProgramInstalledEffectDependencyCaptureAdvance")
pub fn client_program_installed_effect_dependency_capture_advance(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  issuer : @publication.CapturedRunIssuancePreparation,
  quantum : Int32,
) -> Result[Bool, @client_local_host.ClientInstalledManagedRunIssue] {
  @client_local_host.advance_installed_effect_dependency_capture(
    owner, prepared, request, plan, issuer, quantum,
  )
}

///|
#export_name("clientProgramFinishInstalledEffectDependencyCapture")
pub fn client_program_finish_installed_effect_dependency_capture(
  owner : @client_local_host.ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : @client_local_host.ClientInstalledEffectManagedPlan,
  issuer : @publication.CapturedRunIssuancePreparation,
) -> Result[
  @publication.PreparedCapturedEffectRun,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.finish_installed_effect_dependency_capture(
    owner, prepared, request, plan, issuer,
  )
}

///|
#export_name("clientProgramInstalledLocalFileStoreInitialConstructorCapacities")
pub fn client_program_installed_local_file_store_initial_constructor_capacities() -> FixedArray[
  @execution.ExecutionCapacity,
] {
  @client_local_host.installed_local_file_store_initial_constructor_capacities_fixed()
}

///|
#export_name("clientProgramInstalledLocalFileStoreObservedConstructorCapacities")
pub fn client_program_installed_local_file_store_observed_constructor_capacities(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  request_bytes : Int32,
  request_nodes : Int32,
  recovery_bytes : Int32,
) -> Result[
  FixedArray[@execution.ExecutionCapacity],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.installed_local_file_store_observed_constructor_capacities_fixed(
    bytes, nodes, depth, request_bytes, request_nodes, recovery_bytes,
  )
}

///|
#export_name("clientProgramInstalledLocalFileStoreObservedRecoveryCapacities")
pub fn client_program_installed_local_file_store_observed_recovery_capacities(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[
  FixedArray[@execution.ExecutionCapacity],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.installed_local_file_store_observed_recovery_capacities_fixed(
    bytes, nodes, depth,
  )
}

///|
#export_name("clientProgramInstalledStandardCreateConstructorCapacities")
pub fn client_program_installed_standard_create_constructor_capacities__js(
  js_arg_0 : FixedArray[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
) -> Result[
  FixedArray[@execution.ExecutionCapacity],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_standard_create_constructor_capacities(
    match js_arg_0 {
      Some(js_boundary_present_0) =>
        Some(Array::from_fixed_array(js_boundary_present_0))
      None => None
    },
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_1) =>
      Ok(FixedArray::from_array(js_boundary_success_1[:]))
    Err(js_boundary_error_2) => Err(js_boundary_error_2)
  }
}

///|
#export_name("clientProgramInstalledEffectOperationResponseHeadersRequire")
pub fn client_program_installed_effect_operation_response_headers_require__js(
  js_arg_0 : @client_local_host.ClientInstalledEffectOperationBorrow,
  js_arg_1 : FixedArray[String],
  js_arg_2 : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  let js_boundary_export_result = client_program_installed_effect_operation_response_headers_require(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectOperationLedgerFamilyBegin")
pub fn client_program_installed_effect_operation_ledger_family_begin__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_4 : FixedArray[Int32],
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> Result[Unit, @client_local_host.ClientInstalledManagedRunIssue] {
  let js_boundary_export_result = client_program_installed_effect_operation_ledger_family_begin(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectStaticDependencyBodies")
pub fn client_program_installed_effect_static_dependency_bodies__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_4 : @strategy.CapturedEffectInputs,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> Result[
  FixedArray[(String, @program_check.CheckedLocalDependencyBody)],
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_static_dependency_bodies(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientProgramInstalledEffectDependencyInventoryPrepare")
pub fn client_program_installed_effect_dependency_inventory_prepare__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_4 : FixedArray[String],
  js_arg_5 : FixedArray[String?],
  js_arg_6 : FixedArray[String],
  js_arg_7 : FixedArray[@publication_host.ClientEffectLocalResultArtifact],
  js_arg_8 : Int32,
  js_arg_9 : Int32,
  js_arg_10 : Int32,
  js_arg_11 : FixedArray[@publication_host.ClientEffectLocalResultArtifact],
) -> Result[String, @client_local_host.ClientInstalledManagedRunIssue] {
  let js_boundary_export_result = client_program_installed_effect_dependency_inventory_prepare(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    js_arg_10,
    Array::from_fixed_array(js_arg_11),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledEffectDependencyCaptureBegin")
pub fn client_program_installed_effect_dependency_capture_begin__js(
  js_arg_0 : @client_local_host.ClientInstalledManagedRun,
  js_arg_1 : @publication_host.PreparedClientEffectComputation,
  js_arg_2 : @publication_host.ClientRequestIdentity,
  js_arg_3 : @client_local_host.ClientInstalledEffectManagedPlan,
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : FixedArray[@publication.PublicationContract],
  js_arg_7 : FixedArray[@publication.PublicationContract],
  js_arg_8 : @publication.PublicationContract,
  js_arg_9 : @publication.PublicationContract,
  js_arg_10 : FixedArray[@publication.CapturedResultSnapshot],
  js_arg_11 : FixedArray[@publication.CapturedEffectSourceArtifact],
  js_arg_12 : FixedArray[@publication.CapturedLocalEffectSourceEvidence],
  js_arg_13 : FixedArray[@publication.PendingSourceStateAdvance],
  js_arg_14 : @publication.RunEvidenceValue,
  js_arg_15 : FixedArray[@publication.RunEvidenceValue],
  js_arg_16 : @publication.EffectPreviewIdentity,
  js_arg_17 : FixedArray[String],
  js_arg_18 : FixedArray[String],
  js_arg_19 : String,
  js_arg_20 : FixedArray[@publication.BoundContentGeneration],
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
) -> Result[
  @publication.CapturedRunIssuancePreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_effect_dependency_capture_begin(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    Array::from_fixed_array(js_arg_6),
    Array::from_fixed_array(js_arg_7),
    js_arg_8,
    js_arg_9,
    Array::from_fixed_array(js_arg_10),
    Array::from_fixed_array(js_arg_11),
    Array::from_fixed_array(js_arg_12),
    Array::from_fixed_array(js_arg_13),
    js_arg_14,
    Array::from_fixed_array(js_arg_15),
    js_arg_16,
    Array::from_fixed_array(js_arg_17),
    Array::from_fixed_array(js_arg_18),
    js_arg_19,
    Array::from_fixed_array(js_arg_20),
    js_arg_21,
    js_arg_22,
    js_arg_23,
  )
  js_boundary_export_result
}
