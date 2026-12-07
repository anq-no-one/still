import Testing
@testable import StillCore

@Suite struct GlossaryTests {
    @Test func replacesEveryListedMistakeInAnyLetterCase() {
        let glossary = Glossary("Kubernetes = cooper netties, Kuber Nettis")

        #expect(glossary.corrected("Cooper Netties, then kuber nettis.") == "Kubernetes, then Kubernetes.")
    }

    @Test func leavesPartsOfLongerWordsAlone() {
        #expect(Glossary("Git = get").corrected("forget together, get it") == "forget together, Git it")
    }

    @Test func prefersTheLongestMistakeAndReplacesOnce() {
        let glossary = Glossary("SQL = sequel\nPostgreSQL = post gray sequel\nServer = SQL")

        #expect(glossary.corrected("post gray sequel and sequel") == "PostgreSQL and SQL")
    }

    @Test func prefersALongerMistakeThatStartsAtTheSameWord() {
        #expect(Glossary("Fresh = new\nNYC = new york").corrected("new york is new") == "NYC is Fresh")
    }

    @Test func ignoresCommentsAndBrokenLines() {
        let glossary = Glossary("# Term = hello\nno separator\n = hello\nWorld =\n")

        #expect(glossary.corrected("hello world") == "hello world")
    }
}
