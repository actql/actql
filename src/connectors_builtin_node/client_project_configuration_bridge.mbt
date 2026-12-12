///|
#export_name("clientProjectCatalogAdmit")
pub fn client_project_catalog_admit(
  wire : String,
) -> Result[
  @publication_host.ClientProjectCatalog,
  @publication_host.ClientProjectCatalogIssue,
] {
  @publication_host.admit_client_project_catalog(wire)
}

///|
#export_name("clientProjectCatalogOriginalWire")
pub fn client_project_catalog_original_wire(
  value : @publication_host.ClientProjectCatalog,
) -> String {
  value.original_wire()
}

///|
#export_name("clientProjectCatalogCount")
pub fn client_project_catalog_count(
  value : @publication_host.ClientProjectCatalog,
) -> Int32 {
  value.count()
}

///|
#export_name("clientProjectCatalogName")
pub fn client_project_catalog_name(
  value : @publication_host.ClientProjectCatalog,
  index : Int32,
) -> String? {
  value.at(index).map(entry => entry.0)
}

///|
#export_name("clientProjectCatalogEntryOriginalJson")
pub fn client_project_catalog_entry_original_json(
  value : @publication_host.ClientProjectCatalog,
  index : Int32,
) -> String? {
  value.at(index).map(entry => entry.1)
}

///|
#export_name("clientProjectConnectionsAdmit")
pub fn client_project_connections_admit(
  wire : String,
) -> Result[
  @publication_host.ClientProjectConnections,
  @publication_host.ClientProjectBindingsIssue,
] {
  @publication_host.admit_client_project_connections(wire)
}

///|
#export_name("clientProjectConnectionsOriginalWire")
pub fn client_project_connections_original_wire(
  value : @publication_host.ClientProjectConnections,
) -> String {
  value.original_wire()
}

///|
#export_name("clientProjectConnectionsCount")
pub fn client_project_connections_count(
  value : @publication_host.ClientProjectConnections,
) -> Int32 {
  value.count()
}

///|
#export_name("clientProjectConnectionsName")
pub fn client_project_connections_name(
  value : @publication_host.ClientProjectConnections,
  index : Int32,
) -> String? {
  value.at(index).map(entry => entry.0)
}

///|
#export_name("clientProjectConnectionsConnector")
pub fn client_project_connections_connector(
  value : @publication_host.ClientProjectConnections,
  index : Int32,
) -> String? {
  value.at(index).map(entry => entry.1)
}

///|
#export_name("clientProjectConnectionsEntryOriginalJson")
pub fn client_project_connections_entry_original_json(
  value : @publication_host.ClientProjectConnections,
  index : Int32,
) -> String? {
  value.at(index).map(entry => entry.2)
}

///|
#export_name("clientProjectNewSalesforceMockAliases")
pub fn client_project_new_salesforce_mock_aliases(
  connections : @publication_host.ClientProjectConnections,
) -> Result[@publication_host.ClientProjectSalesforceMockAliases, Unit] {
  @publication_host.new_client_project_salesforce_mock_aliases(connections)
}

///|
#external
pub type ClientNodeSalesforceMockInput

///|
extern "js" fn node_salesforce_mock_input(
  entry : @publication_host.ClientProjectSalesforceMockEntry,
  connection : String,
  publication_path : String,
  resources : FixedArray[String],
) -> ClientNodeSalesforceMockInput = "(entry, connection, publicationPath, resources) => Object.freeze({entry, connection, publicationPath, resources: Object.freeze(resources)})"

///|
#export_name("clientProjectSalesforceMockInput")
pub fn client_project_salesforce_mock_input(
  connections : @publication_host.ClientProjectConnections,
  index : Int32,
) -> Result[ClientNodeSalesforceMockInput, Unit] {
  connections
  .salesforce_mock(index)
  .map(entry => {
    node_salesforce_mock_input(
      entry,
      entry.connection,
      entry.publication_path,
      FixedArray::from_array(entry.resources),
    )
  })
}

///|
#external
pub type ClientNodeSalesforceMockQueryAlias

///|
extern "js" fn node_salesforce_mock_query_alias(
  name : String,
  resource : String,
) -> ClientNodeSalesforceMockQueryAlias = "(name, resource) => Object.freeze({name, resource})"

///|
#export_name("clientProjectSalesforceMockQueryAliases")
pub fn client_project_salesforce_mock_query_aliases(
  aliases : @publication_host.ClientProjectSalesforceMockAliases,
  entry : @publication_host.ClientProjectSalesforceMockEntry,
  declaration : @client_row_source_host.RowDeclaration,
) -> Result[FixedArray[ClientNodeSalesforceMockQueryAlias], Unit] {
  aliases
  .select(entry, declaration)
  .map(selected => {
    FixedArray::from_array(
      selected.map(binding => {
        let (name, resource) = binding
        node_salesforce_mock_query_alias(name, resource)
      }),
    )
  })
}

