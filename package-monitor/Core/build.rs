use std::{env,process::Command};

fn main() {
    println!("cargo:rerun-if-changed=arch.cpp");
    for name in ["arch", "store"] {
    println!("cargo:rerun-if-changed={name}.cpp");
    let obj = format!("{}/{name}.o", env::var("OUT_DIR").unwrap());
    assert!(Command::new("c++").args(["-std=c++20", "-Wall", "-Wextra", "-Werror", "-O2", "-fPIC",
        "-I/usr/include/libxml2", "-c", &format!("{name}.cpp"), "-o", &obj]).status().unwrap().success());
    println!("cargo:rustc-link-arg={obj}");
    }
    for lib in ["alpm", "archive", "xml2", "stdc++", "sqlite3"] { println!("cargo:rustc-link-lib={lib}"); }
}
