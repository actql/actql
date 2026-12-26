///|
/// Adopt Project definitions over the same entered Read and original
/// installation Write as the CLI. Only the definition text is retained.
pub async fn NativeLocalRetainedProductOpening::adopt_sdk_project_rest(
  self : Self,
  journal : NativeLocalJournalCapture,
  directory : String,
  decode_page : (String) -> @list.RestPageTransform?,
  project~ : @host.ClientProjectConfiguration? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] noraise {
  let locator = match project {
    Some(value) => value.connectors_file()
    None => Some("connectors.json")
  }
  if locator is Some(_) &&
    journal.authorize_source_access(RequireSourceOriginal) is Err(issue) {
    return Err(issue)
  }
  journal
  .with_original_installation_read(host => {
    if project is Some(value) {
      let original = host.session.settings.files
        .iter()
        .find_first(file => file.name == NATIVE_REGISTERED_MODEL_PROJECT_FILE)
      if original is Some(file) {
        guard journal.owner_project_text(file) is Ok(text) else {
          return Err(NativeLocalAdoptionIssue::SourceChanged)
        }
        guard @host.client_project_model_environment_read_inventory(text).bind(
            @execution.preparation_representation_cost,
          )
          is Some(bytes) &&
          journal.fund_saved_result_read_metadata(bytes, bytes) else {
          return Err(NativeLocalAdoptionIssue::ConfigurationLimit)
        }
        guard native_local_select_project_metadata(text, None)
          is Ok((adopted, _, _)) &&
          adopted.model_tasks_file() == value.model_tasks_file() &&
          adopted.connectors_file() == value.connectors_file() &&
          adopted.state_directory() == value.state_directory() &&
          adopted.selected_profile() == value.selected_profile() &&
          adopted.lock_file() == value.lock_file() else {
          return Err(NativeLocalAdoptionIssue::SourceChanged)
        }
      } else if value.model_tasks_file() is Some(_) {
        return Err(NativeLocalAdoptionIssue::SourceChanged)
      }
    }
    guard locator is Some(path) else {
      return journal
        .project_source_selection_in_original_read()
        .bind(current => {
          if current is Some(_) {
            Err(NativeLocalAdoptionIssue::SourceChanged)
          } else {
            Ok(())
          }
        })
    }
    guard @host.resolve_client_project_path(directory, path) is Some(_) &&
      native_local_input_file_location(directory, path, ordinary_file=false)
      is Some((parent, name)) else {
      return Err(NativeLocalAdoptionIssue::InvalidInput)
    }
    guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) else {
      return Err(NativeLocalAdoptionIssue::CustodyLost)
    }
    let (principal, _) = policy.subjects()
    let fund = (retained, execution) => {
      journal.fund_saved_result_read_metadata(retained, execution)
    }
    guard self.read_sdk_project_text(parent, name, fund) is Ok(wire) else {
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
      preserve_original=project is Some(_),
    )
  })
  .bind(result => result)
}
