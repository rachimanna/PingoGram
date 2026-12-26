load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")
load("@rules_cc//cc:objc_library.bzl", "objc_library")
load("@rules_rust//rust:defs.bzl", "rust_static_library")

rust_static_library(
    name = "pingo_core_archive",
    crate_name = "pingo_core",
    crate_root = "core/src/lib.rs",
    srcs = glob(["core/src/**/*.rs"]),
    edition = "2021",
    rustc_flags = [
        "-Copt-level=3",
        "-Ccodegen-units=1",
        "-Cpanic=abort",
    ],
)

objc_library(
    name = "PingoCoreC",
    module_name = "PingoCoreC",
    enable_modules = True,
    srcs = ["CModule/PingoCoreC.m"],
    hdrs = ["core/include/pingo_core.h"],
    includes = ["core/include"],
    deps = [":pingo_core_archive"],
)

swift_library(
    name = "PingoGram",
    module_name = "PingoGram",
    srcs = glob(["Sources/**/*.swift"]),
    copts = ["-warnings-as-errors"],
    deps = [
        ":PingoCoreC",
        "//submodules/sqlcipher",
    ],
    visibility = ["//visibility:public"],
)
