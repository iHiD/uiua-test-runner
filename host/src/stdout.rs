// Replaces `&p`, `&pf` and `&s` with Rust functions that know the line of main.ua they were written on.
// Each one sends @stdout_written, then prints as Uiua does, so the text also reaches stdout.
// The engine removes from stdout the text that the events already hold.

use std::{collections::HashMap, io::Write};

use uiua::*;

use crate::{events, trace};

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Print {
    Line,
    NoNewline,
    Show,
}

pub struct Prints(HashMap<(Option<usize>, Print), Node>);

impl Prints {
    /// Makes a print for each line up to `max_line`, and for code outside main.ua, which is sent with no line.
    pub fn new(comp: &mut Compiler, max_line: usize) -> Prints {
        let mut prints = HashMap::new();
        for line in (1..=max_line).map(Some).chain([None]) {
            for kind in [Print::Line, Print::NoNewline, Print::Show] {
                let f = comp.create_function((1, 0), move |env| {
                    let value = env.pop(1)?;
                    let text = match kind {
                        Print::Line => value.format() + "\n",
                        Print::NoNewline => value.format(),
                        Print::Show => value.show() + "\n",
                    };
                    trace::something_happened();
                    events::send(&["@stdout_written", &line.map(|l| l.to_string()).unwrap_or_default(), &text]);
                    let mut stdout = std::io::stdout().lock();
                    stdout.write_all(text.as_bytes()).map_err(|e| env.error(e.to_string()))?;
                    stdout.flush().map_err(|e| env.error(e.to_string()))?;
                    Ok(())
                });
                prints.insert((line, kind), Node::Call(f, 0));
            }
        }
        Prints(prints)
    }

    /// The print that takes the place of this node, if it prints to stdout.
    pub fn replacement(&self, node: &Node, line: Option<usize>) -> Option<Node> {
        let kind = match node {
            Node::Prim(Primitive::Sys(SysOp::Print), _) => Print::Line,
            Node::Prim(Primitive::Sys(SysOp::Prin), _) => Print::NoNewline,
            Node::Prim(Primitive::Sys(SysOp::Show), _) => Print::Show,
            _ => return None,
        };
        self.0.get(&(line, kind)).cloned()
    }
}
