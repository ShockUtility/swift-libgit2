# swift-libgit2

libgit2 의 C 소스를 이 저장소 안에 그대로 넣고(vendoring), 그 위에 "폴더 하나의 git 상태"만 읽는 얇은 Swift API 를 올린 macOS 전용 패키지.

```swift
import SwiftLibGit2

if let summary = GitStatusBadge.summary(forFolder: folderURL) {
    row.gitBadge = summary.badgeText   // "main ↑1 ↓2 *3", nil 이면 배지 숨김
}
```

## 무엇인가

- `vendor/libgit2` — libgit2 **1.9.7** 원본 소스(include, src/libgit2, src/util, deps/xdiff·pcre2·llhttp). 빌드는 CMake 없이 SwiftPM C 타겟이 직접 한다.
- `Sources/SwiftLibGit2` — 저장소 열기, HEAD 브랜치, status 집계(staged/changed/conflicted), 파일별 변경 목록, ahead/behind, 해제(defer/close) 처리.
- `Demo/DemoFinder` — 파일·폴더 행별 git 마크를 표시하는 macOS SwiftUI 파인더 데모 앱.
- `Scripts/update-libgit2.sh` — libgit2 새 버전으로 벤더 소스를 다시 채우는 스크립트.

## 왜 만들었나

macOS 파인더 대체 앱은 App Sandbox + Hardened Runtime 환경이라 시스템 `git` 실행이 막혀 있다. 폴더 목록에 브랜치명·변경 개수·ahead/behind 배지를 달려면 git 을 라이브러리로 써야 하고, 그래서 libgit2 가 필요하다.

서드파티 SPM 래퍼(`Formkunft/swift-libgit2`, `swift-developer-tools/swift-libgit2`, `libgit2-apple`)도 같은 일을 하지만, 그 패키지의 관리가 끊기면 태그된 버전이 더 이상 빌드되지 않게 된다. libgit2 소스를 우리 저장소에 두면 그 위험이 없어지고, 올리고 싶을 때만 우리가 올린다.

네트워크 기능(clone·fetch·push, HTTPS·SSH)은 쓰지 않는다. 전송 계층을 빌드에서 빼서 SecureTransport/OpenSSL/libssh2 링크와 그에 따르는 설정을 통째로 없앴다. 남은 외부 링크는 macOS SDK 의 `z`(zlib)와 `iconv` 뿐이다.

## 요구 사항

- macOS 13 이상
- Swift 5.9 이상 (Xcode 15 이상)
- Apple Silicon / Intel 모두 (아키텍처별 추가 설정 없음)

## SPM 으로 추가하기

```swift
// Package.swift
dependencies: [
    .package(url: "https://github.com/ShockUtility/swift-libgit2.git", from: "0.1.0"),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "SwiftLibGit2", package: "swift-libgit2"),
        ]
    ),
]
```

C API 를 직접 쓰고 싶으면 같은 방식으로 `Clibgit2` 제품을 쓰면 된다. `import Clibgit2` 로 `git_*` 함수를 그대로 호출할 수 있다.

## 사용 예

```swift
import SwiftLibGit2

// 1) 편의 API — 폴더 하나
let summary = GitStatusBadge.summary(forFolder: folderURL)
print(summary?.badgeText ?? "-")          // "main ↑1 *3" 또는 "-"

// 2) 직접 열어서 세부 값을 쓸 때
let repo = try GitRepository(url: folderURL)   // 그 폴더 자체만 본다(상위 탐색 없음)
defer { repo.close() }

let status = try repo.status()             // branch, staged, changed, conflicted
let divergence = try repo.aheadBehind()    // upstream 이 있을 때만 값이 나온다
print(status.branch ?? "detached", status.staged, status.changed, divergence?.ahead ?? 0)

// 3) 상위 폴더까지 거슬러 올라가 저장소를 찾을 때
let enclosing = try GitRepository(url: someFileURL, searchParentDirectories: true)
```

### API 한눈에

| 타입 | 역할 |
| --- | --- |
| `LibGit2` | `git_libgit2_init()` 1회 처리, `LibGit2.version`, `LibGit2.features` |
| `GitRepository` | 저장소 핸들. `init(url:searchParentDirectories:)`, `close()`, `headBranchName`, `isHeadDetached`, `status(...)`, `changes(...)`, `aheadBehind()`, `snapshot(...)`, `gitDirectoryURL`, `commonDirectoryURL`, `isHeadUnborn`, `fileStatus(atRelativePath:)` |
| `GitStatusSummary` | `branch`, `ahead`, `behind`, `staged`, `changed`, `conflicted`, `isDirty`, `badgeText` |
| `GitFileChange` / `GitFileStatus` | 파일별 상대 경로(`path`, `oldPath`)와 `git_status_t` 플래그(`indexNew`, `workdirModified`, `workdirNew`, `workdirDeleted`, `indexRenamed`, `conflicted` 등) |
| `GitStatusBadge` | `summary(forFolder:)`, `isRepository(at:)` |
| `GitError` | 실패한 API 이름 + libgit2 오류 코드/메시지 (`Sendable`) |

### 집계 규칙

- `staged` — index 변경: new / modified / deleted / renamed / typechange
- `changed` — 워킹트리 변경: 위와 같은 종류 + untracked (옵션으로 untracked 폴더 재귀 여부 조절)
- `conflicted` — 충돌 항목. 있으면 배지는 `*n` 대신 `!n`
- `ahead`/`behind` — 현재 로컬 브랜치에 upstream 이 설정된 경우에만 `git_graph_ahead_behind` 로 계산. upstream 이 없거나 detached HEAD 면 0
- 서브모듈은 상태 집계에서 제외(`GIT_STATUS_OPT_EXCLUDE_SUBMODULES`)

