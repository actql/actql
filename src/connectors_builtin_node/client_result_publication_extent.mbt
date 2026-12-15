///|
extern "js" fn result_extent_safe_integer(value : Double) -> Bool = "value => Number.isSafeInteger(value)"

///|
/// Validate the wire representation of the checked Run's publication extent.
#export_name("clientNodeValidResultPublicationExtent")
pub fn client_node_valid_result_publication_extent(
  result_count : Double,
  max_rows : Double,
  max_contract_bytes : Double,
  minimum_results : Double,
) -> Bool {
  result_extent_safe_integer(result_count) &&
  result_count >= minimum_results &&
  result_extent_safe_integer(max_rows) &&
  max_rows >= 0.0 &&
  max_rows <= 2147483647.0 &&
  result_extent_safe_integer(max_contract_bytes) &&
  max_contract_bytes >= 1.0 &&
  max_contract_bytes <= 2147483647.0
}
