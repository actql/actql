///|
// Both Source and Values assembly pass original facts to the same journal
// cancellation/publication fence. No path defines its own cancellation terminal.
priv enum NativeClientWorkPublicationServiceIssue[E] {
  Work(E)
  Journal(NativeClientRunJournalIssue)
  Service(@native_publication.NativeRunPublicationIssue)
}

///|
type NativeClientPublicationFenceResult = Result[
  @native_publication.NativeRunPublicationResult,
  @native_publication.NativeRunPublicationIssue,
]

///|
type NativeClientPublicationFence = (
  String,
  () -> NativeClientPublicationFenceResult,
  (NativeClientBorrowedJournalWrite) -> NativeClientPublicationFenceResult,
) -> NativeClientPublicationFenceResult

///|
fn native_client_independent_publication_commit(
  store : @publication_store.Store,
) -> Result[
  @native_publication.NativeRunPublicationCommitAccess,
  @native_publication.NativeRunPublicationIssue,
] {
  if store.uses_combined_publication() {
    Err(CommitFenceUnavailable)
  } else {
    Ok(@native_publication.native_run_publication_store_commit_access(store))
  }
}

///|
fn[E] install_native_client_work_publication_service(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  current_authorization : () -> Bool,
  require_current : () -> Result[Unit, E],
  store : @publication_store.Store,
  namespace_id : String,
  authorize : (@native_publication.NativeRunPublicationAuthorization) -> Bool,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  original_host~ : NativeLocalHostConnection? = None,
  original_operation~ : NativeLocalStoreOperation? = None,
  request_authorize~ : ((
    @publication.PublicationRequestContext,
    @native_publication.NativeRunPublicationAuthorization,
  ) -> Bool)? = None,
  bind_original~ : ((String) -> Result[Unit, E])? = None,
  fence_original~ : NativeClientPublicationFence? = None,
  terminal~ : NativeAtomicValuesTerminal? = None,
) -> Result[
  @native_publication.NativeRunPublicationService,
  NativeClientWorkPublicationServiceIssue[E],
] {
  if require_current() is Err(issue) {
    return Err(Work(issue))
  }
  let observation = match
    install_native_client_cancellation_publication(
      store, namespace_id, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let binding = observation.binding.unwrap()
  let bound : Result[Unit, NativeClientWorkPublicationServiceIssue[E]] = match
    bind_original {
    Some(bind) => bind(binding).map_err(issue => Work(issue))
    None =>
      journal
      .bind_publication(
        request,
        binding,
        current_authorization,
        standalone_journal_access(journal.database),
      )
      .map_err(issue => Journal(issue))
  }
  if bound is Err(issue) {
    return Err(issue)
  }
  let work_current = () => require_current() is Ok(_)
  let authorize_original = (
    fact : @native_publication.NativeRunPublicationAuthorization,
    current : () -> Bool,
  ) => {
    fact.namespace_id == namespace_id &&
    fact.authority_scope_cid ==
    @host.client_request_authority_scope_cid(request) &&
    fact.run_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    current() &&
    authorize(fact) &&
    current()
  }
  let authorize_work = fact => authorize_original(fact, work_current)
  let authority = match request_authorize {
    None =>
      @native_publication.install_native_run_publication_authority(
        authorize_work,
      )
    Some(callback) => {
      let authorize_request = (context, fact, current : () -> Bool) => {
        current() && callback(context, fact) && current()
      }
      let observe_committed = terminal.map(terminal => {
        // The acknowledged atomic Write has already completed this claim.
        // Lend only the current publisher to the subsequent Store observation.
        let current = () => {
          if terminal.model_claim is Some(_) &&
            terminal.committed() is Some((saved, _)) &&
            saved.has_published_manifest() {
            terminal.publisher.current()
          } else {
            work_current()
          }
        }
        (context, fact) => {
          authorize_original(fact, current) &&
          authorize_request(context, fact, current)
        }
      })
      @native_publication.install_native_run_publication_context_authority(
        authorize_work,
        (context, fact) => authorize_request(context, fact, work_current),
        observe_committed~,
      )
    }
  }
  let committed_context = if store.uses_combined_publication() {
    guard original_host is Some(host) &&
      physical_equal(host.journal, journal) &&
      fence_original is Some(_) else {
      return Err(Service(@native_publication.InvalidConfiguration))
    }
    let limits : @publication.CommittedPublicationLimits = {
      wire_bytes: max_wire_bytes,
      nodes: max_nodes,
      depth: max_depth,
    }
    Some(publication_request => {
      guard journal.transaction_active &&
        journal.publication_read_locked &&
        journal.operation_record is Some(run) &&
        run.local_run_policy_originals is Some(policy) else {
        return Err(@native_publication.CommitFenceUnavailable)
      }
      if journal.borrow_admitted_run_decode(None) is Err(_) {
        return Err(@native_publication.CommitFenceUnavailable)
      }
      let parent = match host.session.parent.private_ownership() {
        Ok(value) => value
        Err(issue) =>
          return Err(
            @native_publication.Store(@publication_store.Filesystem(issue)),
          )
      }
      let original = match
        store.select_committed_publication_store(
          host.session.journal_installation,
          (parent.device, parent.inode),
          namespace_id,
        ) {
        Ok(value) => value
        Err(issue) => return Err(@native_publication.Store(issue))
      }
      @host.bind_client_committed_run_write_context(
        original,
        run.request,
        run.definition,
        policy,
        run.publication_binding,
        publication_request,
        limits,
      ).map_err(_ => @native_publication.AccessDenied)
    })
  } else {
    None
  }
  let refused = @native_publication.native_run_publication_refused_commit_access(
    CommitFenceUnavailable,
  )
  let independent_commit = native_client_independent_publication_commit(store).unwrap_or(
    refused,
  )
  let borrowed_commit = (write : NativeClientBorrowedJournalWrite) => {
    committed_context
    .map(context => {
      let rows = write.rows
      @native_publication.native_run_publication_journal_commit_access(
        store,
        rows,
        context,
        retain_confirmation=write.publication_confirmation.map(slot => {
          expected => {
            slot.val = Some({
              expected,
              verify: terminal_row => {
                store.confirm_journal_publication(rows, expected, terminal_row~)
              },
            })
          }
        }),
      )
    })
    .unwrap_or(refused)
  }
  let save_cancellation = match (original_host, original_operation) {
    (Some(host), Some(operation)) if store.uses_combined_publication() => {
      let observed = Ref(None)
      Some(() => {
        operation.observe_save_cancellation(
          host, request, definition, binding, namespace_id, observed,
        )
      })
    }
    _ => None
  }
  @native_publication.install_native_run_publication_service(
    store,
    authority,
    max_wire_bytes,
    max_nodes,
    max_depth,
    client_request=Some(request),
    save_cancellation~,
    save_binding=save_cancellation.map(_ => binding),
    store_current=Some(() => {
      if committed_context is Some(_) &&
        journal.transaction_active &&
        journal.publication_read_locked {
        store.journal_publication_current(journal.database)
      } else {
        store.retained_data_current()
      }
    }),
    commit_guard=commit => {
      match fence_original {
        None =>
          journal.fence_publication(
            request,
            definition,
            binding,
            current_authorization,
            () => commit(independent_commit),
          )
        Some(fence) =>
          fence(binding, () => commit(independent_commit), write => {
            commit(borrowed_commit(write))
          })
      }
    },
  ).map_err(issue => Service(issue))
}
