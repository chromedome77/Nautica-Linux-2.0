fn main() {
    println!("cargo:rerun-if-env-changed=VIRT_LIB");
    if let Ok(path) = std::env::var("VIRT_LIB") {
        println!("cargo:rustc-link-search=native={path}");
        println!("cargo:rustc-link-arg=-Wl,-rpath-link,{path}");
    }
    println!("cargo:rustc-link-arg=-Wl,--disable-new-dtags,-rpath,$ORIGIN/usr/lib");
}
