// Instruments a compiled program so that it reports each line of main.ua as it runs,
// and each top-level binding that a line sets.
//
// The host adds Rust functions to the compiled tree with Compiler::create_function.
// Each one takes nothing from the stack and leaves nothing on it, apart from the
// binding hook, which puts back the value it reads, so the program computes the same results.

use std::{collections::HashMap, sync::Mutex};

use uiua::*;

use crate::{events, stdout::Prints};

pub const LINE_LIMIT: usize = 10_000;

struct Tracer {
    lines_sent: usize,
    stopped: bool,
    // The line of the last event, if it was `@line_started` and nothing has happened since.
    // A loop on one line that does nothing visible then sends its line once, and not once per pass.
    repeat_of: Option<usize>,
}

// Uiua's `spawn` can run code on other threads, so the tracer's state has a lock.
static TRACER: Mutex<Tracer> = Mutex::new(Tracer { lines_sent: 0, stopped: false, repeat_of: None });

fn start_line(line: usize) {
    let mut t = TRACER.lock().unwrap();
    if t.stopped || t.repeat_of == Some(line) {
        return;
    }
    t.lines_sent += 1;
    if t.lines_sent > LINE_LIMIT {
        t.stopped = true;
        events::send(&["@lines_stopped", &line.to_string()]);
    } else {
        t.repeat_of = Some(line);
        events::send(&["@line_started", &line.to_string()]);
    }
}

/// Something the engine records has happened since the last line started, such as a world call.
pub fn something_happened() {
    TRACER.lock().unwrap().repeat_of = None;
}

fn variable_changed(line: usize, name: &str, value: &Value) {
    let mut t = TRACER.lock().unwrap();
    if !t.stopped {
        t.repeat_of = None;
        events::send(&["@variable_changed", &line.to_string(), name, &value.show()]);
    }
}

pub fn is_main(src: &InputSrc) -> bool {
    matches!(src, InputSrc::File(p) if p.file_name() == Some("main.ua".as_ref()))
}

/// The line of main.ua that a node was compiled from, if it was compiled from main.ua.
pub fn line_in_main(asm: &Assembly, span: Option<usize>) -> Option<usize> {
    match asm.spans.get(span?)? {
        Span::Code(cs) if is_main(&cs.src) => Some(cs.start.line as usize),
        _ => None,
    }
}

pub struct Hooks {
    start: HashMap<usize, Node>,
    binding: HashMap<usize, Node>,
    prints: Prints,
    // Goes before every `&w`, in any file, because world calls are written with it.
    write: Node,
    // Top-level constants of main.ua, which Uiua works out while it compiles, sorted by line.
    constants: Vec<(usize, Node)>,
}

impl Hooks {
    pub fn new(comp: &mut Compiler) -> Hooks {
        let asm = comp.assembly();
        let lines: Vec<usize> = (asm.spans.iter())
            .filter_map(|s| match s {
                Span::Code(cs) if is_main(&cs.src) => Some(cs.start.line as usize),
                _ => None,
            })
            .collect();
        let max_line = lines.into_iter().max().unwrap_or(0);

        let mut named = Vec::new();
        for (name, &index) in asm.exports.iter() {
            let Some(info) = asm.bindings.get(index) else { continue };
            if is_main(&info.span.src) {
                named.push((name.to_string(), index, info.span.start.line as usize, info.kind.clone()));
            }
        }

        let write = comp.create_function((0, 0), |_| {
            something_happened();
            Ok(())
        });
        let mut hooks = Hooks { start: HashMap::new(), binding: HashMap::new(), prints: Prints::new(comp, max_line), write: Node::Call(write, 0), constants: Vec::new() };
        for line in 1..=max_line {
            let f = comp.create_function((0, 0), move |_| {
                start_line(line);
                Ok(())
            });
            hooks.start.insert(line, Node::Call(f, 0));
        }
        for (name, index, line, kind) in named {
            match kind {
                BindingKind::Const(Some(value)) => {
                    let f = comp.create_function((0, 0), move |_| {
                        start_line(line);
                        variable_changed(line, &name, &value);
                        Ok(())
                    });
                    hooks.constants.push((line, Node::Call(f, 0)));
                }
                BindingKind::Const(None) => {
                    let f = comp.create_function((1, 1), move |env| {
                        let value = env.pop(1)?;
                        variable_changed(line, &name, &value);
                        env.push(value);
                        Ok(())
                    });
                    hooks.binding.insert(index, Node::Call(f, 0));
                }
                _ => {}
            }
        }
        hooks.constants.sort_by_key(|(line, _)| *line);
        hooks
    }
}

// The body of a loop starts afresh, so each pass reports its line, even when the loop is on one line.
fn runs_body_repeatedly(node: &Node) -> bool {
    match node {
        Node::Mod(prim, ..) => matches!(prim.class(), PrimClass::IteratingModifier | PrimClass::MappingModifier),
        Node::ImplMod(..) => true,
        _ => false,
    }
}

/// Puts a "line started" call before the first node of each line of main.ua in each list of nodes.
/// `last` is the line that the code around the list has already reported.
fn instrument(node: &mut Node, asm: &Assembly, hooks: &Hooks, last: Option<usize>, constants: &mut &[(usize, Node)]) {
    let items: Vec<Node> = match &*node {
        Node::Run(nodes) => nodes.iter().cloned().collect(),
        other if other.span().is_none() && constants.is_empty() => return,
        other => vec![other.clone()],
    };
    let mut out: Vec<Node> = Vec::new();
    let mut last = last;
    for mut item in items {
        let line = line_in_main(asm, item.span());
        if let Some(l) = line {
            // Constants are only placed among the top-level nodes, before the first node of a later line.
            while let Some(((cl, hook), rest)) = constants.split_first() {
                if *cl >= l {
                    break;
                }
                out.push(hook.clone());
                *constants = rest;
            }
            if last != Some(l) {
                if let Some(hook) = hooks.start.get(&l) {
                    out.push(hook.clone());
                }
                last = Some(l);
            }
        }
        match &item {
            Node::BindGlobal { index, .. } => out.extend(hooks.binding.get(index).cloned()),
            Node::Prim(Primitive::Sys(SysOp::Write), _) => out.push(hooks.write.clone()),
            _ => {}
        }
        if let Some(print) = hooks.prints.replacement(&item, line) {
            item = print;
        }
        let inner = if runs_body_repeatedly(&item) { None } else { last };
        for sub in item.sub_nodes_mut() {
            instrument(sub, asm, hooks, inner, &mut &[][..]);
        }
        out.push(item);
    }
    *node = Node::from_iter(out);
}

pub fn instrument_assembly(asm: &mut Assembly, hooks: &Hooks) {
    let mut root = asm.root.clone();
    let mut constants = &hooks.constants[..];
    instrument(&mut root, asm, hooks, None, &mut constants);
    if !constants.is_empty() {
        root = Node::from_iter(root.iter().cloned().chain(constants.iter().map(|(_, hook)| hook.clone())));
    }
    let mut functions = asm.functions.clone();
    for f in functions.make_mut().iter_mut() {
        instrument(f, asm, hooks, None, &mut &[][..]);
    }
    asm.root = root;
    asm.functions = functions;
}
