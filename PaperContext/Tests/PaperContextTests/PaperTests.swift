import Testing
@testable import PaperContext

struct PaperTests {

    static let pages = [
        """
        Minimum Wages and Employment in Fast Food

        Abstract
        We study how a rise in the minimum wage changed employment at fast food \
        restaurants using a difference in differences (DiD) design.

        1 Introduction
        Economists have long argued about the employment effect (EE) of minimum wages.
        """,
        """
        We compare stores in New Jersey with stores in eastern Pennsylvania. \
        The treatment group saw the wage rise in April.

        Our DiD estimate shows no fall in employment. The EE is close to zero.
        """,
        """
        Robustness checks use full time equivalent (FTE) workers. \
        Results hold when part time workers are counted as half.
        """,
    ]

    let paper = Paper(pages: PaperTests.pages, chunker: Chunker(maxWords: 25))

    @Test func findsTitle() {
        #expect(paper.title == "Minimum Wages and Employment in Fast Food")
    }

    @Test func findsAbstract() {
        #expect(paper.abstract?.hasPrefix("We study how a rise") == true)
        #expect(paper.abstract?.hasSuffix("(DiD) design.") == true)
    }

    @Test func abstractOnTheSameLineAsItsHeading() {
        let paper = Paper(text: "A Title Here\nAbstract: This paper shows one simple thing about prices.\n\nIntro text.")
        #expect(paper.abstract == "This paper shows one simple thing about prices.")
    }

    @Test func noAbstractIsNil() {
        #expect(Paper(text: "Just a short note without that heading.").abstract == nil)
    }

    @Test func buildsGlossaryFromAllPages() {
        #expect(paper.glossary.entries.map(\.short) == ["DiD", "EE", "FTE"])
    }

    @Test func nearbyFindsTheSelectionAndItsNeighbours() {
        let near = paper.nearby("We compare stores in New Jersey", radius: 1)
        #expect(near.contains { $0.text.hasPrefix("We compare stores") })
        #expect(near.count == 3)
    }

    @Test func nearbyFallsBackToClosestMatch() {
        let near = paper.nearby("part time workers counted", radius: 0)
        #expect(near.first?.page == 3)
    }

    @Test func relevantUsesGlossaryToExpandQuestions() {
        // The question only says "FTE", but the chunk that defines it should still be found.
        let matches = paper.relevant(to: "what does FTE mean", limit: 1)
        #expect(matches.first?.page == 3)
    }

    @Test func contextHasEverySection() {
        let context = paper.context(
            for: "Economists have long argued about the employment effect",
            question: "which workers count in the robustness checks?")

        #expect(context.contains("Title: Minimum Wages and Employment in Fast Food"))
        #expect(context.contains("Abstract: We study"))
        #expect(context.contains("Abbreviations defined in the paper:\nDiD: difference in differences"))
        #expect(context.contains("EE: employment effect"))
        #expect(context.contains("Passages around the selection:\n[page"))
        #expect(context.contains("Passages related to the question:\n[page 3] Robustness checks"))
    }

    @Test func contextWithoutQuestionHasNoQuestionSection() {
        let context = paper.context(for: "The EE is close to zero.")
        #expect(!context.contains("Passages related to the question"))
    }
}
