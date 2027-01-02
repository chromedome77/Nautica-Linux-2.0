use std::{env, os::unix::net::UnixStream, process::ExitCode, sync::mpsc, thread, time::Duration};

const HELP: &str = "Nautica nm-online · Highly Experimental
nm-online --socket PATH [-q] [-x] [-t SECONDS]
Wait for lab0, its configured route and local DNS. No Internet probe.";

fn run() -> Result<ExitCode, &'static str> {
    let mut args = env::args().skip(1);
    let (mut path, mut quiet, mut once, mut timeout) = (None, false, false, 30u64);
    while let Some(a) = args.next() {
        match a.as_str() {
            "-h" | "--help" => {
                println!("{HELP}");
                return Ok(ExitCode::SUCCESS);
            }
            "--version" => {
                println!(
                    "Nautica nm-online {} · Highly Experimental",
                    env!("CARGO_PKG_VERSION")
                );
                return Ok(ExitCode::SUCCESS);
            }
            "-x" | "--exit" => once = true,
            "-q" | "--quiet" => quiet = true,
            "-t" | "--timeout" => {
                timeout = args
                    .next()
                    .and_then(|s| s.parse().ok())
                    .filter(|t| (1..=300).contains(t))
                    .ok_or("Choose 1 to 300 seconds")?
            }
            "--socket" if path.is_none() => path = Some(args.next().ok_or(HELP)?),
            _ => return Err(HELP),
        }
    }
    let path = path.ok_or(HELP)?;
    // An unresponsive peer or full accept queue must not extend the caller's deadline.
    let (tx, rx) = mpsc::sync_channel(1);
    thread::spawn(move || {
        let args = ["ready".into()];
        loop {
            let result = UnixStream::connect(&path)
                .map_err(|_| "Lab socket unavailable".to_owned())
                .and_then(|s| nautica_network::request(s, &args));
            if once || result.is_ok() {
                let _ = tx.send(result);
                break;
            }
            thread::sleep(Duration::from_millis(150));
        }
    });
    match rx
        .recv_timeout(Duration::from_secs(timeout))
        .unwrap_or_else(|_| Err("Lab readiness timed out".into()))
    {
        Ok(msg) => {
            if !quiet {
                print!("{msg}")
            }
            Ok(ExitCode::SUCCESS)
        }
        Err(msg) => {
            if !quiet {
                eprintln!("{msg}")
            }
            Ok(ExitCode::FAILURE)
        }
    }
}
fn main() -> ExitCode {
    run().unwrap_or_else(|error| {
        eprintln!("{error}");
        ExitCode::from(2)
    })
}
