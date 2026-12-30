import Foundation
import Testing
import TokfuelCore

struct UserHomeTests {
    @Test func ホームの中だけをチルダに縮める() {
        #expect(UserHome.abbreviate(UserHome.path) == "~")
        #expect(UserHome.abbreviate(UserHome.path + "/.claude") == "~/.claude")
        #expect(UserHome.abbreviate(UserHome.path + "-old/.claude") == UserHome.path + "-old/.claude")
        #expect(UserHome.abbreviate("/Volumes/x") == "/Volumes/x")
    }
}
