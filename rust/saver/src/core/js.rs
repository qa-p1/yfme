//! A small embedded JavaScript engine (QuickJS). yt-dlp's YouTube challenge
//! solver runs here, so no external runtime is needed on any platform.

use crate::core::lock;
use anyhow::{anyhow, Result};

/// Evaluate `script` and return everything it printed with `console.log`.
#[cfg(feature = "js")]
pub fn eval(script: &str) -> Result<String> {
    use rquickjs::{prelude::Rest, CatchResultExt, Context, Function, Object, Runtime};
    use std::sync::{Arc, Mutex};

    let rt = Runtime::new()?;
    rt.set_memory_limit(768 * 1024 * 1024);
    rt.set_max_stack_size(8 * 1024 * 1024);
    let ctx = Context::full(&rt)?;
    let out = Arc::new(Mutex::new(String::new()));
    let sink = out.clone();
    ctx.with(|ctx| -> Result<()> {
        let console = Object::new(ctx.clone())?;
        let log = Function::new(ctx.clone(), move |args: Rest<rquickjs::Coerced<String>>| {
            let line: Vec<String> = args.0.into_iter().map(|c| c.0).collect();
            let mut o = lock(&sink);
            o.push_str(&line.join(" "));
            o.push('\n');
        })?;
        console.set("log", log.clone())?;
        console.set("info", log.clone())?;
        console.set("warn", Function::new(ctx.clone(), |_: Rest<rquickjs::Value>| {})?)?;
        console.set(
            "error",
            Function::new(ctx.clone(), |_: Rest<rquickjs::Value>| {})?,
        )?;
        console.set(
            "debug",
            Function::new(ctx.clone(), |_: Rest<rquickjs::Value>| {})?,
        )?;
        ctx.globals().set("console", console)?;
        ctx.eval::<(), _>(script)
            .catch(&ctx)
            .map_err(|e| anyhow!("script error: {e}"))?;
        Ok(())
    })?;
    let s = lock(&out).clone();
    Ok(s)
}

#[cfg(not(feature = "js"))]
pub fn eval(_script: &str) -> Result<String> {
    Err(anyhow!("JavaScript engine not built in"))
}

#[cfg(all(test, feature = "js"))]
mod tests {
    #[test]
    fn prints_json() {
        let out = super::eval("const o = {a: [1, 2]}; console.log(JSON.stringify(o?.a ?? []));").unwrap();
        assert_eq!(out, "[1,2]\n");
    }

    #[test]
    fn reports_errors() {
        assert!(super::eval("throw new Error('nope')").is_err());
    }

    #[test]
    fn modern_syntax() {
        let out = super::eval(
            "class A { #x = 2; get x() { return this.#x } }; const {x} = new A(); console.log([x].map(v => v * 21).at(-1));",
        )
        .unwrap();
        assert_eq!(out.trim(), "42");
    }
}
