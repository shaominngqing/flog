//! Event-layer action helpers (clipboard, replay, mock, copy logs).
//!
//! Extracted from `event/mod.rs` in Phase 3 Step 3.6 Task 5 to keep the
//! dispatcher small. These are invoked by `apply::apply_click_region`
//! and from keyboard handlers.

use crate::app::App;

/// Copy text to system clipboard (pbcopy on macOS, xclip on Linux).
pub(super) fn copy_to_clipboard(text: &str) -> String {
    let result = std::process::Command::new("pbcopy")
        .stdin(std::process::Stdio::piped())
        .spawn()
        .and_then(|mut child| {
            use std::io::Write;
            if let Some(ref mut stdin) = child.stdin {
                stdin.write_all(text.as_bytes())?;
            }
            child.wait()
        });

    match result {
        Ok(_) => "Copied to clipboard".to_string(),
        Err(_) => {
            let r2 = std::process::Command::new("xclip")
                .args(["-selection", "clipboard"])
                .stdin(std::process::Stdio::piped())
                .spawn()
                .and_then(|mut child| {
                    use std::io::Write;
                    if let Some(ref mut stdin) = child.stdin {
                        stdin.write_all(text.as_bytes())?;
                    }
                    child.wait()
                });
            match r2 {
                Ok(_) => "Copied to clipboard".to_string(),
                Err(_) => "Copy failed (no pbcopy/xclip)".to_string(),
            }
        }
    }
}

/// Replay the currently selected HTTP request.
pub(super) fn replay_selected(app: &mut App) {
    if !app.has_connected_client() {
        app.show_status("Replay unavailable — no client connected".to_string());
        return;
    }

    let indices = app.network.filtered_indices(&app.network_store).to_vec();
    if let Some(&idx) = indices.get(app.network.selected) {
        if let Some(entry) = app.network_store.get(idx).cloned() {
            if entry.protocol == crate::domain::network::Protocol::Http {
                if let Some(handle) = app.get_active_handle() {
                    handle.send_replay(
                        entry.method.clone(),
                        entry.url.clone(),
                        entry.request_headers.clone(),
                        entry.request_body.clone(),
                    );
                    app.show_status("Replaying request...".to_string());
                }
            } else {
                app.show_status("Replay is only available for HTTP requests".to_string());
            }
        }
    }
}

/// Copy selected network request as cURL command.
pub(super) fn copy_as_curl(app: &mut App) {
    let indices = app.network.filtered_indices(&app.network_store).to_vec();
    let entry = if let Some(&idx) = indices.get(app.network.selected) {
        app.network_store.get(idx).cloned()
    } else {
        None
    };

    let entry = match entry {
        Some(e) => e,
        None => {
            app.show_status("No request selected".to_string());
            return;
        }
    };

    if entry.protocol != crate::domain::network::Protocol::Http {
        app.show_status("Copy as cURL is only available for HTTP requests".to_string());
        return;
    }

    let cmd = build_curl_command(&entry);

    let msg = copy_to_clipboard(&cmd);
    app.show_status(format!("cURL {}", msg));
}

fn build_curl_command(entry: &crate::domain::network::NetworkEntry) -> String {
    let mut cmd = format!("curl -X {} '{}'", entry.method, entry.url);

    // Add headers
    if let Some(ref headers_json) = entry.request_headers {
        if let Ok(serde_json::Value::Object(map)) = serde_json::from_str(headers_json) {
            for (key, val) in &map {
                let val_str = match val {
                    serde_json::Value::String(s) => s.clone(),
                    serde_json::Value::Array(arr) => {
                        // Dio stores headers as arrays
                        arr.iter()
                            .filter_map(|v| v.as_str())
                            .collect::<Vec<_>>()
                            .join(", ")
                    }
                    other => other.to_string(),
                };
                cmd.push_str(&format!(" \\\n  -H '{}: {}'", key, val_str));
            }
        }
    }

    // Add body
    if let Some(ref body) = entry.request_body {
        if !body.is_empty() {
            let escaped = body.replace('\'', "'\\''");
            cmd.push_str(&format!(" \\\n  -d '{}'", escaped));
        }
    }

    cmd
}

