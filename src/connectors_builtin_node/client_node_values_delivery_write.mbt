///|
pub type ClientNodeDeliveryEvidenceUsage = (
  String,
  FixedArray[Double],
  (FixedArray[Double]) -> Result[
    @publication_host.ClientJournalPhysicalInventory,
    Int32,
  ],
) -> Result[
  @publication_host.ClientJournalPhysicalInventory,
  ClientNodePublicationIssue,
]

///|
pub type ClientNodeDeliveryEvidenceReserve = (
  String,
  String,
  FixedArray[Double],
  Bool,
  (FixedArray[Double]) -> FixedArray[Double],
) -> Bool

///|
pub type ClientNodeDeliveryWriteVote = (
  String,
  String,
  Bool,
  Double,
  Double,
  Bytes,
) -> Bool

///|
pub type ClientNodeDeliveryStageRows = ((ClientNodeDeliveryWriteVote) -> Bool) -> FixedArray[
  Double,
]

///|
fn client_node_delivery_words(values : Array[Int64]) -> Array[Double] {
  let words : Array[Double] = []
  for value in values {
    let word = @publication_host.client_journal_physical_split_word64(
      value.reinterpret_as_uint64(),
    )
    words.push(word.low.to_double())
    words.push(word.high.to_double())
  }
  words
}

///|
fn client_node_delivery_capacity_pair(
  first : Int64,
  second : Int64,
) -> FixedArray[Double] {
  let words = FixedArray::make(4, 0.0)
  set_node_values_payload_capacity_word(words, 0, first)
  set_node_values_payload_capacity_word(words, 2, second)
  words
}

///|
fn client_node_delivery_reservation_successor(
  reservation : @publication_host.ClientPublicationReadEvidenceReservation,
  maximum_reservations : Int64,
  words : FixedArray[Double],
) -> FixedArray[Double] {
  guard reservation.insert_required &&
    words.length() == 8 &&
    client_node_submission_nonnegative_word64(words[0], words[1]) is Some(bytes) &&
    client_node_submission_nonnegative_word64(words[2], words[3])
    is Some(objects) &&
    client_node_submission_nonnegative_word64(words[4], words[5]) is Some(count) &&
    client_node_submission_nonnegative_word64(words[6], words[7]) is Some(total) &&
    count == objects &&
    count <= total &&
    reservation.amount.reserved_objects == 1L &&
    @capacity_arithmetic.journal_reservation_fits(
      (bytes, objects),
      (reservation.amount.reserved_bytes, reservation.amount.reserved_objects),
      (reservation.maximum.reserved_bytes, reservation.maximum.reserved_objects),
    ) &&
    @capacity_arithmetic.journal_reservation_fits(
      (total, 0L),
      (1L, 0L),
      (maximum_reservations, 0L),
    ) else {
    return []
  }
  let successor = FixedArray::make(8, 0.0)
  set_node_values_payload_capacity_word(
    successor,
    0,
    bytes + reservation.amount.reserved_bytes,
  )
  set_node_values_payload_capacity_word(successor, 2, objects + 1L)
  set_node_values_payload_capacity_word(successor, 4, count + 1L)
  set_node_values_payload_capacity_word(successor, 6, total + 1L)
  successor
}

///|
fn client_node_delivery_observe_evidence(
  observe : ClientNodeDeliveryEvidenceUsage,
  scope : String,
  limits : @publication_host.ClientJournalPhysicalInventory,
) -> Result[
  @publication_host.ClientJournalPhysicalInventory,
  ClientNodePublicationIssue,
] {
  observe(
    scope,
    client_node_delivery_capacity_pair(limits.rows, limits.body_bytes),
    words => {
      guard words.length() == 4 &&
        client_node_submission_nonnegative_word64(words[0], words[1])
        is Some(rows) &&
        client_node_submission_nonnegative_word64(words[2], words[3])
        is Some(body_bytes) else {
        return Err(2)
      }
      Ok({ rows, body_bytes, })
    },
  )
}

