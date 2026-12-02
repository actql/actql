///|
pub type ClientNodeSubmissionNameHeader = Result[(String, Int64)?, Int]

///|
pub type ClientNodeSubmissionNameObserve = (
  String,
  String,
  Bool,
  (String, Double, Double) -> ClientNodeSubmissionNameHeader,
  ClientNodeSubmissionNameHeader,
) -> ClientNodeSubmissionNameHeader

///|
struct ClientNodeSubmissionNameVacancy {
  key : @publication_host.ClientSubmittedNameKey
  inventory : @publication_host.ClientSubmittedNameInventory
  issued : @publication_host.ClientJournalPhysicalRow
  retained : @publication_host.ClientJournalPhysicalRow
  scope : String
  intent_cid : String
}

///|
struct ClientNodeSubmissionNameAppend {
  vacancy : ClientNodeSubmissionNameVacancy
  body : Bytes
}

///|
/// Read the generated AQLB's paired name counters and its exact selected
/// binding. Common owns the retained row codec and the name/intent relation.
/// The original SQLite holder authenticates the physical preimage.
#export_name("clientReadNodeSubmissionName")
pub fn client_read_node_submission_name(
  namespace_id : String,
  principal : String,
  name : String,
  scope : String,
  intent : @publication_host.ClientSubmittedIntent,
  max_records : Int,
  physical_read : ClientNodeSubmissionPhysicalRead,
  observe : ClientNodeSubmissionNameObserve,
  authenticate : (Bytes) -> Bytes,
  fund_submission : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[(String, String, ClientNodeSubmissionNameVacancy?), Int] {
  if !current() {
    return Err(1)
  }
  guard @publication_host.prepare_client_submitted_name_key(
      namespace_id, principal, name, scope,
    )
    is Ok(key) else {
    return Err(2)
  }
  let read = (namespace_name, key, extent) => {
    client_node_submission_read_point(
      physical_read, namespace_name, key, extent,
    )
  }
  // The AQLB retained-name trigger and the Wasm name scan bound both use
  // this extent. Other Journal counters can have a larger configured limit.
  let max_records = max_records.min(1024)
  let read_header = (namespace_name, key, after) => {
    observe(
      namespace_name,
      key,
      after,
      (name, low, high) => {
        guard client_node_submission_nonnegative_word64(low, high)
          is Some(revision) else {
          return Err(2)
        }
        Ok(Some((name, revision)))
      },
      Ok(None),
    )
  }
  let first = namespace_name => {
    match read_header(namespace_name, "", false) {
      Ok(None) => read_header(namespace_name, "", true)
      observed => observed
    }
  }
  let control = "client_submission_name_custody"
  let names = "client_submission_names"
  let (inventory, issued, retained) = match
    @publication_host.inspect_client_submitted_name_inventory_with_retained(
      key,
      max_records,
      cursor => {
        let observed = match cursor {
          None => first(control)
          Some(previous) => read_header(control, previous, true)
        }
        observed.map(header => {
          header.map(row => {
            let (name, revision) = row
            (name, revision, () => read(control, name, 16L))
          })
        })
      },
      () => first(names),
      key => read_header(names, key, true),
      read,
      2,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let result = @publication_host.inspect_client_submitted_name_selection(
    key,
    inventory,
    scope,
    intent,
    body => Ok(authenticate(body)),
    (namespace_name, key) => {
      read(
        namespace_name,
        key,
        @publication_host.client_submitted_journal_body_bytes(),
      )
    },
    body => {
      @publication_host.decode_client_submitted_journal_row(
        body,
        before_construction=Some(stage => {
          client_fund_node_submitted_journal_decode(stage, fund_submission)
        }),
      ).map_err(_ => 2)
    },
    2,
  )
  if !current() {
    return Err(1)
  }
  result.map(value => {
    match value {
      @publication_host.NameMissing =>
        (
          if inventory.issued >= max_records {
            "full"
          } else {
            "missing"
          },
          "",
          Some({
            key,
            inventory,
            issued,
            retained,
            scope,
            intent_cid: @publication_host.client_submitted_intent_cid(intent),
          }),
        )
      @publication_host.NameConflict => ("conflict", "", None)
      @publication_host.NameHistoryUnavailable => ("unresolvable", "", None)
      @publication_host.NameRetained(reference) =>
        (
          "retained",
          @publication_host.client_submission_reference_record_wire(reference),
          None,
        )
    }
  })
}

///|
/// A new name can be attached only to the exact fresh Preparing plan. The
/// caller stages both visit sequences in the original synchronous Write.
#export_name("clientPrepareNodeSubmissionNameAppend")
pub fn client_prepare_node_submission_name_append(
  vacancy : ClientNodeSubmissionNameVacancy,
  preparing : @publication_host.ClientNodeSubmissionPreparing,
  reference_wire : String,
  max_records : Int,
  authenticate : (Bytes) -> Bytes,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund : (Int, Int, Int) -> Bool,
  current : () -> Bool,
) -> Result[ClientNodeSubmissionNameAppend, String] {
  if !current() {
    return Err("ClientSubmissionEpochUnauthorized")
  }
  if vacancy.inventory.issued >= max_records.min(1024) {
    return Err("ClientSubmissionNameCapacity")
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) &&
    @publication_host.client_node_submission_preparing_matches_reference(
      preparing, reference,
    ) else {
    return Err("ClientSubmissionNameCustodyLost")
  }
  let request_id = @publication_host.client_submission_reference_record_request_id(
    reference,
  )
  let owned_reference = @publication_host.client_submission_reference_record_wire(
    reference,
  )
  let mut same_original = false
  let visited = @publication_host.visit_client_node_submission_preparing_writes(
    preparing,
    (table, key, revision, body) => {
      if table == "client_submitted_intents" {
        same_original = key == request_id &&
          revision is None &&
          (match
            @publication_host.decode_client_submitted_journal_row(
              body,
              before_construction=Some(stage => {
                client_fund_node_submitted_journal_decode(
                  stage, fund_submission,
                )
              }),
            ) {
            Ok(record) =>
              @publication_host.client_submission_reference_record_wire(
                record.reference,
              ) ==
              owned_reference &&
              @publication_host.client_submitted_intent_cid(record.intent) ==
              vacancy.intent_cid
            Err(_) => false
          })
      }
      true
    },
  )
  if !visited || !same_original {
    return Err("ClientSubmissionNameCustodyLost")
  }
  if !fund(16384, 3, 2) {
    return Err("ClientSubmissionNameCapacity")
  }
  guard @publication_host.prepare_client_submitted_name_binding(
      vacancy.key,
      vacancy.scope,
      request_id,
      vacancy.intent_cid,
    )
    is Ok(binding) &&
    @publication_host.client_submitted_name_authentication_input(binding, 8192)
    is Ok(preimage) &&
    @publication_host.client_submitted_name_row_body({
      binding,
      authenticator: authenticate(@utf8.encode(preimage)),
    })
    is Ok(body) else {
    return Err("ClientSubmissionNameCustodyLost")
  }
  if !current() {
    return Err("ClientSubmissionEpochUnauthorized")
  }
  Ok({ vacancy, body, })
}

///|
#export_name("clientVisitNodeSubmissionNameAppend")
pub fn client_visit_node_submission_name_append(
  plan : ClientNodeSubmissionNameAppend,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let control = "client_submission_name_custody"
  let vacancy = plan.vacancy
  let guards : Array[@publication_host.ClientJournalPhysicalExactRow] = [
    { namespace_name: control, row: vacancy.issued, },
    { namespace_name: control, row: vacancy.retained, },
  ]
  client_visit_node_submission_exact_rows(guards, guard_row) &&
  client_visit_node_submission_mutation(
    control,
    vacancy.issued.key,
    Some(vacancy.issued.revision),
    @utf8.encode((vacancy.inventory.issued + 1).to_string()),
    mutation,
  ) &&
  client_visit_node_submission_mutation(
    "client_submission_names",
    vacancy.inventory.index,
    None,
    plan.body,
    mutation,
  )
}
