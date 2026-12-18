import CoreText
import Foundation
import PaperContext
import Testing
@testable import MarginKit

/// A two-page sample paper, made as a real PDF for each test.
enum SamplePaper {
    static let pages = [
        """
        Minimum Wages and Employment Across State Borders

        Abstract
        We estimate the employment effect (EE) of the minimum wage (MW) using contiguous county pairs that straddle state borders. Our estimates show small effects on teen employment and earnings.

        1 Introduction
        The debate over the minimum wage turns on whether higher wage floors cost jobs. Earlier studies compared states with different policies, but states differ in many ways. We compare neighboring counties instead, because they share local labor market shocks.
        """,
        """
        2 Data and Method
        Our sample covers every county pair along a state border from 1990 to 2016. The EE is the difference in employment growth between the two sides after one side raises its MW. Table 2 reports the estimates by industry.

        3 Results
        Restaurants show the largest earnings gains and no measurable job losses. The estimates are robust to dropping pairs with large commuting flows.
        """,
    ]

    static func makePDF(title: String? = nil, pages: [String] = SamplePaper.pages, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("paper-\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        var info: [CFString: Any] = [:]
        if let title { info[kCGPDFContextTitle] = title }
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, info as CFDictionary))
        let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
        for text in pages {
            context.beginPDFPage(nil)
            let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            let framesetter = CTFramesetterCreateWithAttributedString(attributed)
            let path = CGPath(rect: box.insetBy(dx: 60, dy: 60), transform: nil)
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), path, nil), context)
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("margin-tests-\(UUID().uuidString)", isDirectory: true)
    }
}

struct PaperLibraryTests {
    let folder = SamplePaper.temporaryFolder()

    @Test func readsAPDFOnDisk() async throws {
        let url = try SamplePaper.makePDF(in: folder)
        let library = PaperLibrary(folder: folder.appendingPathComponent("cache"))
        let brief = try await library.brief(forFile: url)

        #expect(brief.title == "Minimum Wages and Employment Across State Borders")
        #expect(brief.hasText)
        #expect(brief.context.abstract?.hasPrefix("We estimate the employment effect (EE)") == true)
        #expect(brief.context.glossary.contains(.init(short: "EE", long: "employment effect")))
        #expect(brief.context.glossary.contains(.init(short: "MW", long: "minimum wage")))
        #expect(brief.paper.chunks.contains { $0.page == 2 })
    }

    @Test func prefersAGoodMetadataTitle() async throws {
        let url = try SamplePaper.makePDF(title: "Minimum Wage Effects: Evidence from County Pairs", in: folder)
        let brief = try await PaperLibrary(folder: folder.appendingPathComponent("cache")).brief(forFile: url)
        #expect(brief.title == "Minimum Wage Effects: Evidence from County Pairs")

        let junk = try SamplePaper.makePDF(title: "Microsoft Word - draft_v3.docx", in: folder)
        let junkBrief = try await PaperLibrary(folder: folder.appendingPathComponent("cache")).brief(forFile: junk)
        #expect(junkBrief.title == "Minimum Wages and Employment Across State Borders")
    }

    @Test func keepsTheTextOnDiskForNextTime() async throws {
        let url = try SamplePaper.makePDF(in: folder)
        let cache = folder.appendingPathComponent("cache")
        _ = try await PaperLibrary(folder: cache).brief(forFile: url)

        let fresh = PaperLibrary(folder: cache)
        #expect(await fresh.isStored(file: url))
        let again = try await fresh.brief(forFile: url)
        #expect(again.title == "Minimum Wages and Employment Across State Borders")
    }

    @Test func rejectsAFileThatIsNotAPDF() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("page.pdf")
        try Data("<html>Sign in</html>".utf8).write(to: url)
        await #expect(throws: PaperLibrary.LoadError.notPDF) {
            _ = try await PaperLibrary(folder: folder.appendingPathComponent("cache")).brief(forFile: url)
        }
    }

    @Test func downloadsAPDFFromTheWebOnce() async throws {
        let pdf = try Data(contentsOf: SamplePaper.makePDF(in: folder))
        let server = StubServer([StubResponse(status: 200, headers: ["content-type": "application/pdf"], chunks: [pdf])])
        let library = PaperLibrary(folder: folder.appendingPathComponent("cache"), session: server.makeSession())

        let url = URL(string: "https://\(server.host)/papers/mw.pdf#page=2")!
        let brief = try await library.brief(forWeb: url)
        #expect(brief.title == "Minimum Wages and Employment Across State Borders")
        #expect(brief.source == url)
        #expect(server.requests.first?.request.url?.absoluteString == "https://\(server.host)/papers/mw.pdf")

        _ = try await library.brief(forWeb: url)
        #expect(server.requests.count == 1)
    }

    @Test func treatsALoginPageAsNoDocument() async throws {
        let server = StubServer([.json(status: 200, "<html>Please sign in</html>", headers: ["content-type": "text/html"])])
        let library = PaperLibrary(folder: folder.appendingPathComponent("cache"), session: server.makeSession())
        await #expect(throws: PaperLibrary.LoadError.notPDF) {
            _ = try await library.brief(forWeb: URL(string: "https://\(server.host)/doi/10.1000/xyz")!)
        }

        let forbidden = StubServer([.json(status: 403, "Forbidden")])
        let blocked = PaperLibrary(folder: folder.appendingPathComponent("cache"), session: forbidden.makeSession())
        await #expect(throws: PaperLibrary.LoadError.notPDF) {
            _ = try await blocked.brief(forWeb: URL(string: "https://\(forbidden.host)/paper.pdf")!)
        }
    }

    @Test func readsTextFromAWebPage() async throws {
        let library = PaperLibrary(folder: folder.appendingPathComponent("cache"))
        let text = SamplePaper.pages.joined(separator: "\n\n")
        let brief = await library.brief(forText: text, title: "A page", source: URL(string: "https://example.org/article")!)
        #expect(brief.title == "A page")
        #expect(brief.context.glossary.contains(.init(short: "EE", long: "employment effect")))
    }
}

