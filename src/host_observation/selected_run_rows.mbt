///|
/// One ingress's count of rows returned by confirmed Run-definition reads.
pub struct SelectedRunRowsObservation {
  original : (String, String, String)?
  returned_rows : Int64
}

///|
priv enum SelectedRunRowsState {
  Empty
  Counted(SelectedRunRowsObservation)
  Overflow
}

///|
struct SelectedRunRows {
  mut state : SelectedRunRowsState
}

///|
pub fn selected_run_rows() -> SelectedRunRows {
  { state: Empty, }
}

///|
pub fn SelectedRunRows::record(
  self : SelectedRunRows,
  original : (String, String, String),
  returned_rows : Int64,
) -> Bool {
  let limit = 9007199254740991L
  guard returned_rows >= 0L &&
    returned_rows <= limit &&
    observation_cid(original.1) &&
    observation_cid(original.2) else {
    return false
  }
  match self.state {
    Empty => {
      self.state = Counted({ original: Some(original), returned_rows, })
      true
    }
    Counted(previous) => {
      if returned_rows > limit - previous.returned_rows {
        self.state = Overflow
        return false
      }
      self.state = Counted({
        original: if previous.original == Some(original) {
          previous.original
        } else {
          None
        },
        returned_rows: previous.returned_rows + returned_rows,
      })
      true
    }
    Overflow => false
  }
}

///|
pub fn SelectedRunRows::observation(
  self : SelectedRunRows,
) -> SelectedRunRowsObservation? {
  match self.state {
    Counted(result) => Some(result)
    Empty | Overflow => None
  }
}