///|
#export_name("clientProjectConnectionsLocalFileEntry")
pub fn client_project_connections_local_file_entry(
  value : @publication_host.ClientProjectConnections,
  index : Int32,
  max_path_bytes : Int32,
  max_depth : Int32,
) -> Result[String, String] {
  value
  .local_files(index, max_path_bytes, max_depth)
  .map(result => result.json())
  .map_err(@publication_host.client_project_local_files_issue_code)
}

///|
/// Private same-runtime project DATA projection. These are not task, provider,
/// installation, resource or execution authority constructors.
#export_name("clientProjectConfigurationAdmit")
pub fn client_project_configuration_admit(
  wire : String,
) -> Result[
  @publication_host.ClientProjectConfiguration,
  @publication_host.ClientProjectConfigurationIssue,
] {
  @publication_host.admit_client_project_configuration(wire)
}

///|
#export_name("clientProjectConfigurationStateDirectory")
pub fn client_project_configuration_state_directory(
  value : @publication_host.ClientProjectConfiguration,
) -> String {
  value.state_directory()
}

///|
#export_name("clientProjectConfigurationConnectorsFile")
pub fn client_project_configuration_connectors_file(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.connectors_file()
}

///|
#export_name("clientProjectConfigurationModelTasksFile")
pub fn client_project_configuration_model_tasks_file(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.model_tasks_file()
}

///|
#export_name("clientProjectConfigurationLockFile")
pub fn client_project_configuration_lock_file(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.lock_file()
}

///|
#export_name("clientProjectConfigurationSelectedProfile")
pub fn client_project_configuration_selected_profile(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.selected_profile()
}

///|
#export_name("clientProjectConfigurationMockCatalogFile")
pub fn client_project_configuration_mock_catalog_file(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.mock_catalog_file()
}

///|
#export_name("clientProjectConfigurationMockDataFile")
pub fn client_project_configuration_mock_data_file(
  value : @publication_host.ClientProjectConfiguration,
) -> String? {
  value.mock_data_file()
}

///|
#export_name("clientProjectConfigurationMockAnswerCount")
pub fn client_project_configuration_mock_answer_count(
  value : @publication_host.ClientProjectConfiguration,
) -> Int32 {
  value.mock_answer_count()
}

///|
/// Original project/profile selection only. No mock records, Provider,
/// authorization or execution resource is installed by these DATA ports.
#export_name("clientProjectProfileSelect")
pub fn client_project_profile_select(
  configuration : @publication_host.ClientProjectConfiguration?,
  requested : String?,
  max_work : Int32,
) -> Result[
  @publication_host.ClientProjectProfileSelection,
  @publication_host.ClientProjectProfileIssue,
] {
  @publication_host.select_client_project_profile(
    configuration, requested, max_work,
  )
}

///|
#export_name("clientProjectProfileMatches")
pub fn client_project_profile_matches(
  value : @publication_host.ClientProjectProfileSelection,
  configuration : @publication_host.ClientProjectConfiguration?,
  requested : String?,
) -> Bool {
  @publication_host.client_project_profile_matches(
    value, configuration, requested,
  )
}

///|
#export_name("clientProjectProfileSelectedName")
pub fn client_project_profile_selected_name(
  value : @publication_host.ClientProjectProfileSelection,
) -> Result[String?, @publication_host.ClientProjectProfileIssue] {
  value.selected_profile()
}

///|
#export_name("clientProjectProfileMockCatalogFile")
pub fn client_project_profile_mock_catalog_file(
  value : @publication_host.ClientProjectProfileSelection,
) -> Result[String?, @publication_host.ClientProjectProfileIssue] {
  value.mock_catalog_file()
}

///|
#export_name("clientProjectProfileMockDataFile")
pub fn client_project_profile_mock_data_file(
  value : @publication_host.ClientProjectProfileSelection,
) -> Result[String?, @publication_host.ClientProjectProfileIssue] {
  value.mock_data_file()
}

///|
#export_name("clientProjectProfileMockAnswerCount")
pub fn client_project_profile_mock_answer_count(
  value : @publication_host.ClientProjectProfileSelection,
) -> Result[Int32, @publication_host.ClientProjectProfileIssue] {
  value.mock_answer_count()
}

