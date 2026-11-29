///|
// The receive owner holds one physical observation through Reader finish.
// A listed file also carries the outstanding loan on its original listing.
priv enum NativeFileReadObservation {
  RelationDocumentFile(@files.NativeFileObservation)
  ListedOrdinaryFile(NativeListedFileRead, @files.NativeOrdinaryFileObservation)
}

///|
fn NativeFileReadObservation::from_listed_file(
  loan : NativeListedFileRead,
  root : @files.Root,
) -> Result[NativeFileReadObservation, NativeRelationFileIssue] {
  loan
  .observe_file(root)
  .map(observation => ListedOrdinaryFile(loan, observation))
}

///|
fn NativeFileReadObservation::size(
  self : Self,
) -> Result[Int64, NativeRelationFileIssue] {
  match self {
    RelationDocumentFile(file) =>
      file
      .generation()
      .map(value => value.size)
      .map_err(issue => Filesystem(issue))
    ListedOrdinaryFile(_, file) =>
      file
      .metadata()
      .map(value => value.size)
      .map_err(issue => Filesystem(issue))
  }
}

///|
fn NativeFileReadObservation::open_reader_with_custody(
  self : Self,
) -> Result[@files.Reader, @files.NativeReaderOpenFailure] {
  match self {
    RelationDocumentFile(file) => file.open_reader_with_custody()
    ListedOrdinaryFile(_, file) => file.open_reader_with_custody()
  }
}

///|
fn NativeFileReadObservation::check_listed_current(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  match self {
    RelationDocumentFile(_) => Ok(())
    ListedOrdinaryFile(loan, _) => loan.check_current()
  }
}

///|
fn NativeFileReadObservation::check_reader(
  self : Self,
  reader : @files.Reader,
) -> Result[Unit, NativeRelationFileIssue] {
  match self {
    RelationDocumentFile(file) =>
      file.check_reader(reader).map_err(issue => Filesystem(issue))
    ListedOrdinaryFile(loan, file) =>
      loan
      .check_current()
      .bind(_ => file.check_reader(reader).map_err(issue => Filesystem(issue)))
  }
}