/// Copy selected network request's response body to clipboard.
pub(super) fn copy_response(app: &mut App) {
    let indices = app.network.filtered_indices(&app.network_store).to_vec();
    let entry = if let Some(&idx) = indices.get(app.network.selected) {
        app.network_store.get(idx).cloned()
    } else {
        None
    };

    let entry = match entry {
        Some(e) => e,
        None => {
            app.show_status("No request selected".to_string());
            return;
        }
    };

    // SSE: copy merged text (if in merged mode) or all chunk data
    if entry.protocol == crate::domain::network::Protocol::Sse && !entry.sse_chunks.is_empty() {
        let chunks_data: Vec<&str> = entry.sse_chunks.iter().map(|c| c.data.as_str()).collect();
        let text = if app.network.sse_merged_mode {
            let rule_key = entry
                .path
                .split('?')
                .next()
                .unwrap_or(&entry.path)
                .to_string();
            if let Some(rule) = app.network.sse_merge_rules.get(&rule_key) {
                crate::domain::sse_merge::merge_field(&chunks_data, &rule.field_path)
            } else {
                chunks_data.join("\n")
            }
        } else {
            chunks_data.join("\n")
        };
        if text.is_empty() {
            app.show_status("No SSE data".to_string());
            return;
        }
        let msg = copy_to_clipboard(&text);
        app.show_status(format!("Response {}", msg));
        return;
    }

    // WS: copy chat summary (if in chat mode) or all message data
    if entry.protocol == crate::domain::network::Protocol::Ws && !entry.ws_messages.is_empty() {
        let text = if app.network.ws_chat_mode {
            let msgs: Vec<(crate::domain::network::WsDirection, &str, u64)> = entry
                .ws_messages
                .iter()
                .map(|m| (m.direction, m.data.as_str(), m.size))
                .collect();
            let groups = crate::domain::ws_chat::group_messages(&msgs);
            let mut lines = Vec::new();
            for group in &groups {
                let arrow = match group.direction {
                    crate::domain::network::WsDirection::Send => "\u{2192}",
                    crate::domain::network::WsDirection::Recv => "\u{2190}",
                };
                if group.is_binary {
                    let total_kb = group.total_size as f64 / 1024.0;
                    lines.push(format!(
                        "{} {} [binary {:.1}KB]",
                        arrow, group.type_label, total_kb
                    ));
                } else if let Some(ref merged) = group.merged_delta {
                    lines.push(format!(
                        "{} {} (\u{00d7}{})",
                        arrow,
                        group.type_label,
                        group.msg_indices.len()
                    ));
                    if !merged.is_empty() {
                        lines.push(merged.clone());
                    }
                } else {
                    for &mi in &group.msg_indices {
                        if let Some(msg) = entry.ws_messages.get(mi) {
                            let preview = crate::domain::ws_chat::preview_message(&msg.data, 200);
                            lines.push(format!("{} {}", arrow, preview));
                        }
                    }
                }
            }
            lines.join("\n")
        } else {
            entry
                .ws_messages
                .iter()
                .map(|m| m.data.as_str())
                .collect::<Vec<_>>()
                .join("\n")
        };
        if text.is_empty() {
            app.show_status("No WS data".to_string());
            return;
        }
        let msg = copy_to_clipboard(&text);
        app.show_status(format!("Response {}", msg));
        return;
    }

    let body = entry.response_body.as_deref().unwrap_or("");
    if body.is_empty() {
        app.show_status("No response body".to_string());
        return;
    }

    // Try pretty-print JSON
    let text = if let Ok(value) = serde_json::from_str::<serde_json::Value>(body) {
        serde_json::to_string_pretty(&value).unwrap_or_else(|_| body.to_string())
    } else {
        body.to_string()
    };

    let msg = copy_to_clipboard(&text);
    app.show_status(format!("Response {}", msg));
}

#[cfg(test)]
#[path = "actions_tests.rs"]
mod tests;

/// Trigger mock rule sync to connected clients.
pub(super) fn trigger_mock_sync(app: &App) {
    if let Some(handle) = app.get_active_handle() {
        let json = app.mock_rules.to_json_string();
        handle.send_mock_sync(json);
    }
}