struct PaperBriefTests {
    let brief = PaperBrief(paper: Paper(pages: SamplePaper.pages), title: "Minimum Wages", source: URL(fileURLWithPath: "/tmp/mw.pdf"))

    @Test func findsTheTextAroundAHighlight() {
        let (text, chunks) = brief.nearby("The EE is the difference in employment growth between the two sides")
        #expect(text?.contains("[page 2]") == true)
        #expect(text?.contains("The EE is the difference in employment growth") == true)
        #expect(!chunks.isEmpty)
    }

    @Test func findsPassagesForAQuestionAndSkipsOnesAlreadySent() {
        let first = brief.passages(for: "Which industries show earnings gains?", excluding: [])
        #expect(first.texts.first?.contains("Restaurants") == true)

        let again = brief.passages(for: "Which industries show earnings gains?", excluding: first.chunks)
        #expect(again.chunks.isDisjoint(with: first.chunks))
    }

    @Test func expandsAbbreviationsInQuestions() {
        let result = brief.passages(for: "How is the MW defined?", excluding: [], limit: 1)
        #expect(result.texts.count == 1)
    }

    @Test func describesThePaperForTheSystemPrompt() {
        let context = brief.context
        #expect(context.title == "Minimum Wages")
        #expect(context.glossary.first == .init(short: "EE", long: "employment effect"))
    }
}

struct DocumentLinkTests {
    @Test func turnsArxivAbstractPagesIntoTheirPDF() {
        #expect(DocumentLink.pdfURL(for: URL(string: "https://arxiv.org/abs/2301.01234v2")!).absoluteString == "https://arxiv.org/pdf/2301.01234v2")
        #expect(DocumentLink.pdfURL(for: URL(string: "https://example.org/a.pdf#page=3")!).absoluteString == "https://example.org/a.pdf")
        #expect(DocumentLink.pdfURL(for: URL(string: "https://example.org/abs/1")!).absoluteString == "https://example.org/abs/1")
    }

    @Test func recognisesPDFData() {
        #expect(DocumentLink.isPDF(Data("%PDF-1.7\n...".utf8)))
        #expect(DocumentLink.isPDF(Data("\u{FEFF}\n%PDF-1.4".utf8)))
        #expect(!DocumentLink.isPDF(Data("<!doctype html>".utf8)))
    }

    @Test func spotsLinksToPDFs() {
        #expect(DocumentLink.looksLikePDF(URL(string: "https://example.org/paper.PDF")!))
        #expect(DocumentLink.looksLikePDF(URL(string: "https://arxiv.org/abs/2301.01234")!))
        #expect(!DocumentLink.looksLikePDF(URL(string: "https://example.org/article")!))
    }

    @Test func readsAnAddressThatIsTheWholeWindowTitle() {
        #expect(DocumentLink.webAddress(inTitle: "https://arxiv.org/pdf/1409.3215")?.absoluteString == "https://arxiv.org/pdf/1409.3215")
        #expect(DocumentLink.webAddress(inTitle: " http://example.org/a.pdf\n")?.absoluteString == "http://example.org/a.pdf")
        #expect(DocumentLink.webAddress(inTitle: "Sequence to Sequence Learning with Neural Networks") == nil)
        #expect(DocumentLink.webAddress(inTitle: "paper.pdf") == nil)
        #expect(DocumentLink.webAddress(inTitle: "https://example.org/a.pdf - Google Chrome") == nil)
        #expect(DocumentLink.webAddress(inTitle: "file:///Users/me/a.pdf") == nil)
        #expect(DocumentLink.webAddress(inTitle: "https://") == nil)
    }
}

struct PaperTitleTests {
    @Test func skipsJunkTitles() {
        #expect(PaperTitle.choose(metadata: "Microsoft Word - final.docx", fromText: "Real Title Here", fileName: "x.pdf") == "Real Title Here")
        #expect(PaperTitle.choose(metadata: "untitled", fromText: nil, fileName: "smith2020.pdf") == "smith2020")
        #expect(PaperTitle.choose(metadata: "  Two   Words ", fromText: nil, fileName: nil) == "Two Words")
        #expect(PaperTitle.choose(metadata: nil, fromText: nil, fileName: nil) == "Untitled document")
    }
}
