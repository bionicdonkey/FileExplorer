//! Collective size of a selection, folders included.

use std::sync::atomic::{AtomicBool, Ordering};

use gio::prelude::*;

/// What the status bar knows about the size of the current selection.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum SelectionSize {
    #[default]
    None,
    /// A folder in the selection is still being walked.
    Calculating,
    Known(u64),
}

/// Everything found under a set of locations, the locations themselves included.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub struct SelectionSummary {
    pub bytes: u64,
    pub files: u64,
    pub folders: u64,
}

/// Sums the sizes of `uris`, walking folders recursively. Symbolic links are
/// counted as links and never followed, so a cycle cannot loop. Entries that
/// cannot be read are skipped. Returns `None` if `cancel` was raised.
///
/// Blocking: run it off the main thread.
pub fn total_size(uris: &[String], cancel: &AtomicBool) -> Option<u64> {
    summarize(uris, cancel).map(|summary| summary.bytes)
}

/// Like [`total_size`], and also counts the files and folders met on the way.
pub fn summarize(uris: &[String], cancel: &AtomicBool) -> Option<SelectionSummary> {
    let mut total = SelectionSummary::default();
    let mut pending: Vec<gio::File> = uris.iter().map(|uri| gio::File::for_uri(uri)).collect();
    while let Some(file) = pending.pop() {
        if cancel.load(Ordering::Relaxed) {
            return None;
        }
        let Ok(info) = file.query_info(
            "standard::type,standard::size",
            gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS,
            gio::Cancellable::NONE,
        ) else {
            continue;
        };
        if info.file_type() == gio::FileType::Directory {
            total.folders += 1;
            if let Ok(children) = file.enumerate_children(
                "standard::name,standard::type,standard::size",
                gio::FileQueryInfoFlags::NOFOLLOW_SYMLINKS,
                gio::Cancellable::NONE,
            ) {
                for child in children.flatten() {
                    if child.file_type() == gio::FileType::Directory {
                        pending.push(file.child(child.name()));
                    } else {
                        total.files += 1;
                        total.bytes = total.bytes.saturating_add(child.size().max(0) as u64);
                    }
                }
            }
        } else {
            total.files += 1;
            total.bytes = total.bytes.saturating_add(info.size().max(0) as u64);
        }
    }
    Some(total)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sums_files_and_recurses_into_folders() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("a"), vec![0u8; 100]).unwrap();
        std::fs::create_dir_all(dir.path().join("sub/deep")).unwrap();
        std::fs::write(dir.path().join("sub/b"), vec![0u8; 50]).unwrap();
        std::fs::write(dir.path().join("sub/deep/c"), vec![0u8; 25]).unwrap();
        let uri = |p: &str| gio::File::for_path(dir.path().join(p)).uri().to_string();
        let cancel = AtomicBool::new(false);
        assert_eq!(total_size(&[uri("a")], &cancel), Some(100));
        assert_eq!(total_size(&[uri("sub")], &cancel), Some(75));
        assert_eq!(total_size(&[uri("a"), uri("sub")], &cancel), Some(175));
        assert_eq!(
            summarize(&[uri("a"), uri("sub")], &cancel),
            Some(SelectionSummary {
                bytes: 175,
                files: 3,
                folders: 2
            })
        );
    }

    #[test]
    fn cancelled_walk_reports_nothing() {
        let dir = tempfile::tempdir().unwrap();
        let uri = gio::File::for_path(dir.path()).uri().to_string();
        assert_eq!(total_size(&[uri], &AtomicBool::new(true)), None);
    }
}