/// Create a mock rule from the currently selected network request and open editor.
pub(super) fn mock_from_selected(app: &mut App) {
    if !app.has_connected_client() {
        app.show_status("Mock unavailable — no client connected".to_string());
        return;
    }

    let indices = app.network.filtered_indices(&app.network_store).to_vec();
    let entry = if let Some(&idx) = indices.get(app.network.selected) {
        app.network_store.get(idx).cloned()
    } else {
        None
    };

    let entry = match entry {
        Some(e) => e,
        None => {
            app.show_status("No request selected".to_string());
            return;
        }
    };

    if entry.protocol != crate::domain::network::Protocol::Http {
        app.show_status("Mock is only available for HTTP requests".to_string());
        return;
    }

    let url_pattern = entry
        .path
        .split('?')
        .next()
        .unwrap_or(&entry.path)
        .to_string();
    let method = if entry.method.is_empty() {
        None
    } else {
        Some(entry.method.clone())
    };

    // Dedup: check if a rule with same URL pattern + method already exists
    let already_exists = app
        .mock_rules
        .rules()
        .iter()
        .any(|r| r.url_pattern == url_pattern && r.method == method);
    if already_exists {
        app.show_status(format!("Rule already exists: {}", url_pattern));
        app.network.show_mock_rules_panel = true;
        app.network.show_detail = false;
        return;
    }

    let status_code = entry.http_status.unwrap_or(200);
    let response_body = entry
        .response_body
        .clone()
        .unwrap_or_else(|| "{}".to_string());

    app.mock_rules
        .add(url_pattern.clone(), method, status_code, response_body, 0);
    trigger_mock_sync(app);

    // Show rules panel in right side and give feedback
    app.network.show_mock_rules_panel = true;
    app.network.show_detail = false;
    app.mock_rule_selected = app.mock_rules.len().saturating_sub(1);
    app.show_status(format!("Mock rule added: {}", url_pattern));
}

/// Open a URL in the system default browser.
///
/// Non-blocking (no `.wait()`). Only `http://` and `https://` schemes are
/// accepted as a defense-in-depth guard against accidentally opening
/// file:// or javascript: URIs from user-supplied JSON data.
pub(super) fn open_url(url: &str) -> String {
    if !(url.starts_with("http://") || url.starts_with("https://")) {
        return "Open failed (only http/https allowed)".into();
    }
    let result = if cfg!(target_os = "windows") {
        std::process::Command::new("cmd")
            .args(["/c", "start", "", url])
            .spawn()
    } else if cfg!(target_os = "macos") {
        std::process::Command::new("open").arg(url).spawn()
    } else {
        std::process::Command::new("xdg-open").arg(url).spawn()
    };
    match result {
        Ok(_) => format!("Opening {url}"),
        Err(_) => "Open failed (no opener)".into(),
    }
}

/// Extract the subtree rooted at `id` as pretty-printed JSON.
pub(super) fn extract_node_json(tree: &Option<crate::ui::json_viewer::Tree>, id: u32) -> String {
    let Some(tree) = tree else {
        return String::new();
    };
    match subtree_to_value(tree, id) {
        Some(val) => serde_json::to_string_pretty(&val).unwrap_or_default(),
        None => String::new(),
    }
}

/// Extract the raw string value of a leaf string node.
///
/// Returns `Some(s)` when the node identified by `id` is a
/// `NodeKind::String`, `None` for any other node kind or when the tree
/// is absent.
pub(super) fn extract_node_string(
    tree: &Option<crate::ui::json_viewer::Tree>,
    id: u32,
) -> Option<String> {
    let tree = tree.as_ref()?;
    let node = tree.node(id);
    if let crate::ui::json_viewer::NodeKind::String(s) = &node.kind {
        Some(s.clone())
    } else {
        None
    }
}

/// Thin wrapper: delegates to `crate::ui::json_viewer::subtree_to_value`
/// which lives in `tree.rs` and is re-exported from the public `json_viewer`
/// path so integration tests can call it without duplicating the logic.
fn subtree_to_value(tree: &crate::ui::json_viewer::Tree, id: u32) -> Option<serde_json::Value> {
    crate::ui::json_viewer::subtree_to_value(tree, id)
}

/// Variant of [`extract_node_json`] that takes `&Tree` directly.
/// Used by `apply_network_json_action` which has the tree from the cache.
pub(super) fn extract_node_json_from_tree(tree: &crate::ui::json_viewer::Tree, id: u32) -> String {
    match subtree_to_value(tree, id) {
        Some(val) => serde_json::to_string_pretty(&val).unwrap_or_default(),
        None => String::new(),
    }
}

