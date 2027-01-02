use std::{env, os::unix::net::UnixStream, process::ExitCode};
const HELP: &str = "Nautica resolvectl · Highly Experimental
resolvectl --socket PATH [status|statistics|query NAME [A|AAAA]|explain NAME|flush-caches]
Lab only. No host resolution.";
fn run() -> Result<String, String> {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.as_slice() {
        [s] if s == "--version" => Ok(format!(
            "Nautica resolvectl {} · Highly Experimental\n",
            env!("CARGO_PKG_VERSION")
        )),
        [s, path, rest @ ..] if s == "--socket" => {
            let socket = UnixStream::connect(path).map_err(|e| format!("No lab service: {e}"))?;
            let mut command = vec!["dns".to_owned()];
            if rest.is_empty() {
                command.push("status".into())
            } else {
                command.extend_from_slice(rest)
            }
            nautica_network::request(socket, &command)
        }
        [] => Ok(format!("{HELP}\n")),
        [s] if matches!(s.as_str(), "--help" | "-h" | "help") => Ok(format!("{HELP}\n")),
        _ => Err("Specify an explicit --socket PATH. See --help.".into()),
    }
}
fn main() -> ExitCode {
    match run() {
        Ok(text) => {
            print!("{text}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("Nautica resolvectl: {e}");
            ExitCode::FAILURE
        }
    }
}
