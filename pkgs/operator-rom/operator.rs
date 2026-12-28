use std::{path::Path, time::Duration};

use crate::types::OperatorOutcome;

// The operator owns a private, atomically replaced file. Never forward
// producer-supplied terminal controls or unbounded data into a frame.
pub(super) fn status(path: Option<&Path>) -> Option<String> {
  let path = path?;
  let meta = std::fs::metadata(path).ok()?;
  if !meta.is_file() || meta.len() > 512 {
    return None;
  }
  // Expire the snapshot independently of the process which publishes it.
  // A stalled adapter cannot keep an old number alive indefinitely.
  let age = std::time::SystemTime::now().duration_since(meta.modified().ok()?);
  if !age.is_ok_and(|age| age <= Duration::from_secs(4)) {
    return Some("Telemetry unavailable (stale snapshot)".to_owned());
  }
  let text = std::fs::read_to_string(path).ok()?;
  let line = text.trim_end_matches('\n');
  (!line.is_empty() && line.len() <= 511 && line.bytes().all(|b| (32..=126).contains(&b)))
    .then(|| line.to_owned())
}

pub(super) fn outcome() -> Option<OperatorOutcome> {
  // The adapter publishes the verified result before closing stdin. Missing
  // or malformed results cannot manufacture a successful operation.
  std::env::var_os("NIXFILES_ROM_OUTCOME_FILE").map(|path| {
    if std::fs::read_to_string(path).is_ok_and(|text| text == "verified\n") {
      OperatorOutcome::Verified
    } else {
      OperatorOutcome::Stopped
    }
  })
}

// Live logs need a carriage return before every line feed, but the TTY
// may already perform that translation. Do not mutate the shared terminal
// mode or emit a redundant CR into synchronized terminal transactions.
pub(super) fn live_log_newline() -> &'static [u8] {
  let mut attributes = std::mem::MaybeUninit::<libc::termios>::uninit();
  // SAFETY: tcgetattr writes a termios to a valid, aligned out pointer.
  if unsafe { libc::tcgetattr(libc::STDERR_FILENO, attributes.as_mut_ptr()) } == 0 {
    // SAFETY: a successful tcgetattr initialized the structure.
    let flags = unsafe { attributes.assume_init() }.c_oflag;
    if flags & (libc::OPOST | libc::ONLCR) == (libc::OPOST | libc::ONLCR) {
      return b"\n";
    }
  }
  b"\r\n"
}
