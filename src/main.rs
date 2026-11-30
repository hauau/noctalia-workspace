//! Build with `cargo build --release` in this repository, then reload the plugin.
//! Noctalia loads `workspace-icons/` as a path source. Luau retains native icon lookup and
//! animation; this binary owns the workspace model and all Hyprland IPC.
//!
//! `observe <options-json>` writes `{rows,error}` on workspace changes and a JSON
//! number (0..1) per Super transition frame. A one-second direct-socket snapshot
//! catches resizes. Explicit `snapshot` results never overwrite the hint phase.
//! `focus <workspace-target>` dispatches a switch.

mod hypr;
mod model;

use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::time::{Duration, Instant};

use serde::Serialize;

use hypr::Hyprland;
use model::{Options, Row};

const SNAPSHOT_INTERVAL: Duration = Duration::from_secs(1);
const EVENT_COALESCE: Duration = Duration::from_millis(16);
const HINT_FRAME: Duration = Duration::from_millis(16);

// Bar update() is suspended during panel transitions, including the launcher
// opened by releasing Super. Pace hints on the existing IPC poll, only in flight.
struct HintMotion {
    duration: Duration,
    phase: f64,
    target: f64,
    end: Instant,
    next: Option<Instant>,
}

impl HintMotion {
    fn new(duration: Duration, now: Instant) -> Self {
        Self { duration, phase: 0.0, target: 0.0, end: now, next: None }
    }

    fn set_held(&mut self, held: bool, now: Instant) {
        let target = if held { 1.0 } else { 0.0 };
        if self.target == target {
            return;
        }
        // Reverse from the last frame sent, never an unseen extrapolated frame.
        self.target = target;
        self.end = now + self.duration.mul_f64((target - self.phase).abs());
        self.next = (self.phase != target).then(|| self.end.min(now + HINT_FRAME));
    }

    fn sample(&mut self, now: Instant) -> Option<f64> {
        if now < self.next? {
            return None;
        }
        if now >= self.end {
            self.phase = self.target;
            self.next = None;
        } else {
            let remaining = (self.end - now).as_secs_f64() / self.duration.as_secs_f64();
            self.phase = if self.target == 0.0 { remaining } else { 1.0 - remaining };
            self.next = Some(self.end.min(now + HINT_FRAME));
        }
        Some(self.phase)
    }
}

#[derive(PartialEq, Serialize)]
struct State {
    rows: Vec<Row>,
    error: Option<String>,
}

fn snapshot(hypr: &Hyprland, options: &Options) -> State {
    match hypr.snapshot() {
        Ok(snapshot) => State {
            rows: model::build(&snapshot, options),
            error: None,
        },
        Err(error) => State {
            rows: Vec::new(),
            error: Some(format!("Could not read Hyprland workspace data: {error}")),
        },
    }
}

fn emit(out: &mut impl Write, packet: &impl Serialize) -> io::Result<()> {
    serde_json::to_writer(&mut *out, packet)?;
    out.write_all(b"\n")?;
    out.flush()
}

