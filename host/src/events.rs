use std::{
    fs::File,
    io::Write,
    os::fd::FromRawFd,
    sync::{Mutex, OnceLock},
};

// Events go to the file descriptor named by WORLDS_EVENTS_FD, which bin/run-program.sh
// opens on the calls pipe. Each event is written at once, unbuffered, so it stays in order
// with the world calls that interop.ua writes to the same pipe with `&w`.
static EVENTS: OnceLock<Option<Mutex<File>>> = OnceLock::new();

fn sink() -> &'static Option<Mutex<File>> {
    EVENTS.get_or_init(|| {
        let fd: i32 = std::env::var("WORLDS_EVENTS_FD").ok()?.parse().ok()?;
        // SAFETY: the script that starts the host opens this descriptor for it, and nothing else in the process uses it.
        Some(Mutex::new(unsafe { File::from_raw_fd(fd) }))
    })
}

pub fn enabled() -> bool {
    sink().is_some()
}

fn escape(field: &str) -> String {
    field
        .replace('\\', "\\\\")
        .replace('\t', "\\t")
        .replace('\n', "\\n")
        .replace('\r', "\\r")
}

pub fn send(fields: &[&str]) {
    if let Some(file) = sink() {
        let line = fields.iter().map(|f| escape(f)).collect::<Vec<_>>().join("\t") + "\n";
        let mut file = file.lock().unwrap();
        let _ = file.write_all(line.as_bytes());
    }
}
