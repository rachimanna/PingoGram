load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "PingoGramUI",
    module_name = "PingoGramUI",
    srcs = glob(["Sources/**/*.swift"]),
    copts = ["-warnings-as-errors"],
    deps = [
        "//submodules/PingoGram:PingoGram",
        "//submodules/AsyncDisplayKit",
        "//submodules/Display",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/AccountContext",
        "//submodules/TelegramCore",
        "//submodules/Postbox",
        "//submodules/TelegramPresentationData",
        "//submodules/AppBundle",
    ],
    visibility = ["//visibility:public"],
)