///|
#export_name("clientProjectProfileMockAnswerTask")
pub fn client_project_profile_mock_answer_task(
  value : @publication_host.ClientProjectProfileSelection,
  index : Int32,
) -> Result[String?, @publication_host.ClientProjectProfileIssue] {
  value.mock_answer_at(index).map(pair => pair.map(value => value.0))
}

///|
#export_name("clientProjectProfileMockAnswerFile")
pub fn client_project_profile_mock_answer_file(
  value : @publication_host.ClientProjectProfileSelection,
  index : Int32,
) -> Result[String?, @publication_host.ClientProjectProfileIssue] {
  value.mock_answer_at(index).map(pair => pair.map(value => value.1))
}

///|
#export_name("clientProjectProfileRetire")
pub fn client_project_profile_retire(
  value : @publication_host.ClientProjectProfileSelection,
) -> Result[Unit, @publication_host.ClientProjectProfileIssue] {
  @publication_host.retire_client_project_profile(value)
}

///|
#export_name("clientProjectModelRegistryOriginalWire")
pub fn client_project_model_registry_original_wire(
  value : @publication_host.ClientProjectModelRegistry,
) -> String {
  value.original_wire()
}

///|
#export_name("clientProjectModelRegistryTaskCount")
pub fn client_project_model_registry_task_count(
  value : @publication_host.ClientProjectModelRegistry,
) -> Int32 {
  value.task_count()
}

///|
#export_name("clientProjectModelRegistryProviderCount")
pub fn client_project_model_registry_provider_count(
  value : @publication_host.ClientProjectModelRegistry,
) -> Int32 {
  value.provider_count()
}

///|
#export_name("clientProjectModelRegistryDefaultProvider")
pub fn client_project_model_registry_default_provider(
  value : @publication_host.ClientProjectModelRegistry,
) -> String? {
  value.selected_default_provider()
}

///|
#export_name("clientProjectModelRegistryAdmit")
pub fn client_project_model_registry_admit(
  wire : String,
) -> Result[
  @publication_host.ClientProjectModelRegistry,
  @publication_host.ClientProjectBindingsIssue,
] {
  @publication_host.admit_client_project_model_registry(wire)
}

///|
#export_name("clientProjectConfigurationMockAnswerTask")
pub fn client_project_configuration_mock_answer_task(
  value : @publication_host.ClientProjectConfiguration,
  index : Int32,
) -> String? {
  value.mock_answer_at(index).map(pair => pair.0)
}

///|
#export_name("clientProjectConfigurationMockAnswerFile")
pub fn client_project_configuration_mock_answer_file(
  value : @publication_host.ClientProjectConfiguration,
  index : Int32,
) -> String? {
  value.mock_answer_at(index).map(pair => pair.1)
}

///|
#export_name("clientProjectModelRegistryTaskName")
pub fn client_project_model_registry_task_name(
  value : @publication_host.ClientProjectModelRegistry,
  index : Int32,
) -> String? {
  value.task_at(index).map(pair => pair.0)
}

///|
#export_name("clientProjectModelRegistryTaskFile")
pub fn client_project_model_registry_task_file(
  value : @publication_host.ClientProjectModelRegistry,
  index : Int32,
) -> String? {
  value.task_at(index).map(pair => pair.1)
}

///|
#export_name("clientProjectModelRegistryProviderName")
pub fn client_project_model_registry_provider_name(
  value : @publication_host.ClientProjectModelRegistry,
  index : Int32,
) -> String? {
  value.provider_at(index).map(pair => pair.0)
}

///|
#export_name("clientProjectModelRegistryProviderType")
pub fn client_project_model_registry_provider_type(
  value : @publication_host.ClientProjectModelRegistry,
  index : Int32,
) -> String? {
  value.provider_at(index).map(pair => pair.1)
}

///|
#export_name("clientProjectModelRegistryProviderKeyEnvironment")
pub fn client_project_model_registry_provider_key_environment(
  value : @publication_host.ClientProjectModelRegistry,
  index : Int32,
) -> String? {
  match value.provider_at(index) {
    Some((_, _, selected)) => selected
    None => None
  }
}

///|
/// SAME retained catalogue and original entry index; never a JS object cast.
#export_name("clientProjectCatalogRelationDeclarationInput")
pub fn client_project_catalog_relation_declaration_input(
  catalog : @publication_host.ClientProjectCatalog,
  index : Int32,
) -> Result[String, @client_row_source_host.RowHostIssue] {
  guard catalog.at(index) is Some((_, wire)) else {
    return Err(@client_row_source_host.RowHostIssue::InvalidSpecification)
  }
  @client_row_source_host.project_relation_declaration_wire_input(wire)
}
