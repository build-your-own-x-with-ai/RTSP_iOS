import Foundation

struct SDPInfo {
    let sessionName: String
    let contentBase: String
    let mediaDescriptions: [MediaDescription]
}

struct MediaDescription {
    let mediaType: String
    let port: Int
    let transportProtocol: String
    let format: Int
    let rtpmap: String
    let fmtp: [String: String]
    let controlURL: String

    var spropParameterSets: String? {
        return fmtp["sprop-parameter-sets"]
    }

    var profileLevelId: String? {
        return fmtp["profile-level-id"]
    }
}

extension SDPInfo {
    static func parse(from sdpString: String) -> SDPInfo? {
        var sessionName = ""
        var contentBase = ""
        var mediaDescriptions: [MediaDescription] = []
        var currentMedia: MediaDescription?

        let lines = sdpString.components(separatedBy: .newlines)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.count > 2, trimmed.contains("=") else { continue }

            let parts = trimmed.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }

            let type = String(parts[0])
            let value = String(parts[1])

            switch type {
            case "s":
                sessionName = value
            case "a":
                if value.hasPrefix("control:") {
                    let control = String(value.dropFirst("control:".count))
                    if control == "*" {
                        continue
                    } else if var media = currentMedia {
                        media = MediaDescription(
                            mediaType: media.mediaType,
                            port: media.port,
                            transportProtocol: media.transportProtocol,
                            format: media.format,
                            rtpmap: media.rtpmap,
                            fmtp: media.fmtp,
                            controlURL: control
                        )
                        currentMedia = media
                    }
                } else if value.hasPrefix("rtpmap:") {
                    let rtpmapValue = String(value.dropFirst("rtpmap:".count))
                    if var media = currentMedia {
                        media = MediaDescription(
                            mediaType: media.mediaType,
                            port: media.port,
                            transportProtocol: media.transportProtocol,
                            format: media.format,
                            rtpmap: rtpmapValue,
                            fmtp: media.fmtp,
                            controlURL: media.controlURL
                        )
                        currentMedia = media
                    }
                } else if value.hasPrefix("fmtp:") {
                    let fmtpValue = String(value.dropFirst("fmtp:".count))
                    let components = fmtpValue.split(separator: " ", maxSplits: 1)
                    if components.count == 2 {
                        let params = String(components[1])
                        var fmtpDict: [String: String] = [:]
                        for param in params.split(separator: ";") {
                            let kv = param.split(separator: "=", maxSplits: 1)
                            if kv.count == 2 {
                                fmtpDict[String(kv[0]).trimmingCharacters(in: .whitespaces)] = String(kv[1]).trimmingCharacters(in: .whitespaces)
                            }
                        }
                        if var media = currentMedia {
                            media = MediaDescription(
                                mediaType: media.mediaType,
                                port: media.port,
                                transportProtocol: media.transportProtocol,
                                format: media.format,
                                rtpmap: media.rtpmap,
                                fmtp: fmtpDict,
                                controlURL: media.controlURL
                            )
                            currentMedia = media
                        }
                    }
                }
            case "m":
                if let media = currentMedia {
                    mediaDescriptions.append(media)
                }

                let components = value.split(separator: " ")
                if components.count >= 4 {
                    let mediaType = String(components[0])
                    let port = Int(components[1]) ?? 0
                    let proto = String(components[2])
                    let format = Int(components[3]) ?? 0

                    currentMedia = MediaDescription(
                        mediaType: mediaType,
                        port: port,
                        transportProtocol: proto,
                        format: format,
                        rtpmap: "",
                        fmtp: [:],
                        controlURL: ""
                    )
                }
            default:
                break
            }
        }

        if let media = currentMedia {
            mediaDescriptions.append(media)
        }

        for line in lines {
            if line.hasPrefix("Content-Base:") {
                contentBase = line.replacingOccurrences(of: "Content-Base:", with: "").trimmingCharacters(in: .whitespaces)
                break
            }
        }

        return SDPInfo(sessionName: sessionName, contentBase: contentBase, mediaDescriptions: mediaDescriptions)
    }
}
