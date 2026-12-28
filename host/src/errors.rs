// Sends Uiua's errors to the engine as @error_raised, with a @error_frame_added for each function it was inside.

use uiua::*;

use crate::{events, trace::is_main};

fn code(span: &Span) -> Option<&CodeSpan> {
    match span {
        Span::Code(cs) => Some(cs),
        _ => None,
    }
}

fn file_name(cs: &CodeSpan) -> String {
    match &cs.src {
        InputSrc::File(p) => p.display().to_string(),
        _ => String::new(),
    }
}

// The name of a parse error's variant, such as `Expected` or `Unexpected`.
fn parse_error_type(e: &uiua::parse::ParseError) -> String {
    format!("{e:?}").chars().take_while(|c| c.is_alphanumeric()).collect()
}

struct Raised<'a> {
    kind: &'static str,
    ty: String,
    message: String,
    span: Option<&'a CodeSpan>,
    error: &'a UiuaError,
}

impl Raised<'_> {
    // An error inside another file, such as the world's library, is sent with the line of main.ua that led to it.
    fn line(&self) -> Option<usize> {
        let in_main = self.span.filter(|cs| is_main(&cs.src));
        let from_trace = || self.error.meta.trace.iter().filter_map(|f| code(&f.span)).find(|cs| is_main(&cs.src));
        in_main.or_else(from_trace).map(|cs| cs.start.line as usize)
    }

    fn send(&self) {
        let line = self.line().map(|l| l.to_string()).unwrap_or_default();
        let mut fields = vec![self.kind.to_string(), line, self.ty.clone(), self.message.clone()];
        if let Some(cs) = self.span {
            fields.extend(["file".into(), file_name(cs)]);
            fields.extend(["start_column".into(), cs.start.col.to_string()]);
            fields.extend(["end_line".into(), cs.end.line.to_string()]);
            fields.extend(["end_column".into(), cs.end.col.to_string()]);
        }
        let mut event = vec!["@error_raised"];
        event.extend(fields.iter().map(String::as_str));
        events::send(&event);
        // Uiua lists the innermost function first, as the engine wants.
        for frame in &self.error.meta.trace {
            if let Some(cs) = code(&frame.span) {
                let function = frame.id.as_ref().map(|id| id.to_string()).unwrap_or_default();
                events::send(&["@error_frame_added", &cs.start.line.to_string(), &file_name(cs), &function]);
            }
        }
    }
}

fn describe(error: &UiuaError, while_compiling: bool) -> Raised<'_> {
    let (kind, ty, message, span) = match &*error.kind {
        UiuaErrorKind::Parse(errors, _) if !errors.is_empty() => {
            let first = &errors[0];
            ("syntax", parse_error_type(&first.value), first.value.to_string(), Some(&first.span))
        }
        UiuaErrorKind::Run { message, .. } => {
            let kind = if while_compiling { "compile" } else { "runtime" };
            (kind, String::new(), message.value.clone(), code(&message.span))
        }
        UiuaErrorKind::Throw(value, span, _) => ("runtime", "assert".into(), value.format(), code(span)),
        UiuaErrorKind::Timeout(span, _) => ("timeout", String::new(), String::new(), code(span)),
        _ => ("runtime", String::new(), error.to_string(), None),
    };
    Raised { kind, ty, message, span, error }
}

/// Sends an error from the compiler or the interpreter.
/// Of several syntax errors only the first is sent, because the others are often knock-on errors.
pub fn send(error: &UiuaError, while_compiling: bool) {
    if !events::enabled() {
        return;
    }
    let all = error.clone().into_multi();
    let mut raised: Vec<Raised> = all.iter().map(|e| describe(e, while_compiling)).collect();
    if let Some(syntax) = raised.iter().position(|r| r.kind == "syntax") {
        raised = vec![raised.swap_remove(syntax)];
    }
    raised.sort_by_key(|r| r.line().unwrap_or(usize::MAX));
    for r in &raised {
        r.send();
    }
}
