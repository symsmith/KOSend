import Testing
@testable import KindleSendCore

@Test func discoveryReplyMatchesKOReaderPattern() {
    #expect(DiscoveryReply.text(hostname: "mac", tcpPort: 9090) == "calibre wireless device client (on mac);0,9090")
}

@Test func passwordHashIsSHA1OfPasswordThenChallenge() {
    #expect(PasswordHash.compute(password: "abc", challenge: "") == "a9993e364706816aba3e25717850c26c9cd0d89d")
}

@Test func lpathReplacesFATForbiddenCharacters() {
    #expect(BookFileName.lpath(for: "a/b\\c:d?e\"f*g<h>i|j.epub") == "a_b_c_d_e_f_g_h_i_j.epub")
}

@Test func lpathKeepsAccentsAndStripsTrailingDotsAndSpaces() {
    #expect(BookFileName.lpath(for: "Élégie. .epub") == "Élégie. .epub")
    #expect(BookFileName.lpath(for: "Notes . ") == "Notes")
}

@Test func lpathReplacesControlCharacters() {
    #expect(BookFileName.lpath(for: "a\u{0}b\u{1F}c\u{7F}.txt") == "a_b_c_.txt")
}

@Test func titleDropsExtension() {
    #expect(BookFileName.title(for: "Fondation — Asimov.epub") == "Fondation — Asimov")
}

@Test func extensionCheckIgnoresCase() {
    #expect(BookFileName.isAccepted(fileName: "Dune.EPUB", acceptedExtensions: ["epub", "pdf"]))
    #expect(!BookFileName.isAccepted(fileName: "Notes.pages", acceptedExtensions: ["epub", "pdf"]))
    #expect(!BookFileName.isAccepted(fileName: "README", acceptedExtensions: ["epub"]))
}
