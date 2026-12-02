use std::fs;

fn install_script() -> String {
    fs::read_to_string("install.sh").expect("install.sh should be readable")
}

#[cfg(unix)]
#[test]
fn installer_selects_latest_release_unless_a_version_is_requested() {
    // Stop at the asset download. The mock exposes the requested URL and
    // supplies GitHub's redirect without contacting the network.
    let fixture = r#"
        curl() {
            case "$*" in
                *--help*) return 0 ;;
                *releases/latest*) [[ -z "$FLOG_VERSION_OVERRIDE" ]] || return 1; printf 'Location: https://github.com/test/flog/releases/tag/v9.8.7\r\n' ;;
                *--progress-bar*) echo "$*"; return 1 ;;
            esac
        }
        source ./install.sh
    "#;
    for (version, tag) in [("", "v9.8.7"), ("1.2.3", "v1.2.3"), ("v1.2.3", "v1.2.3")] {
        let run = std::process::Command::new("bash")
            .args(["-c", fixture])
            .env("FLOG_VERSION_OVERRIDE", version)
            .env("FLOG_BUILD_FROM_SOURCE", "0")
            .output()
            .unwrap();
        let stdout = String::from_utf8(run.stdout).unwrap();
        assert!(
            stdout.contains(&format!("/releases/download/{tag}/flog-")),
            "{stdout}"
        );
    }
}

#[test]
fn installer_downloads_with_retries_and_visible_progress() {
    let script = install_script();

    assert!(
        script.contains("--retry"),
        "installer downloads should retry transient network failures"
    );
    assert!(
        script.contains("--progress-bar"),
        "fallback download should show visible progress"
    );
}

#[test]
fn installer_prefers_current_flog_path_for_updates() {
    let script = install_script();

    assert!(script.contains("ACTIVE_FLOG=$(command -v flog"));
    assert!(script.contains("INSTALL_DIR=$(dirname \"$ACTIVE_FLOG\")"));
    assert!(
        script.contains("Your shell currently resolves flog to:"),
        "installer should warn when PATH resolves a different flog binary"
    );
}
