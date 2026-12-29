///|
/// The plan retains this exact physical input and borrows its original
/// Holding until the Host has returned the capture.
type NativeRegisteredRead = async (@resident.ResidentSourceAcquisitionTask) -> Result[
  @resident.ResidentOpenedSourceInput,
  (@resident.ResidentSourceComputeIssue, () -> Bool),
] noraise

///|
priv struct NativeBorrowedQuery {
  original : @resident.ResidentPhysicalSourceInput
  acquire : NativeRegisteredRead
  installation : NativeLocalCooperativeResidentSourceInstallation?
}

///|
fn installed_engine_binding(
  bindings : Array[NativeLocalResidentSourceBinding],
  reference : String,
) -> NativeLocalResidentSourceBinding? {
  bindings.iter().find_first(source => source.source_ref == reference)
}

///|
/// Instantiate the SDK port at the original receipt type. A Whole operation
/// returns its RowRun. A Query operation lends the approved input on the
/// existing Ledger. Neither receipt can substitute for the other.
fn[Request, Receipt] installed_engine_source(
  settings : NativeLocalResidentSourceSettings,
  read : async (Request) -> Receipt noraise,
) -> @reader.InstalledSource[
  NativeLocalResidentSourceBinding,
  Request,
  Receipt,
  NativeLocalSiteKeyedRequest,
  NativeLocalSiteKeyedOutcome,
  @source_publication.AdoptedPublishedStoreReference,
] {
  {
    collections: [],
    describe: reference => installed_engine_binding(settings.sources, reference),
    read,
    read_keyed: _ => {
      capture: None,
      close: () => true,
      stopped: true,
      failure: Some(SourceUnavailable),
    },
  }
}

///|
fn installed_engine_reader(
  port : NativeRegisteredInput,
) -> NativeLocalRequestReadPort {
  let settings = port.original.settings
  let site = installed_engine_source(settings, (
    task : @resident.ResidentSourceAcquisitionTask,
  ) => task.acquire_cooperative())
  (reference, cid) => {
    guard (site.describe)(reference) is Some(binding) &&
      binding.source_contract_cid == cid else {
      return None
    }
    let receive = (settings.source_engine.query_receive)(settings.compute)
    let prepare = fn(
      index,
      requirement,
      protocols,
      bodies,
      fragment,
    ) raise LocalFilePreparationStop {
      port.prepare_query(
        binding,
        index,
        requirement,
        protocols,
        bodies,
        fragment,
        receive,
        site.read,
      )
    }
    Some({
      max_rows: receive.max_rows(),
      scratch_bytes: binding.memory_bytes,
      effect: Some(prepare),
      query: (_, _, index, requirement, protocols, bodies, fragment) => {
        let (capacity, input, demand) = prepare(
          index, requirement, protocols, bodies, fragment,
        )
        (
          { input: BorrowInput(input), },
          capacity,
          0L,
          demand.scratch_bytes,
          Some(demand),
        )
      },
      whole: (prepared, source, contracts, serialization, input_only) => {
        let physical = port.physical.map(open => {
          native_local_file_preparation_result(open())
        })
        let (input, bytes, demand) = native_local_file_preparation_result(
          prepare_resident_whole_input(
            prepared,
            settings,
            binding,
            physical,
            source,
            contracts,
            serialization~,
            input_only~,
          ),
        )
        (input, bytes, demand.scratch_bytes, Some(demand))
      },
    })
  }
}
