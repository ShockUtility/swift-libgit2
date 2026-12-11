// swift-tools-version:5.9
//
// swift-libgit2 — libgit2 를 저장소 안에 직접 벤더링한 얇은 Swift 래퍼.
//
// 이 매니페스트는 CMake 를 쓰지 않는다. vendor/libgit2 아래의 C 소스를 SwiftPM C 타겟이
// 직접 컴파일하며, libgit2 가 원래 CMake 로 생성하던 기능 매크로(git2_features.h)는
// 아래 cSettings 의 define 으로 대신한다. macOS(Apple 플랫폼) 전용 설정이다.
//
import PackageDescription

/// libgit2 가 원래 CMake 로 생성하던 git2_features.h 를 대신하는 컴파일 정의.
/// (LIBGIT2_NO_FEATURES_H 로 생성 헤더 포함을 끄고, 필요한 기능만 직접 켠다.)
///
/// 네트워크 전송(HTTPS/SSH)은 켜지 않는다. 로컬 저장소를 열고 status 를 읽는 용도라
/// SecureTransport/OpenSSL/libssh2 링크가 필요 없고, 그만큼 빌드가 단순해진다.
let libgit2AppleDefines: [CSetting] = [
    // 기능 헤더(git2_features.h) 대신 직접 정의
    .define("LIBGIT2_NO_FEATURES_H"),
    .define("GIT_THREADS"),
    .define("GIT_ARCH_64"),
    .define("GIT_USE_ICONV"),
    .define("GIT_USE_NSEC"),
    .define("GIT_USE_STAT_MTIMESPEC"),
    .define("GIT_QSORT_BSD"),
    .define("GIT_IO_POLL"),
    // 해시: macOS 는 CommonCrypto 사용
    .define("GIT_SHA1_COMMON_CRYPTO"),
    .define("GIT_SHA256_COMMON_CRYPTO"),
    // 압축: macOS SDK 의 zlib 사용
    .define("GIT_COMPRESSION_ZLIB"),
    // HTTP 파서: 벤더링한 llhttp (전송 자체는 켜지 않으므로 링크되지 않는다)
    .define("GIT_HTTPPARSER_LLHTTP"),
    // 정규식: 벤더링한 pcre2 (libgit2 는 이 조합을 "builtin" 이라 부른다)
    .define("GIT_REGEX_BUILTIN"),
    .define("PCRE2_STATIC"),
    .define("PCRE2_CODE_UNIT_WIDTH", to: "8"),
    .define("PCRE2_EXPORT", to: ""),
    .define("PCRE2_EXP_DECL", to: ""),
    .define("PCRE2_EXP_DEFN", to: ""),
    .define("SUPPORT_UNICODE"),
    // pcre2 config.h 를 만들지 않으므로 필요한 값만 직접 준다 (pcre2 기본값과 동일)
    .define("LINK_SIZE", to: "2"),
    .define("HEAP_LIMIT", to: "20000000"),
    .define("PARENS_NEST_LIMIT", to: "250"),
    .define("MATCH_LIMIT", to: "10000000"),
    .define("MATCH_LIMIT_DEPTH", to: "MATCH_LIMIT"),
    .define("MAX_VARLOOKBEHIND", to: "255"),
    .define("NEWLINE_DEFAULT", to: "2"),
    .define("MAX_NAME_SIZE", to: "128"),
    .define("MAX_NAME_COUNT", to: "10000"),
    // macOS SDK 의 <search.h> (Darwin 모듈) 에 정의된 struct entry 와
    // vendor/libgit2/deps/xdiff/xpatience.c 의 struct entry 충돌 방지
    .define("_SEARCH_H_"),
]

let package = Package(
    name: "swift-libgit2",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        // 일반적으로는 이 제품만 쓰면 된다.
        .library(name: "SwiftLibGit2", targets: ["SwiftLibGit2"]),
        // C API 를 직접 쓰고 싶을 때 (draft 코드 호환).
        .library(name: "Clibgit2", targets: ["Clibgit2"]),
    ],
    targets: [
        .target(
            name: "Clibgit2",
            path: "vendor/libgit2",
            exclude: [
                "VERSION.txt",
                "AUTHORS",
                "COPYING",
                "README.md",
                "deps/llhttp/LICENSE-MIT",
                "deps/pcre2/LICENCE.md",
                // 플랫폼 전용 구현: macOS 는 src/util/unix 를 쓴다
                "src/util/win32",
                // 쓰지 않는 해시 백엔드 (Apple 은 CommonCrypto 를 쓴다)
                "src/util/hash/builtin.c",
                "src/util/hash/builtin.h",
                "src/util/hash/collisiondetect.c",
                "src/util/hash/collisiondetect.h",
                "src/util/hash/sha1dc",
                "src/util/hash/rfc6234",
                "src/util/hash/openssl.c",
                "src/util/hash/openssl.h",
                "src/util/hash/mbedtls.c",
                "src/util/hash/mbedtls.h",
                "src/util/hash/win32.c",
                "src/util/hash/win32.h",
            ],
            sources: [
                "src/libgit2",
                "src/util",
                "deps/xdiff",
                "deps/pcre2",
                "deps/llhttp",
            ],
            publicHeadersPath: "include",
            cSettings: libgit2AppleDefines + [
                .headerSearchPath("src/libgit2"),
                .headerSearchPath("src/util"),
                .headerSearchPath("deps/xdiff"),
                .headerSearchPath("deps/pcre2"),
                .headerSearchPath("deps/llhttp"),
            ],
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedLibrary("iconv"),
            ]
        ),
        .target(
            name: "SwiftLibGit2",
            dependencies: ["Clibgit2"]
        ),
        .executableTarget(
            name: "BadgeDemo",
            dependencies: ["SwiftLibGit2"],
            path: "Examples/BadgeDemo"
        ),
        .executableTarget(
            name: "DemoFinder",
            dependencies: ["SwiftLibGit2"],
            path: "demo/DemoFinder"
        ),
        .testTarget(
            name: "SwiftLibGit2Tests",
            dependencies: ["SwiftLibGit2"]
        ),
    ]
)
