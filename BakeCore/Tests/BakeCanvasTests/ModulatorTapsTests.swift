import BakeGraph
import Foundation
import Testing
@testable import BakeCanvas

/// V2 (2e-2): Tap Audio From — the canvas audio a modulator's inputs can listen to.
struct ModulatorTapsTests {
    /// Audio → Filters → Frequency Splitter, and a quick Envelope Follower.
    private struct Rig {
        var project: ProjectFile
        let audio: NodeID
        let filters: NodeID
        let splitter: NodeID
        let modulator: NodeID
        var port: PinRef { PinRef(node: modulator, pin: "in1") }
        var output: PinRef { PinRef(node: modulator, pin: "out1") }
    }

    private func rig() throws -> Rig {
        var project = ProjectFile()
        let audio = project.addNode(.audio, at: CanvasPoint(x: 0, y: 0))
        let filters = project.addNode(.filters, at: CanvasPoint(x: 300, y: 0))
        let splitter = project.addNode(.frequencySplitter, at: CanvasPoint(x: 600, y: 0))
        try project.connect(from: PinRef(node: audio, pin: "out"), to: PinRef(node: filters, pin: "in"))
        try project.connect(from: PinRef(node: filters, pin: "out"), to: PinRef(node: splitter, pin: "in"))
        let added = project.addQuickModulator(.envelopeFollower)
        return Rig(project: project, audio: audio, filters: filters, splitter: splitter, modulator: try #require(added))
    }

    @Test func aFollowerHasOneInputCalledTap() throws {
        var rig = try rig()
        #expect(ModulatorTaps.inputs(of: rig.modulator, in: rig.project).map(\.name) == ["Tap"])
        let added = rig.project.addQuickModulator(.lfo)
        let lfo = try #require(added)
        #expect(ModulatorTaps.inputs(of: lfo, in: rig.project).isEmpty)
    }

    @Test func choicesAreEveryAudioOutputInCanvasOrderWithTheirNames() throws {
        let rig = try rig()
        let choices = ModulatorTaps.choices(for: rig.port, in: rig.project)
        #expect(Array(choices.prefix(2)).map(\.name) == ["Audio", "Filters"])
        #expect(Array(choices.prefix(2)).map(\.source) == [PinRef(node: rig.audio, pin: "out"), PinRef(node: rig.filters, pin: "out")])
        let bands = choices.dropFirst(2)
        #expect(bands.count > 1)
        #expect(bands.allSatisfy { $0.source.node == rig.splitter && $0.name.hasPrefix("Frequency Splitter › ") })
        #expect(bands.first?.name == "Frequency Splitter › Low")
        #expect(choices.allSatisfy { !$0.wouldLoop }, "the modulator drives nothing yet")
    }

    @Test func sourcesDownstreamOfATargetWouldLoop() throws {
        var rig = try rig()
        try rig.project.assign(rig.output, to: rig.filters, parameter: "cutoff")
        let choices = ModulatorTaps.choices(for: rig.port, in: rig.project)
        #expect(choices.first { $0.source.node == rig.audio }?.wouldLoop == false)
        #expect(choices.first { $0.source.node == rig.filters }?.wouldLoop == true)
        #expect(choices.filter { $0.source.node == rig.splitter }.allSatisfy { $0.wouldLoop })
    }

    @Test func theSourceFollowsTheTap() throws {
        var rig = try rig()
        #expect(ModulatorTaps.source(of: rig.port, in: rig.project) == nil)
        try rig.project.setTap(rig.port, from: PinRef(node: rig.filters, pin: "out"))
        #expect(ModulatorTaps.source(of: rig.port, in: rig.project) == PinRef(node: rig.filters, pin: "out"))
        try rig.project.setTap(rig.port, from: nil)
        #expect(ModulatorTaps.source(of: rig.port, in: rig.project) == nil)
    }

    @Test func theDefaultTapIsWhatFeedsTheCard() throws {
        var rig = try rig()
        #expect(ModulatorTaps.defaultTap(for: rig.filters, in: rig.project) == PinRef(node: rig.audio, pin: "out"))
        #expect(ModulatorTaps.defaultTap(for: rig.audio, in: rig.project) == nil, "Audio has no audio input")
        let lone = rig.project.addNode(.filters, at: CanvasPoint(x: 0, y: 400))
        #expect(ModulatorTaps.defaultTap(for: lone, in: rig.project) == nil, "nothing wired into it")
    }
}
