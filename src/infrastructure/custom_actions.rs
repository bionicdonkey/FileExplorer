//! Context menu entries that other applications install.
//!
//! An action is an ordinary `.desktop` file in
//! `$XDG_DATA_HOME/lorin-explorer/actions/`. Its `Name` labels the menu entry
//! and its `Exec` receives the selection through `%f`, `%F`, `%u` or `%U`.

use std::path::{Path, PathBuf};

use gio::DesktopAppInfo;

pub fn directory() -> PathBuf {
    glib::user_data_dir().join("lorin-explorer/actions")
}

/// Actions in `directory`, in file name order. Entries that cannot be run
/// (unreadable, hidden, or with a missing program) are left out.
pub fn load(directory: &Path) -> Vec<DesktopAppInfo> {
    let mut paths: Vec<PathBuf> = std::fs::read_dir(directory)
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| entry.path())
        .filter(|path| path.extension().is_some_and(|x| x == "desktop"))
        .collect();
    paths.sort();
    paths
        .iter()
        .filter_map(DesktopAppInfo::from_filename)
        .filter(|app| !app.is_hidden())
        .collect()
}

#[cfg(test)]
mod tests {
    use super::load;
    use gio::prelude::*;

    fn entry(name: &str, extra: &str) -> String {
        format!("[Desktop Entry]\nType=Application\nName={name}\nExec=true %F\n{extra}")
    }

    #[test]
    fn loads_runnable_actions_in_file_name_order() {
        let directory = tempfile::tempdir().unwrap();
        let write = |file: &str, text: String| {
            std::fs::write(directory.path().join(file), text).unwrap();
        };
        write("b.desktop", entry("Second", ""));
        write("a.desktop", entry("First", ""));
        write("hidden.desktop", entry("Hidden", "Hidden=true\n"));
        write("gone.desktop", entry("Gone", "TryExec=/no/such/program\n"));
        write("notes.txt", entry("Not an action", ""));

        let names: Vec<String> = load(directory.path())
            .iter()
            .map(|app| app.display_name().to_string())
            .collect();
        assert_eq!(names, ["First", "Second"]);
    }

    #[test]
    fn a_missing_directory_means_no_actions() {
        assert!(load(std::path::Path::new("/no/such/directory")).is_empty());
    }
}
