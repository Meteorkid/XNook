import XCTest
@testable import XNook

@MainActor
final class OfficialReleaseTests: XCTestCase {
    func testDownloadsFollowOnlyGitHubAssetRedirectsOverHTTPS() throws {
        let version = try XCTUnwrap(OfficialReleases(tag: "v2.0.1"))
        let policy = ReleaseRedirects(asset: version.dmgURL)
        XCTAssertTrue(policy.permits(version.dmgURL))
        XCTAssertTrue(policy.permits(URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/1/2?sig=a")!))
        for raw in ["http://release-assets.githubusercontent.com/path", "https://github.com/other/releases/file",
                    "https://github.com:8443/Meteorkid/XNook", "https://example.org/download.dmg",
                    "https://user@objects.githubusercontent.com/x", "https://github.com/Meteorkid/XNook/releases/tag/v2.0.1"] {
            XCTAssertFalse(policy.permits(try XCTUnwrap(URL(string: raw))))
        }
    }

    func testRejectedHEADFallsBackToStableGitHubAPIAndPreservesCancellation() async throws {
        var urls: [URL] = []
        let release = try await OfficialReleases.latest { request in
            let url = try XCTUnwrap(request.url)
            urls.append(url)
            let status = request.httpMethod == "HEAD" ? 405 : 200
            let payload = #"{"tag_name":"v2.0.1","html_url":"https://github.com/Meteorkid/XNook/releases/tag/v2.0.1","assets":[],"draft":false,"prerelease":false}"#
            return (Data(payload.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(urls, [OfficialReleases.latestPage, OfficialReleases.latestAPI])
        XCTAssertEqual(release.normalizedVersion, "2.0.1")
        do {
            _ = try await OfficialReleases.latest { request in
                XCTAssertEqual(request.httpMethod, "HEAD")
                throw URLError(.cancelled)
            }
            XCTFail("Cancelled checks must stop")
        } catch let error as URLError { XCTAssertEqual(error.code, .cancelled) }
    }

    func testUntrustedRedirectsAndPrereleasesAreNotUpdates() async throws {
        for url in [
            "http://github.com/Meteorkid/XNook/releases/tag/v2.0.1",
            "https://example.com/Meteorkid/XNook/releases/tag/v2.0.1",
            "https://github.com/Meteorkid/XIsland/releases/tag/v3.0.0",
            "https://github.com/Meteorkid/XNook/releases/tag/windows-v3.0.0",
            "https://github.com/Meteorkid/XNook/releases/tag/v3.0.0-beta",
            "https://github.com/Meteorkid/XNook/releases/tag/v3.0.0?test=1"
        ] {
            XCTAssertNil(OfficialReleases.from(page: try XCTUnwrap(URL(string: url))))
        }
        for field in ["draft", "prerelease"] {
            do {
                _ = try await OfficialReleases.latest { request in
                    if request.httpMethod == "HEAD" { throw URLError(.timedOut) }
                    let payload = #"{"tag_name":"v3.0.0","html_url":"https://github.com/Meteorkid/XNook/releases/tag/v3.0.0","assets":[],"\#(field)":true}"#
                    return (Data(payload.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                }
                XCTFail("Not a public stable release")
            } catch OfficialReleases.Failure.invalidRelease { }
        }
    }

    func testChecksumMustBelongToExactlyTheExpectedMacDMG() throws {
        let release = try XCTUnwrap(OfficialReleases(tag: "v2.0.1"))
        let hash = String(repeating: "ab", count: 32)
        let valid = hash + "  XNook-2.0.1.dmg\n"
        XCTAssertEqual(try release.expectedHash(from: Data(valid.utf8)), hash)
        for invalid in [valid + valid, hash, hash + "  XNook-2.0.0.dmg", "bad  XNook-2.0.1.dmg"] {
            XCTAssertThrowsError(try release.expectedHash(from: Data(invalid.utf8)))
        }
    }

    func testLatestRedirectWorksWithoutAnyRemainingAPIQuota() async throws {
        var calls: [String] = []
        let release = try await OfficialReleases.latest { request in
            let url = try XCTUnwrap(request.url)
            calls.append(url.absoluteString)
            XCTAssertEqual(request.httpMethod, "HEAD")
            let tag = URL(string: "https://github.com/Meteorkid/XNook/releases/tag/v2.1.0")!
            return (Data(), HTTPURLResponse(url: tag, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(calls, ["https://github.com/Meteorkid/XNook/releases/latest"])
        XCTAssertEqual(release.normalizedVersion, "2.1.0")
        XCTAssertEqual(release.dmgURL?.absoluteString,
                       "https://github.com/Meteorkid/XNook/releases/download/v2.1.0/XNook-2.1.0.dmg")
        XCTAssertEqual(release.officialRelease?.checksumURL.lastPathComponent, "SHA256SUMS-2.1.0.txt")
    }
}
