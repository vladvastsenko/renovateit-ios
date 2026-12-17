import XCTest
@testable import RenovateCore

final class CatalogTests: XCTestCase {
    func testGTINValidatesAndMatchesEquivalentRepresentations() {
        XCTAssertEqual(CatalogGTIN.key("036000291452"), "00036000291452")
        XCTAssertEqual(CatalogGTIN.key("0036000291452"), "00036000291452")
        XCTAssertNil(CatalogGTIN.key("036000291453"))
        XCTAssertNil(CatalogGTIN.key("００３６０００２９１４５２"))
        XCTAssertNil(CatalogGTIN.key("00000000"))
    }

    func testSaveSearchCorrectAndReopenCatalog() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = folder.appendingPathComponent("Materials.json")
        defer { try? FileManager.default.removeItem(at: folder) }

        var catalog = try MaterialCatalog(file: file)
        var product = CatalogMaterial(name: "  Oak board  ", category: .laminate, barcode: "036000291452",
                                      lengthMM: 1280, widthMM: 192, unitsPerPack: 8, minimumJointMM: 320)
        try catalog.save(product)
        XCTAssertEqual(catalog.search("oak", category: .laminate).first?.name, "Oak board")
        XCTAssertTrue(catalog.search("oak", category: .parquet).isEmpty)
        XCTAssertThrowsError(try catalog.save(.init(name: "Duplicate", barcode: "0036000291452"))) {
            XCTAssertEqual($0 as? CatalogError, .duplicateCode)
        }

        product.name = "Corrected oak"
        try catalog.save(product)
        var reopened = try MaterialCatalog(file: file)
        XCTAssertEqual(reopened.find(barcode: "0036000291452"), product)
        try reopened.remove(id: product.id)
        XCTAssertTrue(try MaterialCatalog(file: file).materials.isEmpty)
    }

    func testInvalidMaterialDoesNotTouchExistingRecord() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Materials.json")
        var catalog = try MaterialCatalog(file: file)
        let original = CatalogMaterial(name: "Board", lengthMM: 800, minimumJointMM: 300)
        try catalog.save(original)
        var broken = original
        broken.minimumJointMM = 900
        XCTAssertThrowsError(try catalog.save(broken))
        XCTAssertEqual(try MaterialCatalog(file: file).materials, [original])
    }

    func testCorruptOrUnknownStorageCannotBeSilentlyOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Materials.json")
        let bytes = Data(#"{"version":99,"materials":[]}"#.utf8)
        try bytes.write(to: file)
        XCTAssertThrowsError(try MaterialCatalog(file: file))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    func testImportStripsTrackingAndOnlyAcceptsKnownDirectHTTPSProductPages() throws {
        let url = try PublicCatalogPage.allowedURL("https://www.k-rauta.fi/tuote/oak/123?utm_source=x#review")
        XCTAssertEqual(url.absoluteString, "https://www.k-rauta.fi/tuote/oak/123")
        XCTAssertTrue(PublicCatalogPage.isSamePage(url, URL(string: "https://k-rauta.fi/tuote/oak/123")!))
        XCTAssertFalse(PublicCatalogPage.isSamePage(url, URL(string: "https://k-rauta.fi/tuote/oak/124")!))
        for bad in ["http://k-rauta.fi/tuote/a", "https://evil.example/tuote/a",
                    "https://k-rauta.fi.evil.example/tuote/a", "https://evil@k-rauta.fi/tuote/a",
                    "https://k-rauta.fi:443/tuote/a", "https://k-rauta.fi/search?q=oak",
                    "https://k-rauta.fi/tuote/%2e%2e/search"] {
            XCTAssertThrowsError(try PublicCatalogPage.allowedURL(bad))
        }
    }

    func testReadOnlyUnambiguousStructuredProductLeavesMissingFieldsForReview() throws {
        let url = try PublicCatalogPage.allowedURL("https://www.k-rauta.fi/tuote/oak/123")
        let html = """
        <script type="application/ld+json">
          {"@graph":[{"@type":"WebPage"},{"@type":"Product","name":"Oak","gtin12":"036000291452",
             "width":{"value":"19.2","unitCode":"CMT"},"depth":{"value":1280,"unitCode":"MMT"},
             "offers":{"@type":"Offer","price":"25.50","priceCurrency":"EUR"}}]}
        </script>
        """
        let material = try PublicCatalogPage.material(html: html, source: url, category: .laminate)
        XCTAssertEqual(material.name, "Oak")
        XCTAssertEqual(material.widthMM, 192)
        XCTAssertEqual(material.lengthMM, 1280)
        XCTAssertEqual(material.price, Decimal(string: "25.50"))
        XCTAssertEqual(material.barcode, "036000291452")
        XCTAssertNil(material.unitsPerPack)
        XCTAssertNil(material.minimumJointMM)
    }

    func testAmbiguousProductAndUnreliableOfferFactsAreNotInvented() throws {
        let url = try PublicCatalogPage.allowedURL("https://www.k-rauta.fi/tuote/oak/123")
        let ambiguous = """
        <script type='application/ld+json'>
          [{"@type":"Product","name":"Oak"},{"@type":"Product","name":"Other"}]
        </script>
        """
        XCTAssertThrowsError(try PublicCatalogPage.material(html: ambiguous, source: url, category: .laminate))
        let single = """
        <script type='application/ld+json'>
          {"@type":"Product","name":"Oak","width":{"value":true,"unitCode":"CMT"},
           "offers":[{"price":"20","priceCurrency":"EUR"},{"price":"10","priceCurrency":"EUR"}]}
        </script>
        """
        let material = try PublicCatalogPage.material(html: single, source: url, category: .laminate)
        XCTAssertNil(material.widthMM)
        XCTAssertNil(material.price)
    }
}