`badgeText` 는 `branch ↑ahead ↓behind *staged+changed` 또는 `!conflicted` 를 이어 붙인 문자열이다. 보여줄 것이 없으면(브랜치도 없고 변경도 없음) `nil`.

## 빌드와 확인

```sh
swift build
swift test
swift run DemoFinder .
```

## 데모 파인더 앱 (`DemoFinder`)

`Demo/DemoFinder` 에 `SwiftLibGit2` 만 의존하는 macOS SwiftUI 파인더 데모가 들어 있다. 폴더를 열 때 `GitRepository.changes(...)` 를 한 번만 호출해 경로→상태 맵으로 캐시하고, FSEvents 로 변경을 감지해 갱신한다.

- 목록/그리드 보기 전환 (⌘1 / ⌘2, 마지막 보기 모드 기억)
- Git 마크별 필터 칩 (Added / Modified / Untracked 등 개수 표시)
- Quick Look 미리보기 (⌘Y), 폴더를 창에 끌어다 놓아 열기
- 인스펙터의 staged·working tree·conflict 비율 막대
- 최근 연 저장소 목록을 앱 재시작 후에도 유지, 저장소 기준 상대 경로 복사

### 빌드와 실행

```sh
swift build --product DemoFinder
swift run DemoFinder
# 특정 저장소 폴더를 바로 열려면 경로를 인자로 넘긴다:
swift run DemoFinder .
```

### 행별 git 마크 의미

| 마크 | 색상 | 의미 |
| --- | --- | --- |
| `A` | 초록 | 스테이징된 새 파일 (`indexNew`) |
| `M` | 주황 | 수정된 파일 (`indexModified` / `workdirModified` / `typechange`) |
| `N` | 초록 | 추적되지 않은 새 파일 (`workdirNew`, untracked) |
| `D` | 빨강 | 삭제된 파일 (`indexDeleted` / `workdirDeleted`) |
| `R` | 파랑 | 이름 변경된 파일 (`indexRenamed` / `workdirRenamed`) |
| `!` | 보라 | 병합 충돌 파일 (`conflicted`) |

폴더 행에는 그 폴더 자체가 git 저장소일 때만 요약 배지(예: `main *3`)가 표시되며, 일반 폴더에는 배지가 표시되지 않는다.

## 구조

```
Package.swift
Scripts/update-libgit2.sh          # 벤더 소스 갱신
Sources/SwiftLibGit2/              # Swift API
Demo/DemoFinder/                   # SwiftUI 파인더 데모 앱
Tests/SwiftLibGit2Tests/           # 단위 테스트
vendor/libgit2/                    # libgit2 1.9.7 (CMake 파일 없음)
  include/  src/libgit2/  src/util/
  deps/xdiff/  deps/pcre2/  deps/llhttp/
  COPYING  AUTHORS  README.md  VERSION.txt
```

## libgit2 버전 올리는 방법

```sh
./Scripts/update-libgit2.sh 1.10.0
swift build && swift test
```

스크립트가 하는 일: 새 태그의 tarball 을 받아 `vendor/libgit2` 를 지우고 `include`, `src`, `deps/{xdiff,pcre2,llhttp}`, 라이선스/저작자 파일만 다시 복사한다. CMake 파일과 CMake 가 만드는 `*.in` 템플릿, `src/cli` 는 지운다.

올린 뒤 꼭 확인할 것:

1. **기능 매크로 이름** — `Package.swift` 의 `libgit2AppleDefines` 는 원래 CMake 가 `src/util/git2_features.h` 로 생성하던 값을 손으로 적어 둔 것이다. 새 버전에서 매크로가 바뀌면 `git show v<새버전>:src/util/git2_features.h.in` 과 비교해서 맞춘다.
2. **소스 디렉터리 변화** — `src/libgit2` 안에 새 하위 디렉터리가 생기면 `Package.swift` 의 `sources`/`exclude` 를 손봐야 한다. 플랫폼 전용 디렉터리(`src/util/win32`)와 안 쓰는 해시 백엔드는 지금도 `exclude` 에 들어 있다.
3. **pcre2 · llhttp 버전** — `deps/` 아래가 갱신되면 `Package.swift` 의 pcre2 define(`PCRE2_CODE_UNIT_WIDTH`, `LINK_SIZE` 등)이 여전히 맞는지 본다.

## 라이선스

- 이 저장소의 Swift 코드와 스크립트: **MIT** — [LICENSE](LICENSE)
- `vendor/libgit2` 아래 libgit2 소스: **GPLv2 + linking exception** — 전문은 [vendor/libgit2/COPYING](vendor/libgit2/COPYING). 링크 예외 덕분에 이 패키지를 링크한 앱을 GPL 로 공개할 필요는 없지만, 조건은 COPYING 원문을 따른다.
- 함께 들어 있는 pcre2(BSD-3-Clause WITH PCRE2-exception), llhttp(MIT), xdiff(libgit2 에 포함), 그리고 링크하는 macOS SDK zlib(zlib license)의 고지는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 에 원문과 함께 정리해 두었다.

MIT 는 이 저장소에서 새로 쓴 코드에만 적용되고, vendor 소스에는 각자의 라이선스가 그대로 적용된다.

## 알려진 한계

- macOS 전용 설정이다. Linux/Windows 용 define 은 넣지 않았다.
- 네트워크 동작 없음: clone/fetch/push, HTTPS, SSH 전송을 빌드에서 제외했다. 원격 저장소를 다루는 API(`git_remote_*`)를 호출하면 전송을 찾지 못해 실패한다.
- 서브모듈 내부 상태는 세지 않는다.
- 큰 저장소에서 매 행마다 부르면 느릴 수 있다. 보이는 행만, 캐시 + FSEvents 무효화 조합을 권한다(호출부 책임).
