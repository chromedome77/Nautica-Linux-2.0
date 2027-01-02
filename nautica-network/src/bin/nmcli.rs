use std::{env, os::unix::net::UnixStream, process::ExitCode};
fn run() -> Result<String, String> {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.as_slice() {
        [s] if s == "--version" => Ok(format!(
            "Nautica nmcli {} · Build 3 · User 0101 + Codex · Highly Experimental\n",
            env!("CARGO_PKG_VERSION")
        )),
        [s, path, rest @ ..] if s == "--socket" && !rest.is_empty() => {
            let socket = UnixStream::connect(path)
                .map_err(|e| format!("No Nautica service on this socket: {e}"))?;
            nautica_network::request(socket, rest)
        }
        [] => Ok(format!("{}\n", nautica_network::HELP)),
        [s] if matches!(s.as_str(), "--help" | "help" | "-h") => {
            Ok(format!("{}\n", nautica_network::HELP))
        }
        _ => Err("Specify an explicit --socket PATH and command. See --help.".into()),
    }
}
fn main() -> ExitCode {
    match run() {
        Ok(text) => {
            print!("{text}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("Nautica nmcli: {e}");
            ExitCode::FAILURE
        }
    }
}
