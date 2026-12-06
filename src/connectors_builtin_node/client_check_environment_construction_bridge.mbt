///|
fn client_check_environment_capacity(
  retained : @check_environment.RegistryConstructionExtent,
  peak : @check_environment.RegistryConstructionExtent,
) -> @execution.ExecutionCapacity? {
  guard @execution.preparation_representation_cost({
      record_headers: retained.record_headers,
      reference_slots: retained.reference_slots,
      scalar_words: retained.scalar_words,
      owned_utf16_units: retained.owned_utf16_units,
      owned_wire_bytes: retained.owned_wire_bytes,
    })
    is Some(retained_bytes) &&
    @execution.preparation_representation_cost({
      record_headers: peak.record_headers,
      reference_slots: peak.reference_slots,
      scalar_words: peak.scalar_words,
      owned_utf16_units: peak.owned_utf16_units,
      owned_wire_bytes: peak.owned_wire_bytes,
    })
    is Some(peak_bytes) else {
    return None
  }
  @execution.execution_capacity(retained_bytes, peak_bytes)
}

///|
#external
pub type CheckPublishedResourceAlias

///|
#external
pub type CheckAuthorizedResourceRead

///|
#external
pub type CheckPublishedResourceSource

///|
#external
priv type CheckResourceReadOwner

///|
extern "js" fn CheckPublishedResourceAlias::read(
  self : Self,
  accept : (String, String) -> Unit,
) -> Unit = "(alias, accept) => accept(alias.sourceRef, alias.sourceViewContractCid)"

///|
extern "js" fn CheckAuthorizedResourceRead::read(
  self : Self,
  accept : (String, String, String, CheckResourceReadOwner) -> Unit,
) -> Unit = "(read, accept) => accept(read.sourceRef, read.resource, read.connection, read.authorization)"

///|
extern "js" fn CheckPublishedResourceSource::read(
  self : Self,
  accept : (
    CheckResourceReadOwner?,
    String?,
    @check_environment.InstalledResourceCatalogReader?,
  ) -> Unit,
) -> Unit = "(source, accept) => accept(source.sourceAccess?.authorization, source.sourceAccess?.connection, source.resourceCatalog)"

///|
extern "js" fn CheckPublishedResourceSource::admits(
  self : Self,
  source_ref : String,
) -> Bool = "(source, ref) => source.admitsSource?.(ref) === true"

///|
#export_name("clientProgramCheckResourceAliases")
pub fn client_program_check_resource_aliases(
  environment : @program_check.CheckEnvironment,
  prepared : @source_publication.PreparedPublishedQueryEnvironment,
  sources : FixedArray[CheckPublishedResourceSource],
  authorized : FixedArray[CheckAuthorizedResourceRead],
  aliases : FixedArray[CheckPublishedResourceAlias],
) -> FixedArray[Int32]? {
  let access : Array[@local_preparation.ClientCheckResourceAccess] = []
  for read in authorized {
    read.read((source_ref, name, connection, owner) => {
      let selected : Ref[@check_environment.InstalledResourceCatalogReader?] = Ref(
        None,
      )
      for source in sources {
        source.read((authorization, installed_connection, catalog) => {
          if authorization is Some(original) &&
            physical_equal(owner, original) &&
            installed_connection == Some(connection) &&
            source.admits(source_ref) {
            selected.val = catalog
          }
        })
        if selected.val is Some(_) {
          break
        }
      }
      access.push({ source_ref, name, catalog: selected.val, })
    })
  }
  let published : Array[@local_preparation.ClientCheckResourceAlias] = []
  for entry in aliases {
    entry.read((source_ref, view_cid) => {
      published.push({ source_ref, view_cid, })
    })
  }
  @local_preparation.client_check_resource_aliases(
    environment, prepared, published, access,
  ).map(indices => FixedArray::from_array(indices[:]))
}

///|
/// Exact same-input geometry supplied by the funded immutable document owner.
/// The opaque quantity is composed into its existing SourceMaterial debit;
/// this function cannot create a reservation, parse a body or grant admission.
#export_name("clientProgramCheckEnvironmentWireConstructionCapacity")
pub fn client_program_check_environment_wire_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  fields : Int32,
  objects : Int32,
  arrays : Int32,
  root_fields : Int32,
  max_fields : Int32,
  key_utf16_units : Int32,
  max_key_utf16_units : Int32,
  members : Int32,
  snapshots : Int32,
  catalogs : Int32,
  manifest_entries : Int32,
) -> @execution.ExecutionCapacity? {
  let geometry : @check_environment.WireAdmissionConstructionGeometry = {
    bytes,
    nodes,
    depth,
    fields,
    objects,
    arrays,
    root_fields,
    max_fields,
    key_utf16_units,
    max_key_utf16_units,
    members,
    snapshots,
    catalogs,
    manifest_entries,
  }
  guard @check_environment.wire_admission_construction_extent(geometry)
    is Some(peak) &&
    @check_environment.wire_admission_retained_extent(geometry)
    is Some(retained) else {
    return None
  }
  client_check_environment_capacity(retained, peak)
}

///|
/// Called only after the SAME SourceMaterial owner reserves the wire recipe.
/// The compatibility entry uses this identical bounded reader. It returns the
/// real original wire, never a same-shaped replacement or selected Catalog.
#export_name("clientProgramReadCheckEnvironmentWire")
pub fn client_program_read_check_environment_wire(
  body : String,
  evidence_bundle_cid : String,
) -> @check_environment.WireEnvironment? {
  @publication_host.admit_client_check_environment_wire(
    body, evidence_bundle_cid,
  )
}

