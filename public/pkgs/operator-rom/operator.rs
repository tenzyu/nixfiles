use std::{path::Path, time::Duration};

use ratatui_core::style::Color;
use super::Theme;

/// The native adapter owns the phase result; diagnostics are not exit status.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum OperatorOutcome {
  Verified,
  Stopped,
}

impl OperatorOutcome {
  pub(crate) fn summary(self, duration: &str, theme: &Theme) -> (String, Color) {
    match self {
      Self::Verified => (format!("Finished after {duration}"), theme.completed),
      Self::Stopped => (format!("Observation ended after {duration}"), theme.muted),
    }
  }
}

// ROM constructs plain and ANSI render configurations by copying fields.
// Bound the wire record and keep it copyable without shared mutable state.
#[derive(Debug, Clone, Copy)]
pub struct Status([u8; 512]);

impl Status {
  fn parse(line: &str) -> Option<Self> {
    if line.is_empty() || line.len() > 511 || !line.bytes().all(|b| (32..=126).contains(&b)) {
      return None;
    }
    let mut bytes = [0; 512];
    bytes[..line.len()].copy_from_slice(line.as_bytes());
    Some(Self(bytes))
  }

  pub(crate) fn text(&self) -> &str {
    std::str::from_utf8(&self.0).expect("validated ASCII").trim_end_matches('\0')
  }
}

// The operator owns a private, atomically replaced file. Never forward
// producer-supplied terminal controls or unbounded data into a frame.
pub(crate) fn status(path: Option<&Path>) -> Option<Status> {
  let path = path?;
  let meta = std::fs::metadata(path).ok()?;
  if !meta.is_file() || meta.len() > 512 {
    return None;
  }
  // Expire the snapshot independently of the process which publishes it.
  // A stalled adapter cannot keep an old number alive indefinitely.
  let age = std::time::SystemTime::now().duration_since(meta.modified().ok()?);
  if !age.is_ok_and(|age| age <= Duration::from_secs(4)) {
    return Status::parse("Telemetry unavailable (stale snapshot)");
  }
  let text = std::fs::read_to_string(path).ok()?;
  Status::parse(text.trim_end_matches('\n'))
}

pub(crate) fn outcome() -> Option<OperatorOutcome> {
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
pub(crate) fn live_log_newline() -> &'static [u8] {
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

#[cfg(test)]
mod tests {
  use super::Status;
  use crate::{display::{render_frame, render_live_frame}, state::State, types::RenderConfig};

  #[test]
  fn status_rejects_control_characters_and_oversized_records() {
    for input in ["", "a\nb", "a\x1b", "a\0", &"x".repeat(512)] {
      assert!(Status::parse(input).is_none());
    }
    let limit = "x".repeat(511);
    assert_eq!(Status::parse(&limit).unwrap().text(), limit);
  }

  #[test]
  fn host_status_reserves_the_footer_without_changing_final_summary() {
    let config = RenderConfig {
      operator_status: Status::parse("neko7 host RX 500 Mbps"),
      ..RenderConfig::default()
    };
    let state = State::new();
    for max_height in [2, 3, 8, 20] {
      let live = render_live_frame(&state, &config, 0.0, 79, (max_height, max_height), false);
      assert!(live.text().ends_with("neko7 host RX 500 Mbps"), "{}", live.text());
      assert!(live.height <= max_height);
    }
    let narrow = render_frame(&state, &config, 0.0, 10, 2, false);
    assert!(narrow.text().ends_with("neko7 host"), "{}", narrow.text());
    assert!(narrow.height <= 2);
    let cramped = render_frame(&state, &config, 0.0, 79, 1, false);
    assert!(!cramped.text().contains("neko7 host"));
    let final_frame = render_frame(&state, &config, 0.0, 79, 3, true);
    assert!(!final_frame.text().contains("neko7 host"));
    assert!(final_frame.text().contains("Finished"));
  }
}
