//! Pure-Rust Zstandard decompressor for Petit Mac Sophon delivery.
//!
//! All decompression logic lives in [`decoder`], which forbids `unsafe` code.
//! The [`ffi`] module exposes a minimal C ABI boundary for SwiftPM static linking.

pub mod decoder;
pub mod ffi;

pub use decoder::{ZstdDecodeError, decompress};
