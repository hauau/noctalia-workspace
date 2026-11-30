//! Workspace selection semantics, independent of Hyprland IPC and Noctalia rendering.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

const SCRATCHPAD: &str = "special:special";

#[derive(Deserialize)]
pub struct Options {
    pub output: Option<String>,
    pub show_empty: bool,
    pub empty_count: f64,
    pub workspace_names: BTreeMap<String, String>,
    pub scratchpad_label: String,
    #[serde(default)]
    pub number_animation_duration: u64,
}

#[derive(Default, Deserialize)]
pub struct Workspace {
    // Hyprland omits numeric IDs for special workspaces. include() reserves zero
    // for the default scratchpad and excludes other special workspaces.
    #[serde(default)]
    pub id: i64,
    pub name: Option<String>,
    #[serde(default)]
    pub windows: u32,
}

impl Workspace {
    fn name(&self) -> String {
        self.name.clone().unwrap_or_else(|| self.id.to_string())
    }
}

#[derive(Deserialize)]
pub struct Client {
    pub workspace: Workspace,
    pub mapped: Option<bool>,
    #[serde(default)]
    pub size: Vec<i64>,
    #[serde(default)]
    pub class: String,
    #[serde(default, rename = "initialClass")]
    pub initial_class: String,
}

#[derive(Deserialize)]
pub struct Monitor {
    pub name: String,
    #[serde(default)]
    pub focused: bool,
    #[serde(rename = "activeWorkspace")]
    pub active_workspace: Workspace,
    #[serde(default, rename = "specialWorkspace")]
    pub special_workspace: Workspace,
}

pub struct Snapshot {
    pub clients: Vec<Client>,
    pub workspaces: Vec<Workspace>,
    pub monitors: Vec<Monitor>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Row {
    pub id: i64,
    pub name: String,
    pub target: String,
    pub occupied: bool,
    pub active: bool,
    pub label: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub app: Option<String>,
    #[serde(skip)]
    area: i64,
}

fn include<'a>(rows: &'a mut BTreeMap<i64, Row>, workspace: &Workspace) -> Option<&'a mut Row> {
    let scratchpad = workspace.name.as_deref() == Some(SCRATCHPAD);
    if !scratchpad
        && (workspace.id == 0
            || workspace
                .name
                .as_deref()
                .is_some_and(|name| name.starts_with("special:")))
    {
        return None;
    }
    let id = if scratchpad { 0 } else { workspace.id };
    Some(rows.entry(id).or_insert_with(|| {
        let name = workspace.name();
        Row {
            id,
            target: if scratchpad {
                SCRATCHPAD.into()
            } else if workspace.id > 0 {
                workspace.id.to_string()
            } else {
                format!("name:{name}")
            },
            name,
            occupied: false,
            active: false,
            label: String::new(),
            app: None,
            area: -1,
        }
    }))
}

