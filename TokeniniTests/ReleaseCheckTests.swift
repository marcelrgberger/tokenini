import XCTest

final class ReleaseCheckTests: XCTestCase {
    func testReleaseTagsUseNumericOrderingAndRejectUnexpectedVersions() throws {
        let data = Data(#"{"tag_name":"v1.10.0"}"#.utf8)
        XCTAssertEqual(try ReleaseCheck.result(status: 200, data: data, installed: "1.9.9"), .available("1.10.0"))
        XCTAssertEqual(try ReleaseCheck.result(status: 200, data: data, installed: "1.10.0"), .current)
        XCTAssertEqual(try ReleaseCheck.result(status: 200, data: data, installed: "2.0.0"), .current)
        XCTAssertThrowsError(try ReleaseCheck.result(status: 200, data: Data(#"{"tag_name":"dev"}"#.utf8), installed: "1.0.0"))
    }

    func testMissingReleaseIsDistinctFromRequestFailure() throws {
        XCTAssertEqual(try ReleaseCheck.result(status: 404, data: Data(), installed: "1.0.0"), .notFound)
        XCTAssertThrowsError(try ReleaseCheck.result(status: 403, data: Data(), installed: "1.0.0"))
    }
}
