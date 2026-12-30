import Metal
import Testing
@testable import BakeGPU

struct GPUContextTests {
    @Test func sharedBuffersAreVisibleToCPUAndGPU() async throws {
        let gpu = try GPUContext()
        let buffer = try gpu.makeSharedBuffer(floatCount: 8)
        #expect(buffer.storageMode == .shared)
        let samples = buffer.contents().assumingMemoryBound(to: Float.self)
        for index in 0..<8 { samples[index] = Float(index) }

        try await gpu.scale(buffer, count: 8, by: 2)

        #expect(Array(UnsafeBufferPointer(start: samples, count: 8)) == [0, 2, 4, 6, 8, 10, 12, 14])
    }

    @Test func newBuffersAreZeroed() throws {
        let gpu = try GPUContext()
        let buffer = try gpu.makeSharedBuffer(floatCount: 16)
        let samples = UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: Float.self), count: 16)
        #expect(samples.allSatisfy { $0 == 0 })
    }

    @Test func kernelsNeverWritePastTheirRange() async throws {
        // 1,000 isn't a multiple of a threadgroup width; nothing at or after index 1,000 may change.
        let gpu = try GPUContext()
        let buffer = try gpu.makeSharedBuffer(floatCount: 1_024)
        let samples = buffer.contents().assumingMemoryBound(to: Float.self)
        for index in 0..<1_024 { samples[index] = 1 }

        try await gpu.scale(buffer, count: 1_000, by: 3)

        let all = Array(UnsafeBufferPointer(start: samples, count: 1_024))
        #expect(all[..<1_000].allSatisfy { $0 == 3 })
        #expect(all[1_000...].allSatisfy { $0 == 1 })
    }

    @Test func offsetsTargetOneRegionOfABuffer() async throws {
        let gpu = try GPUContext()
        let buffer = try gpu.makeSharedBuffer(floatCount: 8)
        let samples = buffer.contents().assumingMemoryBound(to: Float.self)
        for index in 0..<8 { samples[index] = 1 }

        try await gpu.scale(buffer, offset: 4, count: 4, by: 5) // e.g. the second channel only

        #expect(Array(UnsafeBufferPointer(start: samples, count: 8)) == [1, 1, 1, 1, 5, 5, 5, 5])
    }
}