pub fn build(snapshot: &Snapshot, options: &Options) -> Vec<Row> {
    let mut rows = BTreeMap::new();
    for workspace in &snapshot.workspaces {
        if let Some(row) = include(&mut rows, workspace) {
            row.occupied = workspace.windows > 0;
        }
    }
    let monitor = snapshot
        .monitors
        .iter()
        .find(|monitor| match &options.output {
            Some(output) => &monitor.name == output,
            None => monitor.focused,
        })
        .or_else(|| snapshot.monitors.first());
    let normal_active_id =
        monitor.and_then(|monitor| include(&mut rows, &monitor.active_workspace).map(|row| row.id));
    // A visible scratchpad owns focus; only one pill may expand at a time.
    let active_id = monitor
        .and_then(|monitor| include(&mut rows, &monitor.special_workspace).map(|row| row.id))
        .or(normal_active_id);
    for client in &snapshot.clients {
        if client.mapped == Some(false) {
            continue;
        }
        if let Some(row) = include(&mut rows, &client.workspace) {
            row.occupied = true;
            let area = client.size.first().copied().unwrap_or(0)
                * client.size.get(1).copied().unwrap_or(0);
            // Equal areas keep the first client, as in the original workspace selector.
            if area > row.area {
                row.area = area;
                row.app = Some(
                    if client.class.is_empty() {
                        &client.initial_class
                    } else {
                        &client.class
                    }
                    .clone(),
                );
            }
        }
    }
    let limit = options.empty_count.floor().clamp(1.0, 10.0) as i64;
    if options.show_empty {
        for id in 1..=limit {
            include(
                &mut rows,
                &Workspace {
                    id,
                    ..Workspace::default()
                },
            );
        }
    }
    // The scratchpad is a separate trailing pill, not workspace zero.
    let scratchpad = rows.remove(&0);
    rows.into_values()
        .chain(scratchpad)
        .filter_map(|mut row| {
            row.active = Some(row.id) == active_id;
            let empty_slot = options.show_empty && (1..=limit).contains(&row.id);
            if !row.occupied && !row.active && !empty_slot {
                return None;
            }
            row.label = if row.id == 0 {
                options.scratchpad_label.clone()
            } else {
                options
                    .workspace_names
                    .get(&row.id.to_string())
                    .or_else(|| options.workspace_names.get(&row.name))
                    .cloned()
                    .unwrap_or_default()
            };
            row.area = -1; // Dominant area is bookkeeping, not part of the visible snapshot identity.
            Some(row)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{from_value, json};

    fn fixture() -> (Snapshot, Options) {
        (Snapshot {
            clients: from_value(json!([
                {"workspace":{"id":1},"class":"firefox","size":[1000,700]},
                {"workspace":{"id":1},"class":"Alacritty","size":[300,300]},
                {"workspace":{"id":2},"class":"code","size":[500,500]},
                {"workspace":{"id":2},"class":"closed","size":[3000,3000],"mapped":false},
                {"workspace":{"id":11},"class":"org.telegram.desktop","size":[900,800]},
                {"workspace":{"id":-99,"name":"special:scratch"},"class":"scratch","size":[9999,9999]}
            ])).unwrap(),
            workspaces: from_value(json!([
                {"id":1,"windows":2},{"id":2,"windows":1},{"id":8},{"id":11,"windows":1},
                {"id":-99,"name":"special:scratch","windows":1}
            ])).unwrap(),
            monitors: from_value(json!([
                {"name":"DP-1","activeWorkspace":{"id":1}},
                {"name":"DP-2","focused":true,"activeWorkspace":{"id":8}}
            ])).unwrap(),
        }, Options {
            output: Some("DP-2".into()), show_empty: true, empty_count: 10.0, workspace_names: BTreeMap::new(),
            scratchpad_label: "Scratchpad".into(),
            number_animation_duration: 120,
        })
    }

    #[test]
    fn special_workspaces_without_numeric_ids_do_not_break_normal_workspaces() {
        let (mut snapshot, options) = fixture();
        let expected = build(&snapshot, &options);
        let special = json!({
            "address": "special:special",
            "type": "special",
            "name": "special:special"
        });
        snapshot.clients.push(from_value(json!({
            "workspace": special,
            "class": "firefox",
            "mapped": true,
            "size": [2498, 1343]
        })).unwrap());
        snapshot.workspaces.push(from_value(json!({
            "address": "special:special",
            "type": "special",
            "name": "special:special",
            "windows": 1
        })).unwrap());
        let rows = build(&snapshot, &options);
        let (scratchpad, numbered) = rows.split_last().unwrap();
        assert_eq!(numbered, expected);
        assert_eq!(
            (
                scratchpad.target.as_str(),
                scratchpad.label.as_str(),
                scratchpad.app.as_deref(),
                scratchpad.occupied,
                scratchpad.active,
            ),
            ("special:special", "Scratchpad", Some("firefox"), true, false)
        );
        assert!(from_value::<Client>(json!({
            "workspace": { "id": "invalid", "name": "1" }
        })).is_err(), "malformed numeric IDs must still be reported");
    }

    #[test]
    fn empty_scratchpad_is_visible_only_while_open_on_the_bar_monitor() {
        let (mut snapshot, mut options) = fixture();
        snapshot.monitors[0].special_workspace = from_value(json!({
            "name": "special:special"
        })).unwrap();
        options.scratchpad_label = "Hidden apps".into();
        options.workspace_names.insert(SCRATCHPAD.into(), "Not the scratchpad label".into());

        // Opening a special workspace must not activate the pill on another output.
        assert!(!build(&snapshot, &options).iter().any(|row| row.target == SCRATCHPAD));
        options.output = Some("DP-1".into());
        let mut rows = build(&snapshot, &options);
        assert_eq!(
            rows.iter().filter(|row| row.active).map(|row| row.target.as_str()).collect::<Vec<_>>(),
            [SCRATCHPAD]
        );
        let scratchpad = rows.pop().unwrap();
        assert_eq!(scratchpad.target, SCRATCHPAD);
        assert_eq!(scratchpad.label, "Hidden apps");
        assert!(scratchpad.active);
        assert!(!scratchpad.occupied);

        options.scratchpad_label.clear();
        assert_eq!(build(&snapshot, &options).last().unwrap().label, "");

        snapshot.monitors[0].special_workspace = Workspace::default();
        assert!(!build(&snapshot, &options).iter().any(|row| row.target == SCRATCHPAD));
    }

    #[test]
    fn dominant_icons_follow_resize_and_keep_first_on_ties() {
        let (mut snapshot, options) = fixture();
        let rows = build(&snapshot, &options);
        assert_eq!(
            rows.iter().map(|row| row.id).collect::<Vec<_>>(),
            (1..=11).collect::<Vec<_>>()
        );
        assert_eq!(rows[0].app.as_deref(), Some("firefox"));
        assert_eq!(rows[1].app.as_deref(), Some("code"));
        assert_eq!(rows[10].app.as_deref(), Some("org.telegram.desktop"));
        assert!(rows[7].active && !rows[7].occupied);
        snapshot.clients[1].size = vec![2000, 1000];
        assert_eq!(
            build(&snapshot, &options)[0].app.as_deref(),
            Some("Alacritty")
        );
        snapshot.clients[1].size = vec![1000, 700];
        assert_eq!(
            build(&snapshot, &options)[0].app.as_deref(),
            Some("firefox")
        );
        snapshot.clients[0].class.clear();
        snapshot.clients[0].initial_class = "InitialApp".into();
        assert_eq!(
            build(&snapshot, &options)[0].app.as_deref(),
            Some("InitialApp")
        );
    }

    #[test]
    fn empty_slots_do_not_hide_occupied_or_active_workspaces() {
        let (snapshot, mut options) = fixture();
        options.show_empty = false;
        assert_eq!(
            build(&snapshot, &options)
                .iter()
                .map(|row| row.id)
                .collect::<Vec<_>>(),
            [1, 2, 8, 11]
        );
        options.show_empty = true;
        options.empty_count = 3.9;
        assert_eq!(
            build(&snapshot, &options)
                .iter()
                .map(|row| row.id)
                .collect::<Vec<_>>(),
            [1, 2, 3, 8, 11]
        );
        options.empty_count = 99.0;
        assert_eq!(
            build(&snapshot, &options)
                .iter()
                .map(|row| row.id)
                .collect::<Vec<_>>(),
            (1..=11).collect::<Vec<_>>()
        );
    }

    #[test]
    fn labels_preserve_identity_and_active_selection_follows_output() {
        let (mut snapshot, mut options) = fixture();
        options.workspace_names.insert("1".into(), "Web".into());
        options.workspace_names.insert("8".into(), "Notes".into());
        let rows = build(&snapshot, &options);
        assert_eq!(
            (&*rows[0].name, &*rows[0].target, &*rows[0].label),
            ("1", "1", "Web")
        );
        assert_eq!(rows[7].label, "Notes");
        options.output = Some("DP-1".into());
        assert!(build(&snapshot, &options)[0].active);
        options.output = None;
        assert!(build(&snapshot, &options)[7].active);
        snapshot.workspaces.push(Workspace {
            id: -1337,
            name: Some("project".into()),
            windows: 1,
        });
        options
            .workspace_names
            .insert("project".into(), "Named".into());
        let named = build(&snapshot, &options).remove(0);
        assert_eq!((&*named.target, &*named.label), ("name:project", "Named"));
    }
}
