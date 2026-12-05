fn main() {
    println!("cargo:rerun-if-env-changed=SOFTWARE_LICENSE_PUBLIC_KEY");
    let license_key = std::env::var("SOFTWARE_LICENSE_PUBLIC_KEY").unwrap_or_default();
    println!("cargo:rustc-env=XNOOK_LICENSE_PUBLIC_KEY_EMBEDDED={license_key}");
    #[cfg(feature = "desktop")]
    tauri_build::build();
}