fn observe(hypr: &Hyprland, options: &Options) -> io::Result<()> {
    // Subscribe before the initial snapshot, so switches during startup are not lost.
    let mut events = hypr
        .events()
        .map_err(|error| {
            eprintln!(
                "Hyprland event socket unavailable; snapshots still refresh once a second: {error}"
            );
            error
        })
        .ok();
    let mut hints = HintMotion::new(Duration::from_millis(options.number_animation_duration), Instant::now());
    if events.is_some() {
        hypr.request_super_state()?;
    }
    let mut buffer = Vec::with_capacity(4096);
    let mut bytes = [0u8; 4096];
    let mut next_snapshot = Instant::now();
    let mut previous = None;
    let mut out = io::stdout().lock();
    loop {
        let now = Instant::now();
        if let Some(phase) = hints.sample(now) {
            emit(&mut out, &phase)?;
        }
        if now >= next_snapshot {
            let updated = snapshot(hypr, options);
            if previous.as_ref() != Some(&updated) {
                emit(&mut out, &updated)?;
                previous = Some(updated);
            }
            next_snapshot = Instant::now() + SNAPSHOT_INTERVAL;
        }
        let deadline = hints.next.map_or(next_snapshot, |frame| frame.min(next_snapshot));
        let wait = deadline.saturating_duration_since(Instant::now());
        // Round up sub-millisecond waits; floor rounding would spin until the deadline.
        let timeout = wait
            .as_millis()
            .saturating_add(u128::from(wait.subsec_nanos() % 1_000_000 != 0))
            as i32;
        let mut fd = libc::pollfd {
            fd: events.as_ref().map_or(-1, AsRawFd::as_raw_fd),
            events: libc::POLLIN,
            revents: 0,
        };
        let ready = unsafe { libc::poll(&mut fd, 1, timeout) };
        if ready < 0 {
            let error = io::Error::last_os_error();
            if error.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(error);
        }
        if ready == 0 {
            continue;
        }
        let mut relevant = false;
        let mut disconnected = false;
        if let Some(stream) = &mut events {
            loop {
                match stream.read(&mut bytes) {
                    Ok(0) => {
                        disconnected = true;
                        break;
                    }
                    Ok(count) => {
                        buffer.extend_from_slice(&bytes[..count]);
                        let mut consumed = 0;
                        for line in buffer.split_inclusive(|&byte| byte == b'\n') {
                            if !line.ends_with(b"\n") {
                                break;
                            }
                            if let Some(held) = hypr::super_event(line) {
                                hints.set_held(held, Instant::now());
                            } else {
                                relevant |= hypr::relevant_event(line);
                            }
                            consumed += line.len();
                        }
                        buffer.drain(..consumed);
                    }
                    Err(error) if error.kind() == io::ErrorKind::WouldBlock => break,
                    Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
                    Err(_) => {
                        disconnected = true;
                        break;
                    }
                }
            }
        }
        if disconnected || fd.revents & (libc::POLLHUP | libc::POLLERR | libc::POLLNVAL) != 0 {
            events = None;
            buffer.clear();
            eprintln!("Hyprland events disconnected; snapshots still refresh once a second.");
            hints.set_held(false, Instant::now());
        }
        if relevant {
            next_snapshot = next_snapshot.min(Instant::now() + EVENT_COALESCE);
        }
    }
}

fn run() -> io::Result<()> {
    let mut args = std::env::args().skip(1);
    let command = args.next();
    let argument = args.next();
    let Some(argument) = argument.filter(|_| args.next().is_none()) else {
        return Err(io::Error::other(
            "usage: noctalia-workspace-icons {observe|snapshot} <options-json> | focus <target>",
        ));
    };
    let hypr = Hyprland::from_env()?;
    match command.as_deref() {
        Some("focus") => hypr.focus(&argument),
        Some("observe" | "snapshot") => {
            let options = serde_json::from_str(&argument)
                .map_err(|error| io::Error::new(io::ErrorKind::InvalidInput, error))?;
            if command.as_deref() == Some("observe") {
                observe(&hypr, &options)
            } else {
                emit(&mut io::stdout().lock(), &snapshot(&hypr, &options))
            }
        }
        _ => Err(io::Error::other("unknown workspace command")),
    }
}

fn main() {
    if let Err(error) = run() {
        if error.kind() != io::ErrorKind::BrokenPipe {
            eprintln!("{error}");
            std::process::exit(1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn release_frames_and_reversals_do_not_need_workspace_updates() {
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let mut hints = HintMotion::new(Duration::from_millis(64), start);
        hints.set_held(true, start);
        assert_eq!(hints.sample(at(16)), Some(0.25));
        hints.set_held(false, at(30)); // between frames; don't advance to 30/64
        assert_eq!(hints.sample(at(45)), None);
        assert_eq!(hints.sample(at(46)), Some(0.0));
        assert_eq!(hints.next, None);

        hints.set_held(true, at(100));
        assert_eq!(hints.sample(at(164)), Some(1.0));
        assert_eq!(hints.next, None);
        hints.set_held(false, at(900));
        for (ms, phase) in [(916, 0.75), (932, 0.5), (948, 0.25), (964, 0.0)] {
            assert_eq!(hints.next, Some(at(ms)));
            assert_eq!(hints.sample(at(ms)), Some(phase));
            hints.set_held(false, at(ms)); // repeated input cannot restart it
        }
        assert_eq!(hints.next, None);
    }

    #[test]
    fn zero_duration_emits_only_endpoints() {
        let now = Instant::now();
        let mut hints = HintMotion::new(Duration::ZERO, now);
        for (held, phase) in [(true, 1.0), (false, 0.0)] {
            hints.set_held(held, now);
            assert_eq!(hints.sample(now), Some(phase));
            assert_eq!(hints.next, None);
        }
    }
}
