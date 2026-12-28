// Builds and runs a Uiua program for the worlds engine, with Uiua's own compiler and interpreter.
//
//   worlds-uiua build main.ua .build/main.uasm   compiles as `uiua build --output .build/main.uasm main.ua` does
//   worlds-uiua run .build/main.uasm             runs as `uiua run .build/main.uasm` does
//
// If WORLDS_EVENTS_FD names an open file descriptor, `run` instruments the program first,
// so that it sends the engine's events on that descriptor.

mod events;
mod stdout;
mod trace;

use std::{fs, path::Path, process::exit};

use uiua::*;

fn fail<T>(e: UiuaError) -> T {
    eprintln!("{}", e.report());
    exit(1)
}

fn build(source: &Path, output: &Path) {
    let asm = Compiler::with_backend(NativeSys)
        .mode(RunMode::Normal)
        .print_diagnostics(true)
        .load_file(source)
        .unwrap_or_else(fail)
        .finish();
    if let Err(e) = fs::write(output, asm.to_uasm()) {
        eprintln!("Failed to write assembly: {e}");
        exit(1);
    }
}

fn run(path: &Path) {
    let uasm = fs::read_to_string(path).unwrap_or_else(|e| {
        eprintln!("Failed to read assembly: {e}");
        exit(1)
    });
    let mut asm = Assembly::from_uasm(&uasm).unwrap_or_else(|e| {
        eprintln!("Failed to parse assembly: {e}");
        exit(1)
    });
    if events::enabled() {
        let mut comp = Compiler::new().with_assembly(asm);
        let hooks = trace::Hooks::new(&mut comp);
        asm = comp.finish();
        trace::instrument_assembly(&mut asm, &hooks);
    }
    let mut rt = Uiua::with_native_sys().with_file_path(path);
    rt.run_asm(asm).unwrap_or_else(fail);
    print_stack_lines(&rt.take_stack_lines(), true);
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    match args.iter().map(String::as_str).collect::<Vec<_>>()[1..] {
        ["build", source, output] => build(source.as_ref(), output.as_ref()),
        ["run", path] => run(path.as_ref()),
        _ => {
            eprintln!("usage: worlds-uiua build main.ua .build/main.uasm | worlds-uiua run .build/main.uasm");
            exit(1)
        }
    }
}
