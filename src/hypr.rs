//! Direct Hyprland Unix-socket requests; no `hyprctl` subprocesses.

use std::env;
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

use crate::model::Snapshot;

pub struct Hyprland {
    pub socket_dir: PathBuf,
}

impl Hyprland {
    pub fn from_env() -> io::Result<Self> {
        let runtime = env::var_os("XDG_RUNTIME_DIR")
            .ok_or_else(|| io::Error::other("XDG_RUNTIME_DIR is not set"))?;
        let signature = env::var_os("HYPRLAND_INSTANCE_SIGNATURE")
            .ok_or_else(|| io::Error::other("HYPRLAND_INSTANCE_SIGNATURE is not set"))?;
        Ok(Self {
            socket_dir: PathBuf::from(runtime).join("hypr").join(signature),
        })
    }

    fn request(&self, command: &str) -> io::Result<String> {
        let mut socket = UnixStream::connect(self.socket_dir.join(".socket.sock"))?;
        socket.set_read_timeout(Some(Duration::from_secs(1)))?;
        socket.set_write_timeout(Some(Duration::from_secs(1)))?;
        socket.write_all(command.as_bytes())?;
        let mut reply = String::new();
        socket.read_to_string(&mut reply)?;
        Ok(reply)
    }

    fn query<T: serde::de::DeserializeOwned>(&self, command: &str) -> io::Result<T> {
        serde_json::from_str(&self.request(command)?).map_err(|error| {
            io::Error::new(io::ErrorKind::InvalidData, format!("{command}: {error}"))
        })
    }

    pub fn snapshot(&self) -> io::Result<Snapshot> {
        // Deserialize only the fields the widget needs.
        Ok(Snapshot {
            clients: self.query("j/clients")?,
            workspaces: self.query("j/workspaces")?,
            monitors: self.query("j/monitors")?,
        })
    }

    pub fn events(&self) -> io::Result<UnixStream> {
        let socket = UnixStream::connect(self.socket_dir.join(".socket2.sock"))?;
        socket.set_nonblocking(true)?;
        Ok(socket)
    }

    pub fn request_super_state(&self) -> io::Result<()> {
        // eval discards return values; reply on the already-subscribed event socket.
        let reply = self.request(concat!(
            "eval local held = hl.is_key_down(\"Super_L\") or hl.is_key_down(\"Super_R\"); ",
            "hl.dispatch(hl.dsp.event(\"workspace-icons:super:\" .. (held and \"1\" or \"0\")))"
        ))?;
        if reply.trim() == "ok" {
            Ok(())
        } else {
            Err(io::Error::other(reply))
        }
    }

    pub fn focus(&self, target: &str) -> io::Result<()> {
        // Match the Lua-config dispatcher used by the original widget. Encode Lua strings
        // rather than interpolating workspace names as expressions or shell commands.
        let expression = if let Some(name) = target.strip_prefix("special:") {
            format!(
                "eval hl.dispatch(hl.dsp.workspace.toggle_special({}))",
                lua_string(if name == "special" { "" } else { name })
            )
        } else {
            format!(
                "eval hl.dispatch(hl.dsp.focus({{ workspace = {} }}))",
                lua_string(target)
            )
        };
        let reply = self.request(&expression)?;
        if reply.trim() == "ok" {
            Ok(())
        } else {
            Err(io::Error::other(reply))
        }
    }
}

fn lua_string(text: &str) -> String {
    let mut encoded = String::with_capacity(text.len() + 2);
    encoded.push('"');
    for ch in text.chars() {
        match ch {
            '"' => encoded.push_str("\\\""),
            '\\' => encoded.push_str("\\\\"),
            '\0'..='\u{1f}' | '\u{7f}' => {
                use std::fmt::Write;
                write!(encoded, "\\{:03}", ch as u32).unwrap();
            }
            _ => encoded.push(ch),
        }
    }
    encoded.push('"');
    encoded
}

pub fn super_event(line: &[u8]) -> Option<bool> {
    let payload = line.strip_prefix(b"custom>>workspace-icons:super:")?;
    match payload.strip_suffix(b"\n").unwrap_or(payload) {
        b"1" => Some(true),
        b"0" => Some(false),
        _ => None,
    }
}

pub fn relevant_event(line: &[u8]) -> bool {
    let name = line.split(|&byte| byte == b'>').next().unwrap_or_default();
    let name = name.strip_suffix(b"v2").unwrap_or(name);
    matches!(
        name,
        b"workspace"
            | b"activespecial"
            | b"focusedmon"
            | b"createworkspace"
            | b"destroyworkspace"
            | b"moveworkspace"
            | b"renameworkspace"
            | b"movewindow"
            | b"openwindow"
            | b"closewindow"
            | b"changefloatingmode"
            | b"fullscreen"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn workspace_names_cannot_escape_the_lua_dispatcher() {
        assert_eq!(
            lua_string("name:my \"project\"\\path\n9"),
            "\"name:my \\\"project\\\"\\\\path\\0109\""
        );
        assert_eq!(lua_string("name:Проект"), "\"name:Проект\"");
    }

    #[test]
    fn super_transitions_ignore_unrelated_and_malformed_events() {
        assert_eq!(super_event(b"custom>>workspace-icons:super:1\n"), Some(true));
        assert_eq!(super_event(b"custom>>workspace-icons:super:0\n"), Some(false));
        assert_eq!(super_event(b"custom>>workspace-icons:super:1"), Some(true));
        for line in [
            &b"workspace>>1\n"[..],
            b"custom>>other-plugin:super:1\n",
            b"custom>>workspace-icons:super:10\n",
            b"custom>>workspace-icons:super:\n",
        ] {
            assert_eq!(super_event(line), None);
        }
    }
}
