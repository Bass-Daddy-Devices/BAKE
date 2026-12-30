import Foundation
import Testing
@testable import BakeGraph
@testable import BakeRender

/// A modulator must sound exactly like the same rig wired on the canvas: it is that rig, flattened.
struct ModulatorRenderTests {
    private let sourceAsset = AssetID(UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!)
    private let lfoSettings: [ParameterID: ParameterValue] = ["rate": .number(3), "shape": .choice("triangle")]
    private let cutoff = NodeCatalog.modulationPinID(for: "cutoff")

    /// Audio → Filters (Cutoff ticked, trim −0.6) → Bake "main".
    private struct Base {
        var patch: Patch
        let audio: NodeID
        let filters: NodeID
    }

    private func base(in directory: URL) throws -> Base {
        var patch = Patch()
        try patch.source(sourceAsset, channels: 2, frames: 24_000, in: directory)
        let audio = patch.graph.add(.audio, NodeCatalog.defaultParameters(for: .audio), asset: sourceAsset)
        let filters = patch.graph.add(.filters, NodeCatalog.defaultParameters(for: .filters), modulated: ["cutoff"])
        patch.wire(audio, "out", to: filters)
        patch.bake("main", from: filters)
        patch.graph.project.setTrim(-0.6, for: "cutoff", of: filters)
        return Base(patch: patch, audio: audio, filters: filters)
    }

    @Test func anLFOModulatorRendersLikeTheWiredLFO() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let lfo = wired.patch.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        wired.patch.wire(lfo, "out", to: wired.filters, cutoff)