/// Variant of [`extract_node_string`] that takes `&Tree` directly.
/// Used by `apply_network_json_action` which has the tree from the cache.
pub(super) fn extract_node_string_from_tree(
    tree: &crate::ui::json_viewer::Tree,
    id: u32,
) -> Option<String> {
    let node = tree.node(id);
    if let crate::ui::json_viewer::NodeKind::String(s) = &node.kind {
        Some(s.clone())
    } else {
        None
    }
}

/// Activate the highest-priority action found in a click-map row.
///
/// Priority: `ExpandFullValue` > `OpenUrl` > `CopyNode` > `ToggleFold`.
/// Used by the `Enter` key handler for both the Logs and Network detail
/// panels (both panels now write into `app.detail.viewer_click_map`).
pub(super) fn dispatch_enter_action(app: &mut App, row: &[crate::ui::json_viewer::JsonHotRegion]) {
    use crate::ui::json_viewer::JsonAction;

    let action = row
        .iter()
        .find(|r| matches!(r.action, JsonAction::ExpandFullValue(_)))
        .or_else(|| {
            row.iter()
                .find(|r| matches!(r.action, JsonAction::OpenUrl(_)))
        })
        .or_else(|| {
            row.iter()
                .find(|r| matches!(r.action, JsonAction::CopyNode(_)))
        })
        .or_else(|| {
            row.iter()
                .find(|r| matches!(r.action, JsonAction::ToggleFold(_)))
        })
        .map(|r| r.action.clone());

    let Some(action) = action else { return };

    match action {
        JsonAction::ExpandFullValue(node_id) => {
            let text = extract_node_string(&app.detail.viewer_tree, node_id).unwrap_or_default();
            app.enter_full_value_overlay(text, node_id);
        }
        JsonAction::OpenUrl(u) => {
            let msg = open_url(&u);
            app.show_status(msg);
        }
        JsonAction::CopyNode(node_id) => {
            let text_opt = app.detail.viewer_tree.as_ref().and_then(|tree| {
                crate::ui::json_viewer::subtree_to_value(tree, node_id)
                    .and_then(|v| serde_json::to_string_pretty(&v).ok())
            });
            if let Some(text) = text_opt {
                let msg = copy_to_clipboard(&text);
                app.show_status(msg);
                app.detail
                    .copied_node_feedback
                    .insert(node_id, std::time::Instant::now());
            }
        }
        JsonAction::ToggleFold(node_id) => {
            app.toggle_detail_fold(node_id);
        }
    }
}

pub(super) fn copy_current_log(app: &mut App) {
    if let Some(idx) = app.selected_store_index() {
        if let Some(entry) = app.store.get(idx) {
            let text = entry.full_message();
            let msg = copy_to_clipboard(&text);
            app.show_status(msg);
        }
    }
}

#[cfg(test)]
mod extract_node_string_tests {
    use super::extract_node_string;
    use crate::ui::json_viewer::Tree;

    #[test]
    fn extract_node_string_returns_string_value() {
        // Build a Tree containing a string leaf.
        let value = serde_json::json!({"key": "hello world"});
        let tree = Tree::from_value(&value);
        // node 0 = root object, node 1 = "key": "hello world"
        let wrapped = Some(tree);

        let result = extract_node_string(&wrapped, 1);
        assert_eq!(
            result,
            Some("hello world".to_string()),
            "should extract the string value from a String leaf node"
        );
    }

    #[test]
    fn extract_node_string_returns_none_for_number() {
        let value = serde_json::json!({"n": 42});
        let tree = Tree::from_value(&value);
        let wrapped = Some(tree);

        // node 1 is a Number, not a String
        let result = extract_node_string(&wrapped, 1);
        assert_eq!(result, None, "should return None for a Number node");
    }

    #[test]
    fn extract_node_string_returns_none_for_object() {
        let value = serde_json::json!({"obj": {"inner": 1}});
        let tree = Tree::from_value(&value);
        let wrapped = Some(tree);

        // node 0 = root object; is Object kind, not String
        let result = extract_node_string(&wrapped, 0);
        assert_eq!(result, None, "should return None for an Object node");
    }

    #[test]
    fn extract_node_string_returns_none_for_none_tree() {
        let result = extract_node_string(&None, 0);
        assert_eq!(result, None, "should return None when tree is absent");
    }
}
