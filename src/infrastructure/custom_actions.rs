//! Context menu entries that other applications install.
//!
//! An action is an ordinary `.desktop` file in `lorin-explorer/actions/` under
//! `$XDG_DATA_HOME` or any of `$XDG_DATA_DIRS`, so packages can ship one. Its `Name` labels the menu entry
//! and its `Exec` receives the selection through `%f`, `%F`, `%u` or `%U`.

use std::collections::BTreeMap;
use std::path::PathBuf;

use gio::DesktopAppInfo;

/// The user's folder first, then the system ones.
pub fn directories() -> Vec<PathBuf> {
    std::iter::once(glib::user_data_dir())
        .chain(glib::system_data_dirs())
        .map(|data| data.join("lorin-explorer/actions"))
        .collect()
}

/// Actions from all `directories`, in file name order. As with other XDG files,
/// the first directory holding a name wins, so a user can override or hide a
/// system entry. Entries that cannot be run (unreadable, hidden, or with a
/// missing program) are left out.
pub fn load(directories: &[PathBuf]) -> Vec<DesktopAppInfo> {
    let mut files = BTreeMap::new();
    for directory in directories {
        for entry in std::fs::read_dir(directory).into_iter().flatten().flatten() {
            let path = entry.path();
            if path.extension().is_some_and(|x| x == "desktop") {
                files.entry(entry.file_name()).or_insert(path);
            }
        }
    }
    files
        .values()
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

        let names: Vec<String> = load(&[directory.path().to_path_buf()])
            .iter()
            .map(|app| app.display_name().to_string())
            .collect();
        assert_eq!(names, ["First", "Second"]);
    }

    #[test]
    fn a_missing_directory_means_no_actions() {
        assert!(load(&["/no/such/directory".into()]).is_empty());
    }

    #[test]
    fn a_user_entry_overrides_the_system_one_of_the_same_name() {
        let (user, system) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
        let write = |directory: &tempfile::TempDir, file: &str, text: String| {
            std::fs::write(directory.path().join(file), text).unwrap();
        };
        write(&system, "a.desktop", entry("System", ""));
        write(&system, "b.desktop", entry("Unwanted", ""));
        write(&system, "c.desktop", entry("Packaged", ""));
        write(&user, "a.desktop", entry("Mine", ""));
        write(&user, "b.desktop", entry("Unwanted", "Hidden=true\n"));

        let directories = [user.path().to_path_buf(), system.path().to_path_buf()];
        let names: Vec<String> = load(&directories)
            .iter()
            .map(|app| app.display_name().to_string())
            .collect();
        assert_eq!(names, ["Mine", "Packaged"]);
    }
}
