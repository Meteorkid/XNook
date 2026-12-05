pub mod files;
pub mod canvas;
pub mod calendar_remote;
pub mod license;
pub mod preferences;
pub mod gifs;
pub mod platform;
pub mod updates;
pub mod exit_policy;
pub mod lyrics;
pub mod media;
pub mod media_selection;
pub mod storage;
pub mod windowing;

#[cfg(feature = "desktop")]
pub mod hotkey;
#[cfg(feature = "desktop")]
pub mod caption;
#[cfg(feature = "desktop")]
pub mod claude;
#[cfg(feature = "desktop")]
mod desktop;
#[cfg(feature = "desktop")]
pub use desktop::run;
