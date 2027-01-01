import Testing
@testable import VolumeSplitCore

@Suite struct DiagnosticsTests {
    @Test func reportListsTheHeaderThenEachSection() {
        let text = Diagnostics.format(
            header: [("Volume Split", "0.5"), ("Architecture", "arm64")],
            sections: [
                (title: "Playing now", lines: ["Google Chrome"]),
                (title: "Adjusted applications", lines: []),
            ]
        )
        #expect(text == """
        Volume Split: 0.5
        Architecture: arm64

        == Playing now ==
        Google Chrome

        == Adjusted applications ==
        none

        """)
    }
}

@Suite struct AudioPermissionTests {
    @Test func theSystemValueIsMappedToAState() {
        #expect(AudioPermission.interpret(0) == .authorized)
        #expect(AudioPermission.interpret(1) == .denied)
        #expect(AudioPermission.interpret(2) == .notDetermined)
    }
}
