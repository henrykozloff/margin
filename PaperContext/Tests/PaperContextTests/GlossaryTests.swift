import Testing
@testable import PaperContext

struct GlossaryTests {

    @Test func findsSimpleDefinition() {
        let glossary = Glossary(text: "We study the Long Name (LN) of each word.")
        #expect(glossary.entries == [Abbreviation(short: "LN", long: "Long Name")])
    }

    @Test func findsSeveralInPaperOrder() {
        let text = """
        Gross domestic product (GDP) grew while the consumer price index (CPI) fell. \
        We use instrumental variables (IV) throughout.
        """
        let glossary = Glossary(text: text)
        #expect(glossary.entries.map(\.short) == ["GDP", "CPI", "IV"])
        #expect(glossary.longForm(of: "CPI") == "consumer price index")
        #expect(glossary.longForm(of: "IV") == "instrumental variables")
    }

    @Test func skipsWordsThatAreNotPartOfTheName() {
        let glossary = Glossary(text: "In this paper we propose a recurrent neural network (RNN) for text.")
        #expect(glossary.longForm(of: "RNN") == "recurrent neural network")
    }

    @Test func prefersWholeWordsOverLettersInsideAWord() {
        let glossary = Glossary(text: "Economists argue about the employment effect (EE) of wages.")
        #expect(glossary.longForm(of: "EE") == "employment effect")
    }

    @Test func handlesMixedCaseAndDigits() {
        let text = "Messenger RNA (mRNA) is read by the ribosome. We rank with Best Match 25 (BM25)."
        let glossary = Glossary(text: text)
        #expect(glossary.longForm(of: "mRNA") == "Messenger RNA")
        #expect(glossary.longForm(of: "BM25") == "Best Match 25")
    }

    @Test func handlesPluralShortForm() {
        let glossary = Glossary(text: "We train convolutional neural networks (CNNs) on images.")
        #expect(glossary.longForm(of: "CNNs") == "convolutional neural networks")
    }

    @Test func worksAcrossLineBreaks() {
        let glossary = Glossary(text: "the average treatment\neffect (ATE) is")
        #expect(glossary.longForm(of: "ATE") == "average treatment effect")
    }

    @Test func ignoresBracketsThatAreNotAbbreviations() {
        let text = "As shown before (see Table 2), prices rose (2019) and fell (i.e. slowly) (p < 0.05)."
        #expect(Glossary(text: text).entries.isEmpty)
    }

    @Test func ignoresBracketsWithNoMatchingWords() {
        #expect(Glossary(text: "The results were strong (XYZ).").entries.isEmpty)
    }

    @Test func firstDefinitionWins() {
        let text = "Long Name (LN) appears. Later, Lumpy Noodle (LN) appears."
        #expect(Glossary(text: text).entries == [Abbreviation(short: "LN", long: "Long Name")])
    }

    @Test func takesShortFormBeforeACommaOrSemicolon() {
        let glossary = Glossary(text: "We use difference in differences (DiD; Card and Krueger 1994).")
        #expect(glossary.longForm(of: "DiD") == "difference in differences")
    }

    @Test func findsAbbreviationsInASelection() {
        let glossary = Glossary(text: "Long Name (LN) and Other Thing (OT) and Third Item (TI).")
        let found = glossary.entries(appearingIn: "Both LNs beat OT here.")
        #expect(found.map(\.short) == ["LN", "OT"])
    }
}
