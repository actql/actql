///|
/// Adopt Project definitions over the same entered Read and original
/// installation Write as the CLI. Only the definition text is retained.
pub async fn NativeLocalRetainedProductOpening::adopt_sdk_project_rest(
  self : Self,
  journal : NativeLocalJournalCapture,
  directory : String,
  decode_page : (String) -> @list.RestPageTransform?,
) -> Result[Unit, NativeLocalAdoptionIssue] noraise {
  if journal.authorize_source_access(RequireSourceOriginal) is Err(issue) {
    return Err(issue)
  }
  guard @host.resolve_client_project_path(directory, "connectors.json")
    is Some(_) else {
    return Err(InvalidInput)
  }
  journal
  .with_original_installation_read(_ => {
    guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) else {
      return Err(NativeLocalAdoptionIssue::CustodyLost)
    }
    let (principal, _) = policy.subjects()
    let fund = (retained, execution) => {
      journal.fund_saved_result_read_metadata(retained, execution)
    }
    guard self.read_sdk_project_text(directory, "connectors.json", fund)
      is Ok(wire) else {
      return Err(NativeLocalAdoptionIssue::CustodyLost)
    }
    guard @host.client_project_connections_admission_construction_inventory(
        wire,
      ).bind(@execution.preparation_representation_cost)
      is Some(bytes) &&
      fund(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    guard @host.admit_client_project_connections(wire) is Ok(connections) else {
      return Err(InvalidInput)
    }
    let account = match journal.configuration_in_original_read() {
      Ok(account) => account
      Err(issue) => return Err(issue)
    }
    let standard_account = if @host.client_local_product_has_automatic_account(
        account,
      ) {
      Some(account.configuration_cid())
    } else {
      None
    }
    journal.adopt_project_sources_in_original_read(
      directory,
      connections,
      principal,
      standard_account~,
      read_definition=path => {
        guard native_local_input_file_location(
            directory,
            path,
            ordinary_file=false,
          )
          is Some((parent, name)) else {
          return None
        }
        self.read_sdk_project_text(parent, name, fund).to_option()
      },
      decode_page~,
    )
  })
  .bind(result => result)
}
