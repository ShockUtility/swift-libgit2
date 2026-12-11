import Foundation
import SwiftLibGit2

// 폴더를 인자로 받아 배지 문구를 출력하는 예제.
//
//   swift run BadgeDemo . ~/Projects/SomeProject
//
// git 저장소가 아닌 폴더는 "-" 로 표시한다.

let arguments = Array(CommandLine.arguments.dropFirst())

print("libgit2 \(LibGit2.version) (features: \(LibGit2.features.joined(separator: ", ")))")

if arguments.isEmpty {
    print("usage: BadgeDemo <folder> [<folder> ...]")
} else {
    for argument in arguments {
        let url = URL(fileURLWithPath: (argument as NSString).expandingTildeInPath)

        if let summary = GitStatusBadge.summary(forFolder: url), let text = summary.badgeText {
            print("\(text)\t\(url.path)")
        } else {
            print("-\t\(url.path)")
        }
    }
}