///|
fn client_check_environment_add_extent(
  left : @check_environment.RegistryConstructionExtent,
  right : @check_environment.RegistryConstructionExtent,
) -> @check_environment.RegistryConstructionExtent {
  {
    record_headers: left.record_headers + right.record_headers,
    reference_slots: left.reference_slots + right.reference_slots,
    scalar_words: left.scalar_words + right.scalar_words,
    owned_utf16_units: left.owned_utf16_units + right.owned_utf16_units,
    owned_wire_bytes: left.owned_wire_bytes + right.owned_wire_bytes,
  }
}

///|
/// Initial Source/Effect composition has no ModelTask declarations. A later
/// Model owner must supply its own populated constructor inventory. Absence of
/// this quote is refusal, never an implicit zero-cost ModelTask admission.
#export_name("clientProgramCheckEnvironmentFromWireConstructionCapacity")
pub fn client_program_check_environment_from_wire_construction_capacity(
  original : @check_environment.WireEnvironment,
) -> @execution.ExecutionCapacity? {
  guard @check_environment.empty_model_tasks_construction_extent(original)
    is Some(peak) &&
    @check_environment.empty_model_tasks_retained_extent(original)
    is Some(retained) else {
    return None
  }
  client_check_environment_capacity(
    client_check_environment_add_extent(
      retained,
      @publication_host.client_check_environment_wrapper_construction_extent(
        false,
      ),
    ),
    client_check_environment_add_extent(
      peak,
      @publication_host.client_check_environment_wrapper_construction_extent(
        true,
      ),
    ),
  )
}

///|
/// Private installed composition cut: same wire, same seven selected flags and
/// the original empty ModelTask reader. The full public compatibility entry
/// continues to admit populated ModelTasks through its separate owner/path.
#export_name("clientProgramCheckEnvironmentFromWire")
pub fn client_program_check_environment_from_wire(
  original : @check_environment.WireEnvironment,
  text_time : Bool,
  veca : Bool,
  rela : Bool,
  sga : Bool,
  tea : Bool,
  calendar : Bool,
  text_rank : Bool,
) -> @program_check.CheckEnvironment? {
  if @check_environment.member_count(
      original,
      @check_environment.ModelTaskContracts,
    ) !=
    0 ||
    (sga && !selected_sga_supported()) {
    return None
  }
  @publication_host.admit_client_check_environment_from_wire(
    original,
    { text_time, veca, },
    { rela, sga, tea, calendar, text_rank, },
  )
}

///|
/// Final installed profile selection on the SAME funded canonical wire. Keep
/// the public compatibility entry's selected graph/SGA/numeric checks; this
/// empty-ModelTask cut cannot substitute an independently read document.
#export_name("clientProgramCheckEnvironmentFromWireWithGraphProfile")
pub fn client_program_check_environment_from_wire_with_graph_profile(
  original : @check_environment.WireEnvironment,
  text_time : Bool,
  veca : Bool,
  rela : Bool,
  sga : Bool,
  tea : Bool,
  calendar : Bool,
  text_rank : Bool,
  numeric_profile_cid : String,
  graph_law_cid : String,
) -> @program_check.CheckEnvironment? {
  if !selected_graph_supported() ||
    graph_law_cid != @graph_contract.law_cid() ||
    (sga && !selected_sga_supported()) ||
    @check_environment.member_count(
      original,
      @check_environment.ModelTaskContracts,
    ) !=
    0 {
    return None
  }
  @publication_host.admit_client_check_environment_from_wire_with_numeric_profile_cid(
    original,
    { text_time, veca, },
    { rela, sga, tea, calendar, text_rank, },
    numeric_profile_cid,
    graph=true,
  )
}

///|
/// Populated Model metadata has its own full construction inventory. An empty
/// proof cannot price it, and this recipe cannot substitute an empty original.
#export_name("clientProgramCheckEnvironmentModelFromWireConstructionCapacity")
pub fn client_program_check_environment_model_from_wire_construction_capacity(
  original : @check_environment.WireEnvironment,
) -> @execution.ExecutionCapacity? {
  if @check_environment.member_count(
      original,
      @check_environment.ModelTaskContracts,
    ) ==
    0 {
    return None
  }
  guard @check_environment.model_tasks_admission_construction_extent(original)
    is Some(peak) else {
    return None
  }
  client_check_environment_capacity(
    client_check_environment_add_extent(
      client_check_environment_add_extent(peak, {
        record_headers: 2L,
        reference_slots: 1L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
      @publication_host.client_check_environment_wrapper_construction_extent(
        false,
      ),
    ),
    client_check_environment_add_extent(
      client_check_environment_add_extent(peak, {
        record_headers: 2L,
        reference_slots: 1L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
      @publication_host.client_check_environment_wrapper_construction_extent(
        true,
      ),
    ),
  )
}

///|
/// The SAME complete Core checker with identical profile/pin checks. Only the
/// populated original belongs to this constructor domain.
#export_name("clientProgramCheckEnvironmentModelFromWireWithGraphProfile")
pub fn client_program_check_environment_model_from_wire_with_graph_profile(
  original : @check_environment.WireEnvironment,
  text_time : Bool,
  veca : Bool,
  rela : Bool,
  sga : Bool,
  tea : Bool,
  calendar : Bool,
  text_rank : Bool,
  numeric_profile_cid : String,
  graph_law_cid : String,
) -> @program_check.CheckEnvironment? {
  if !selected_graph_supported() ||
    graph_law_cid != @graph_contract.law_cid() ||
    (sga && !selected_sga_supported()) ||
    @check_environment.member_count(
      original,
      @check_environment.ModelTaskContracts,
    ) ==
    0 {
    return None
  }
  @publication_host.admit_client_check_environment_from_wire_with_numeric_profile_cid(
    original,
    { text_time, veca, },
    { rela, sga, tea, calendar, text_rank, },
    numeric_profile_cid,
    graph=true,
  )
}
