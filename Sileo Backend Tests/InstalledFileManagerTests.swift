import XCTest
@testable import Sileo

final class InstalledFileManagerTests: XCTestCase {
    func testManagerPriorityAndQueries() {
        for (installed, expected, queries): ([String], InstalledFileManager?, [String]) in [
            (["filza", "fila"], .filza, ["filza"]),
            (["filza"], .filza, ["filza"]),
            (["fila"], .fila, ["filza", "fila"]),
            ([], nil, ["filza", "fila"])
        ] {
            var queried: [String] = []
            let selected = InstalledFileManager.preferred { url in
                queried.append(url.scheme!)
                return installed.contains(url.scheme!)
            }
            XCTAssertEqual(selected, expected)
            XCTAssertEqual(queried, queries)
        }
    }

    func testFilaLocatesTheExactPath() throws {
        for path in ["/", "/var/mobile/目录/a b#1%23?.deb"] {
            let url = try XCTUnwrap(InstalledFileManager.fila.viewURL(path: path))
            let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(parts.scheme, "fila")
            XCTAssertEqual(parts.host, "view")
            XCTAssertEqual(parts.path, path)
            XCTAssertNil(parts.query)
            XCTAssertNil(parts.fragment)
        }
        XCTAssertEqual(InstalledFileManager.filza.viewURL(path: "/var/mobile")?.absoluteString,
                       "filza://view//var/mobile")
    }
}
