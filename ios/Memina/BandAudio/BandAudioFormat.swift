import Foundation

/// Bench protocol v1 (hardware/esp32-ble-audio-bench/ble-protocol-v1.json): 16 kHz mono IMA-ADPCM over BLE notify.
nonisolated enum BandAudioFormat {
    static let sampleRate = 16_000
    static let samplesPerPacket = 472
    static let serviceUUID = "6e400001-4d45-4d49-4e41-62656e636830"
    static let audioUUID = "6e400002-4d45-4d49-4e41-62656e636830"
    static let controlUUID = "6e400003-4d45-4d49-4e41-62656e636830"
    static let statsUUID = "6e400004-4d45-4d49-4e41-62656e636830"

    private static let steps: [Int] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
        107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
        876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871,
        5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623,
        27086, 29794, 32767
    ]
    private static let indexShift: [Int] = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]

    /// Splits a notification into its sequence number and decoded samples. Every packet carries its own coder state.
    static func decode(_ packet: Data) -> (sequence: UInt32, samples: [Int16])? {
        let bytes = [UInt8](packet)
        guard bytes.count >= 8 else { return nil }
        let sequence = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
        var predictor = Int(Int16(bitPattern: UInt16(bytes[4]) | UInt16(bytes[5]) << 8))
        var index = min(88, Int(bytes[6]))
        var samples: [Int16] = []
        samples.reserveCapacity((bytes.count - 8) * 2)
        for byte in bytes[8...] {
            for code in [Int(byte & 0x0F), Int(byte >> 4)] {
                let step = steps[index]
                var delta = step >> 3
                if code & 4 != 0 { delta += step }
                if code & 2 != 0 { delta += step >> 1 }
                if code & 1 != 0 { delta += step >> 2 }
                predictor = max(-32_768, min(32_767, predictor + (code & 8 != 0 ? -delta : delta)))
                index = max(0, min(88, index + indexShift[code]))
                samples.append(Int16(predictor))
            }
        }
        return (sequence, samples)
    }

    static let headerSize = 44

    /// The 44-byte header of a 16 kHz mono 16-bit PCM WAV, the container the server already accepts.
    static func waveHeader(dataBytes: Int) -> Data {
        var data = Data(capacity: headerSize)
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(clamping: dataBytes)
        data.append(contentsOf: Array("RIFF".utf8)); append(bytes &+ 36)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(bytes)
        return data
    }
}
