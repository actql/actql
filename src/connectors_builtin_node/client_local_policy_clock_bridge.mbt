///|
#export_name("clientSelectLocalNodePublicationClock")
pub fn client_select_local_node_publication_clock(
  observed_at : String,
  retain_until : String?,
) -> Result[
  (
    @publication_host.ClientLocalNodePublicationClock,
    String,
    String,
    String,
    String,
  ),
  Unit,
] {
  guard @publication_host.select_client_local_node_publication_clock(
      observed_at, retain_until,
    )
    is Some(clock) else {
    return Err(())
  }
  let (available, deletion, ceiling, metadata) = clock.bounds()
  Ok((clock, available, deletion, ceiling, metadata))
}

///|
#export_name("clientSelectLocalNodeReadClock")
pub fn client_select_local_node_read_clock(
  authorized_at : String,
) -> Result[(@publication_host.ClientLocalNodeReadClock, String), Unit] {
  guard @publication_host.select_client_local_node_read_clock(authorized_at)
    is Some(clock) else {
    return Err(())
  }
  let (_, expiry) = clock.selection()
  Ok((clock, expiry))
}