        var modulated = try base(in: directory)
        let definition = ModulatorFixture.lfo(in: &modulated.patch.graph.project, parameters: lfoSettings)
        let added = modulated.patch.graph.project.addModulator(definition: definition)
        let modulator = try #require(added)
        try modulated.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: modulated.filters, parameter: "cutoff")
        #expect(modulated.patch.graph.project.edges.count == 2, "no modulation wire on the canvas")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let chunked = try await modulated.patch.render(in: directory.appendingPathComponent("mod"), chunkFrames: 777)
        let whole = try await modulated.patch.render(in: directory.appendingPathComponent("whole"), chunkFrames: 1 << 20)
        let samples = try #require(expected["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(chunked["main"] == samples)
        #expect(whole["main"] == samples)

        let dry = try await base(in: directory).patch.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        #expect(dry["main"] != samples, "the modulation must actually move the sound")
    }

    @Test func aFollowerTapRendersLikeTheWiredFollower() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let follower = wired.patch.graph.add(.envelopeFollower, NodeCatalog.defaultParameters(for: .envelopeFollower))
        wired.patch.wire(wired.audio, "out", to: follower)
        wired.patch.wire(follower, "out", to: wired.filters, cutoff)

        var modulated = try base(in: directory)
        let definition = ModulatorFixture.follower(in: &modulated.patch.graph.project)
        let added = modulated.patch.graph.project.addModulator(definition: definition)
        let modulator = try #require(added)
        try modulated.patch.graph.project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: modulated.audio, pin: "out"))
        try modulated.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: modulated.filters, parameter: "cutoff")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await modulated.patch.render(in: directory.appendingPathComponent("mod"), chunkFrames: 777)
        let samples = try #require(expected["main"])
        #expect(actual["main"] == samples)

        let dry = try await base(in: directory).patch.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        #expect(dry["main"] != samples, "the follower must actually move the sound")
    }

    @Test func aQuickLFORendersLikeTheWiredLFO() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let lfo = wired.patch.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        wired.patch.wire(lfo, "out", to: wired.filters, cutoff)

        var quick = try base(in: directory)
        let added = quick.patch.graph.project.addQuickModulator(.lfo)
        let modulator = try #require(added)
        let inner = try #require(quick.patch.graph.project.modulator(modulator)
            .flatMap { quick.patch.graph.project.definition(of: $0) }?.nodes.first { $0.kind == .lfo })
        for (parameter, value) in lfoSettings {
            quick.patch.graph.project.setParameter(CustomNodeDefinition.promotedParameter(parameter, of: inner.id), of: modulator, to: value)
        }
        try quick.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: quick.filters, parameter: "cutoff")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await quick.patch.render(in: directory.appendingPathComponent("quick"), chunkFrames: 777)
        let samples = try #require(expected["main"])
        #expect(actual["main"] == samples)
    }

    /// A rig edited the Studio's way (inside + storeInside): LFO → S&H, the S&H wired to the output.
    @Test func aStudioRigRendersLikeTheWiredChain() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let lfo = wired.patch.graph.add(.lfo, NodeCatalog.defaultParameters(for: .lfo).merging(lfoSettings) { $1 })
        let hold = wired.patch.graph.add(.sampleAndHold, NodeCatalog.defaultParameters(for: .sampleAndHold))
        wired.patch.wire(lfo, "out", to: hold, "signal")
        wired.patch.wire(hold, "out", to: wired.filters, cutoff)

        var studio = try base(in: directory)
        let added = studio.patch.graph.project.addQuickModulator(.sampleAndHold)
        let modulator = try #require(added)
        let definition = try #require(studio.patch.graph.project.modulator(modulator)?.customDefinition)
        var inner = try #require(studio.patch.graph.project.inside(definition))
        let innerHold = try #require(inner.nodes.first { $0.kind == .sampleAndHold })
        let innerLFO = inner.addNode(.lfo, at: CanvasPoint(x: -300, y: 0))
        for (parameter, value) in lfoSettings { inner.setParameter(parameter, of: innerLFO, to: value) }
        try inner.connect(from: PinRef(node: innerLFO, pin: "out"), to: PinRef(node: innerHold.id, pin: "signal"))
        studio.patch.graph.project.storeInside(inner, into: definition)
        try studio.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: studio.filters, parameter: "cutoff")
        #expect(studio.patch.graph.project.edges.count == 2, "no modulation wire on the canvas")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let actual = try await studio.patch.render(in: directory.appendingPathComponent("studio"), chunkFrames: 777)
        let samples = try #require(expected["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(actual["main"] == samples)

        let dry = try await base(in: directory).patch.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        #expect(dry["main"] != samples, "the modulation must actually move the sound")
    }

    /// 2e-2: New Modulator ▸ Envelope Follower, tapping Audio, sounds like the follower wired on the canvas.
    @Test func aQuickFollowerTapRendersLikeTheWiredFollower() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var wired = try base(in: directory)
        let follower = wired.patch.graph.add(.envelopeFollower, NodeCatalog.defaultParameters(for: .envelopeFollower))
        wired.patch.wire(wired.audio, "out", to: follower)
        wired.patch.wire(follower, "out", to: wired.filters, cutoff)

        var quick = try base(in: directory)
        let added = quick.patch.graph.project.addQuickModulator(.envelopeFollower)
        let modulator = try #require(added)
        try quick.patch.graph.project.setTap(PinRef(node: modulator, pin: "in1"), from: PinRef(node: quick.audio, pin: "out"))
        try quick.patch.graph.project.assign(PinRef(node: modulator, pin: "out1"), to: quick.filters, parameter: "cutoff")
        #expect(quick.patch.graph.project.edges.count == 2, "no tap or modulation wire on the canvas")

        let expected = try await wired.patch.render(in: directory.appendingPathComponent("wired"), chunkFrames: 777)
        let chunked = try await quick.patch.render(in: directory.appendingPathComponent("quick"), chunkFrames: 777)
        let whole = try await quick.patch.render(in: directory.appendingPathComponent("whole"), chunkFrames: 1 << 20)
        let samples = try #require(expected["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(chunked["main"] == samples)
        #expect(whole["main"] == samples)

        let dry = try await base(in: directory).patch.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        #expect(dry["main"] != samples, "the follower must actually move the sound")
    }

    /// 2e-2: modulators that drive nothing aren't compiled, so they can't change the sound — untapped,
    /// tapped, a source or a follower.
    @Test func unassignedModulatorsDontChangeTheSound() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var idle = try base(in: directory)
        idle.patch.graph.project.addQuickModulator(.lfo)
        idle.patch.graph.project.addQuickModulator(.pitchFollower)
        let added = idle.patch.graph.project.addQuickModulator(.envelopeFollower)
        let tapped = try #require(added)
        try idle.patch.graph.project.setTap(PinRef(node: tapped, pin: "in1"), from: PinRef(node: idle.audio, pin: "out"))
        #expect(idle.patch.graph.project.modulators.count == 3)

        let dry = try await base(in: directory).patch.render(in: directory.appendingPathComponent("dry"), chunkFrames: 777)
        let actual = try await idle.patch.render(in: directory.appendingPathComponent("idle"), chunkFrames: 777)
        let samples = try #require(dry["main"])
        #expect(samples.count == 2 && samples[0].count == 24_000)
        #expect(actual["main"] == samples)
    }
}
