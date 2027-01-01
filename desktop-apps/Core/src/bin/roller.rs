use nautica_archive::*;
use serde_json::json;
use std::{
    fs, io,
    path::{Path, absolute},
};

fn main() {
    run(|a| {
        check(a.len() >= 2, "Use list, test, create or extract.")?;
        let file = absolute(&a[1])?;
        match a[0].as_str() {
            "create" if a.len() >= 3 => {
                check(!a[1].ends_with(".ppm"), "Use Pacific Installer for desktop packages.")?;
                let dir = Temp::new(file.parent().ok_or("Choose a new archive name.")?)?;
                let new = dir.0.join("new");
                let mut writer = Writer::new(&new, &a[1])?;
                for arg in &a[2..] {
                    let source = absolute(arg)?;
                    let base = source.parent().ok_or("Choose a folder.")?;
                    check(
                        !dir.0.canonicalize()?.starts_with(source.canonicalize()?),
                        "Save outside the folders being compressed.",
                    )?;
                    let mut pending = vec![source.clone()];
                    while let Some(p) = pending.pop() {
                        if writer.add(&p, p.strip_prefix(base)?.to_str().ok_or("Invalid name.")?)? {
                            for child in fs::read_dir(p)? {
                                pending.push(child?.path());
                            }
                        }
                    }
                }
                writer.finish()?;
                publish(&new, &file)
            }
            "extract" if a.len() >= 3 => {
                let out = absolute(&a[2])?;
                let dir = Temp::new(out.parent().ok_or("Choose a new folder.")?)?;
                let mut found = false;
                visit(&file, 4 << 30, |entry| {
                    if a.len() == 3 || a[3..].iter().any(|s| !s.is_empty() && Path::new(&entry.path).starts_with(s)) {
                        entry.copy(&dir.0.join(&entry.path))?;
                        found = true;
                    }
                    Ok(())
                })?;
                check(found, "No matching items.")?;
                publish(&dir.0, &out)
            }
            "list" | "test" => {
                let mut rows = vec![];
                visit(&file, 4 << 30, |item| {
                    if a[0] == "test" {
                        item.read(io::sink())?
                    } else {
                        rows.push(json!({"path":item.path,"bytes":item.bytes,"directory":item.directory}));
                    }
                    Ok(())
                })?;
                if a[0] == "list" {
                    println!("{}", serde_json::to_string(&rows)?);
                }
                Ok(())
            }
            _ => Err("Unknown action.".into()),
        }
    })
}
