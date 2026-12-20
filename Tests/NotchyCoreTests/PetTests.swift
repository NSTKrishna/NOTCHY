import CoreGraphics
import Foundation
import Testing
@testable import NotchyCore

@Suite struct PetTests {
    // MARK: Moods

    @Test func moodFollowsTheSession() {
        #expect(PetMood(.terminal) == .working)
        #expect(PetMood(.responding) == .working)
        #expect(PetMood(.waiting) == .waiting)
        #expect(PetMood(.success) == .happy)
        #expect(PetMood(.failed) == .sad)
        #expect(PetMood(.stopped) == .idle)
    }

    @Test func onlyOngoingMoodsLoop() {
        #expect(PetMood.allCases.filter(\.loops) == [.working, .waiting])
    }

    // MARK: Sheet

    @Test func framesAreCutFromTheirRow() {
        #expect(PetSheet.rect(row: .running, column: 2) == CGRect(x: 384, y: 1456, width: 192, height: 208))
        #expect(PetSheet.isSheet(width: 1536, height: 1872))
        #expect(PetSheet.isSheet(width: 1536, height: 2288))
        #expect(!PetSheet.isSheet(width: 512, height: 512))
    }

    @Test func timelineHasOneMoreKeyTimeThanFrames() {
        for mood in PetMood.allCases {
            let timeline = PetSheet.timeline(PetSheet.rows(for: mood))
            #expect(timeline.keyTimes.count == timeline.frames.count + 1)
            #expect(timeline.keyTimes.first == 0)
            #expect(timeline.keyTimes.last == 1)
            #expect(timeline.keyTimes == timeline.keyTimes.sorted())
            #expect(timeline.frames.allSatisfy { $0.column < PetSheet.columns })
        }
        #expect(abs(PetSheet.timeline([.idle]).duration - 1.1) < 0.0001)
    }

    // MARK: Codex

    @Test func readsTheChosenPet() {
        #expect(CodexPet.chosenID(config: "model = \"gpt\"\n[desktop]\nselected-avatar-id = \"rocky\" # mine\n") == "rocky")
        #expect(CodexPet.chosenID(config: "selected-avatar-id = 'custom:my-cat'") == "custom:my-cat")
        #expect(CodexPet.chosenID(config: "model = \"gpt\"") == "codex")
        #expect(CodexPet.chosenID(config: nil) == "codex")
    }

    @Test func takesThePetOutOfTheApp() throws {
        let app = try Self.makeApp(files: ["codex-spritesheet-v6.aa.webp": "CODEX", "rocky-spritesheet-v5.bb.webp": "ROCKY",
                                           "codex-spritesheet-notes.txt": "no"])
        defer { try? FileManager.default.removeItem(at: app) }
        func sheet(_ id: String) -> String? {
            CodexPet.sheet(id: id, dataDirectory: nil, appPaths: [app.path]).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(sheet("codex") == "CODEX")
        #expect(sheet("rocky") == "ROCKY")
        // One that's gone, or an odd name, falls back to Codex's own.
        #expect(sheet("gone") == "CODEX")
        #expect(sheet("../rocky") == "CODEX")
        #expect(CodexPet.sheet(id: "codex", dataDirectory: nil, appPaths: ["/nowhere.app"]) == nil)
    }

    @Test func readsTheUsersOwnPet() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let pet = home.appendingPathComponent("pets/my-cat")
        try FileManager.default.createDirectory(at: pet, withIntermediateDirectories: true)
        try Data("CAT".utf8).write(to: pet.appendingPathComponent("sheet.webp"))
        try Data("SECRET".utf8).write(to: home.appendingPathComponent("auth.json"))
        let manifest = pet.appendingPathComponent("pet.json")

        try Data(#"{"spritesheetPath":"sheet.webp"}"#.utf8).write(to: manifest)
        #expect(CodexPet.sheet(id: "custom:my-cat", dataDirectory: home.path, appPaths: []) == Data("CAT".utf8))
        // A manifest can't point outside its own folder.
        try Data(#"{"spritesheetPath":"../../auth.json"}"#.utf8).write(to: manifest)
        #expect(CodexPet.sheet(id: "custom:my-cat", dataDirectory: home.path, appPaths: []) == nil)
        #expect(CodexPet.sheet(id: "custom:../pets/my-cat", dataDirectory: home.path, appPaths: []) == nil)
    }

    @Test func rejectsABrokenArchive() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("not an archive at all, just text".utf8).write(to: file)
        #expect(AsarArchive(path: file.path) == nil)
        try Data([4, 0]).write(to: file)
        #expect(AsarArchive(path: file.path) == nil)
    }

    /// An app bundle holding an archive with these files in `webview/assets`.
    private static func makeApp(files: [String: String]) throws -> URL {
        var entries: [String: Any] = [:], contents = Data()
        for (name, text) in files.sorted(by: { $0.key < $1.key }) {
            entries[name] = ["size": text.utf8.count, "offset": "\(contents.count)", "integrity": ["hash": "x"]] as [String: Any]
            contents.append(Data(text.utf8))
        }
        let index = try JSONSerialization.data(withJSONObject: ["files": ["webview": ["files": ["assets": ["files": entries]]]]])
        let padded = (index.count + 3) / 4 * 4
        var archive = Data()
        for number in [4, padded + 8, padded + 4, index.count] {
            withUnsafeBytes(of: UInt32(number).littleEndian) { archive.append(contentsOf: $0) }
        }
        archive.append(index)
        archive.append(Data(count: padded - index.count))
        archive.append(contents)
        let app = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".app")
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try archive.write(to: resources.appendingPathComponent("app.asar"))
        return app
    }

    // MARK: Pixel pet

    /// Four blocks across and a row of two legs; the middle blocks of the second row are cut short.
    private static let drawing = """
        <svg width="40" height="30" viewBox="0 0 40 30" fill="none"><path d="M0 10V0H10V10H0ZM10 10V0H20V10H10ZM20 10V0H30V10H20Z\
        M0 20V10H10V20H0ZM10 20V15H20V20H10ZM20 20V15H30V20H20ZM0 30V20H10V30H0ZM20 30V20H30V30H20Z" fill="#AA5533"/></svg>
        """

    @Test func takesAPixelPetApart() throws {
        let pet = try #require(PixelPet(svg: Self.drawing))
        #expect(pet.size == CGSize(width: 40, height: 30))
        #expect(pet.body.count == 6)
        #expect(pet.legs == [CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 20, y: 0, width: 10, height: 10)])
        #expect(pet.eyes == [CGRect(x: 10, y: 15, width: 10, height: 5), CGRect(x: 20, y: 15, width: 10, height: 5)])
        #expect(pet.color == "#AA5533")
    }

    @Test func refusesDrawingsItCannotTakeApart() {
        #expect(PixelPet(svg: "") == nil)
        #expect(PixelPet(svg: ##"<svg viewBox="0 0 10 10"><path d="M0 0C1 1 2 2 3 3Z" fill="#000000"/></svg>"##) == nil)
        #expect(PixelPet(svg: #"<svg viewBox="0 0 10 10"><path d="M0 10V0H10V10H0Z"/></svg>"#) == nil)
    }
}
