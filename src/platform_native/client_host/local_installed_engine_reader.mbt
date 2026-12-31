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
  installation : NativeLocalResidentSourceInstallation
  planning : @native_engine.RegisteredNativeQueryPlanning?
  receive : @native_engine.RegisteredNativeQueryReceive
}

///|
priv suberror AmbiguousEngineBinding {
  DuplicateCheckedView
}

///|
fn installed_engine_binding(
  bindings : Array[NativeLocalResidentSourceBinding],
  reference : String,
  cid : String,
) -> NativeLocalResidentSourceBinding? raise AmbiguousEngineBinding {
  let mut selected = None
  for source in bindings {
    if source.source_ref == reference && source.source_contract_cid == cid {
      guard selected is None else { raise DuplicateCheckedView }
      selected = Some(source)
    }
  }
  selected
}

///|
/// Instantiate the SDK port at the original receipt type. A Whole operation
/// returns its RowRun. A Query operation lends the approved input on the
/// existing Ledger. Neither receipt can substitute for the other.
fn[Request, Receipt] installed_engine_source(
  binding : NativeLocalResidentSourceBinding,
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
    describe: reference => {
      if binding.source_ref == reference {
        Some(binding)
      } else {
        None
      }
    },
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
  binding => {
    let site = installed_engine_source(binding, (
      task : @resident.ResidentSourceAcquisitionTask,
    ) => task.acquire_cooperative())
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
    {
      max_rows: receive.max_rows(),
      scratch_bytes: binding.memory_bytes,
      effect: Some(prepare),
      query: (_, _, index, requirement, protocols, bodies, fragment) => {
        // Recovery keeps the already checked Query envelope. The saved
        // receipt funds the receiver and never admits a new physical read.
        if port.physical is None {
          guard @local.installed_pending_query_capture_capacity(
              requirement, 0L, 0L,
            )
            is Some(capacity) else {
            raise FilePreparationStop(Capacity)
          }
          return ({ input: RestoredQuery(capacity), }, capacity, 0L, 0L, None)
        }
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
    }
  }
}
