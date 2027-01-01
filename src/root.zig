//! Zine's public root module.
//!
//! Milestone 0.0.1 intentionally exposes no GUI API. The first goal is to
//! validate the package/build boundary before introducing public abstractions.

pub const version = "0.0.1";

test "package version is available" {
    try @import("std").testing.expectEqualStrings("0.0.1", version);
}
