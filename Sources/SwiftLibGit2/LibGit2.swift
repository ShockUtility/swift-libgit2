import Foundation
import Clibgit2

/// libgit2 전역 상태(초기화·버전)를 다루는 진입점.
public enum LibGit2 {
    /// 프로세스에서 한 번만 `git_libgit2_init()` 을 호출한다.
    private static let initialization: Void = {
        _ = git_libgit2_init()
    }()

    /// libgit2 를 초기화한다. 다른 API 들도 호출 전에 자동으로 이 함수를 거친다.
    public static func initialize() {
        _ = initialization
    }

    /// 초기화 횟수를 하나 줄인다. 앱이 종료 직전에 부르면 되고, 안 불러도 동작에는 지장이 없다.
    public static func shutdown() {
        _ = initialization
        git_libgit2_shutdown()
    }

    /// 링크된 libgit2 버전. 예: `"1.9.7"`.
    public static var version: String {
        initialize()
        var major: Int32 = 0
        var minor: Int32 = 0
        var revision: Int32 = 0
        git_libgit2_version(&major, &minor, &revision)
        return "\(major).\(minor).\(revision)"
    }

    /// 이 빌드에서 켜진 기능 목록. 예: `["threads", "nsec"]`.
    /// (네트워크 전송은 이 패키지에서 의도적으로 꺼져 있다.)
    public static var features: [String] {
        initialize()
        let mask = UInt32(bitPattern: git_libgit2_features())
        var names: [String] = []
        if mask & GIT_FEATURE_THREADS.rawValue != 0 { names.append("threads") }
        if mask & GIT_FEATURE_HTTPS.rawValue != 0 { names.append("https") }
        if mask & GIT_FEATURE_SSH.rawValue != 0 { names.append("ssh") }
        if mask & GIT_FEATURE_NSEC.rawValue != 0 { names.append("nsec") }
        if mask & GIT_FEATURE_AUTH_NTLM.rawValue != 0 { names.append("ntlm") }
        return names
    }
}

/// libgit2 호출이 실패했을 때 던지는 오류.
public struct GitError: Error, Equatable, Sendable, CustomStringConvertible {
    /// libgit2 오류 코드 (`git_error_code`, 0 이 아닌 값).
    public let code: Int32
    /// `git_error_last()` 가 알려준 메시지.
    public let message: String
    /// 실패한 API 이름 (예: `"git_status_list_new"`).
    public let operation: String

    public init(code: Int32, message: String, operation: String) {
        self.code = code
        self.message = message
        self.operation = operation
    }

    public var description: String {
        "\(operation) 실패 (code \(code)): \(message)"
    }

    /// `git_error_last()` 를 읽어 오류를 만든 뒤 오류 상태를 비운다.
    static func last(operation: String, code: Int32) -> GitError {
        let message: String
        if let error = git_error_last(), let text = error.pointee.message {
            message = String(cString: text)
        } else {
            message = "알 수 없는 오류"
        }
        git_error_clear()
        return GitError(code: code, message: message, operation: operation)
    }
}