///|
fn client_node_delivery_stage_rows(
  offer : ClientNodeDeliveryStageRows,
  mutations : Array[@publication_host.ClientJournalPhysicalMutation],
) -> Result[Array[Int64], ClientNodePublicationIssue] {
  let applied = offer(put => {
    for mutation in mutations {
      let expected = mutation.expected_revision
      let words = client_node_delivery_words([expected.unwrap_or(0L)])
      if !put(
          mutation.target.namespace_name,
          mutation.target.key,
          expected is Some(_),
          words[0],
          words[1],
          mutation.body,
        ) {
        return false
      }
    }
    true
  })
  if applied.length() != mutations.length() * 2 {
    return Err(WriteRefused)
  }
  let revisions : Array[Int64] = []
  for ordinal in 0..<mutations.length() {
    guard client_node_submission_nonnegative_word64(
        applied[ordinal * 2],
        applied[ordinal * 2 + 1],
      )
      is Some(revision) else {
      return Err(WriteRefused)
    }
    revisions.push(revision)
  }
  Ok(revisions)
}

///|
/// Stage the existing Common first delivery in the caller's original AQLP
/// Write. Only the physical return can acknowledge the retained preparation.
#export_name("clientStageNodeValuesSdkFirstDelivery")
pub fn client_stage_node_values_sdk_first_delivery(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  clock : @publication_host.ClientLocalNodeReadClock,
  requested_at : String,
  result_name : String,
  format : String,
  principal : String,
  purpose : String,
  attempt_id : String,
  max_bytes : Int32,
  max_results : Int32,
  max_reservations : Int32,
  read : ClientNodePublicationRead,
  observe_usage : ClientNodeDeliveryEvidenceUsage,
  reserve : ClientNodeDeliveryEvidenceReserve,
  stage_rows : ClientNodeDeliveryStageRows,
  current : () -> Bool,
) -> Result[
  @client_local_run.LocalNodeValuesSDKDelivery?,
  @client_local_run.LocalSDKReadDeliveryIssue[ClientNodePublicationIssue],
] {
  let maximum = max_reservations.to_int64()
  let prepared = @client_local_run.prepare_local_node_values_sdk_first_delivery(
    saved,
    account,
    owner,
    view,
    clock,
    requested_at,
    result_name,
    format,
    principal,
    purpose,
    attempt_id,
    max_bytes,
    max_results,
    maximum,
    (namespace_name, key, bound) => {
      read.point(namespace_name, key, bound.to_int64())
    },
    (scope, limits) => {
      client_node_delivery_observe_evidence(observe_usage, scope, limits).map_err(_ => {
          WriteRefused
        },
      )
    },
    (reservation, mutations) => {
      let key = reservation.key
      if !reserve(
          key.namespace_name,
          key.key,
          client_node_delivery_capacity_pair(
            reservation.amount.reserved_bytes,
            reservation.amount.reserved_objects,
          ),
          reservation.insert_required,
          words => {
            client_node_delivery_reservation_successor(
              reservation, maximum, words,
            )
          },
        ) {
        return Err(WriteRefused)
      }
      client_node_delivery_stage_rows(stage_rows, mutations)
    },
    () => if current() { Ok(()) } else { Err(PublisherChanged) },
    WriteRefused,
  )
  match prepared {
    Ok(delivery) => Ok(Some(delivery))
    Err(Store(Preparation(Expired))) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
#export_name("clientAcknowledgeNodeValuesSdkFirstDelivery")
pub fn client_acknowledge_node_values_sdk_first_delivery(
  original : @client_local_run.LocalNodeValuesSDKDelivery,
  confirmed : Bool,
) -> Bool {
  original.observe_first_commit(
    if confirmed {
      @client_local_run.FirstCommitConfirmed
    } else {
      @client_local_run.FirstCommitUnknown
    },
  )
}
