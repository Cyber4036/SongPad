import XCTest
@testable import SongPadModel

final class DomainErrorTests: XCTestCase {
    private struct ForeignError: Error {
        let detail: String
    }

    func testFailuresCarryTypedErrorsAndForeignThrowablesAreWrapped() {
        let r: Result<Int, DomainException> = domainFailure(CaptureError.permissionDenied)
        XCTAssertEqual(r.domainErrorOrNull as? CaptureError, .permissionDenied)

        let foreign = Result<Int, any Error>.failure(ForeignError(detail: "boom"))
        guard case .unexpected = foreign.domainErrorOrNull as? DataError else {
            return XCTFail("Expected DataError.unexpected")
        }

        let ran = runDomain({ DataError.io(detail: $0.localizedDescription) }) {
            throw ForeignError(detail: "disk")
        }
        guard case .io = ran.domainErrorOrNull as? DataError else {
            return XCTFail("Expected DataError.io")
        }
    }
}
