import Foundation

enum NALUnitType: UInt8 {
    case unspecified = 0
    case slice = 1
    case dpa = 2
    case dpb = 3
    case dpc = 4
    case idr = 5
    case sei = 6
    case sps = 7
    case pps = 8
    case aud = 9
    case endOfSequence = 10
    case endOfStream = 11
    case filler = 12
    case spsExt = 13
    case prefix = 14
    case subSps = 15
    case reserved16 = 16
    case reserved17 = 17
    case reserved18 = 18
    case sliceAux = 19
    case sliceExt = 20
    case sliceDepth = 21
    case reserved22 = 22
    case reserved23 = 23
    case stapa = 24
    case stapb = 25
    case mtap16 = 26
    case mtap24 = 27
    case fua = 28
    case fub = 29
    case reserved30 = 30
    case reserved31 = 31
}

struct NALUnit {
    let type: NALUnitType
    let data: Data
}

class NALUnitParser {
    private var fuaBuffer: Data?
    private var fuaStarted = false

    func parseH264Payload(_ rtpPayload: Data) -> [NALUnit]? {
        guard rtpPayload.count > 0 else { return nil }

        let nalHeader = rtpPayload[0]
        let nalType = NALUnitType(rawValue: nalHeader & 0x1F) ?? .unspecified

        switch nalType {
        case .stapa:
            return parseSTAPA(rtpPayload)
        case .fua:
            return parseFUA(rtpPayload)
        default:
            return [NALUnit(type: nalType, data: rtpPayload)]
        }
    }

    private func parseSTAPA(_ payload: Data) -> [NALUnit]? {
        var nalUnits: [NALUnit] = []
        var offset = 1

        while offset + 2 < payload.count {
            let size = Int(UInt16(payload[offset]) << 8 | UInt16(payload[offset + 1]))
            offset += 2

            guard offset + size <= payload.count else { break }

            let nalData = payload[offset..<offset + size]
            if nalData.count > 0 {
                let nalHeader = nalData[0]
                let nalType = NALUnitType(rawValue: nalHeader & 0x1F) ?? .unspecified
                nalUnits.append(NALUnit(type: nalType, data: Data(nalData)))
            }

            offset += size
        }

        return nalUnits.isEmpty ? nil : nalUnits
    }

    private func parseFUA(_ payload: Data) -> [NALUnit]? {
        guard payload.count > 2 else { return nil }

        let fuIndicator = payload[0]
        let fuHeader = payload[1]

        let start = (fuHeader & 0x80) != 0
        let end = (fuHeader & 0x40) != 0
        let nalType = NALUnitType(rawValue: fuHeader & 0x1F) ?? .unspecified

        let fragmentData = payload[2...]

        if start {
            fuaStarted = true
            let reconstructedHeader = (fuIndicator & 0xE0) | (fuHeader & 0x1F)
            fuaBuffer = Data([reconstructedHeader]) + fragmentData
            return nil
        }

        if fuaStarted {
            if var buffer = fuaBuffer {
                buffer.append(fragmentData)
                fuaBuffer = buffer

                if end {
                    fuaStarted = false
                    let completeNAL = buffer
                    fuaBuffer = nil
                    return [NALUnit(type: nalType, data: completeNAL)]
                }
            }
        }

        return nil
    }

    func reset() {
        fuaBuffer = nil
        fuaStarted = false
    }

    static func extractSPSPPS(from spropParameterSets: String) -> (sps: Data?, pps: Data?) {
        let components = spropParameterSets.split(separator: ",")
        guard components.count >= 2 else { return (nil, nil) }

        let spsBase64 = String(components[0]).trimmingCharacters(in: .whitespaces)
        let ppsBase64 = String(components[1]).trimmingCharacters(in: .whitespaces)

        let sps = Data(base64Encoded: spsBase64)
        let pps = Data(base64Encoded: ppsBase64)

        return (sps, pps)
    }
}
