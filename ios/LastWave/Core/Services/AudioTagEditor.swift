import Foundation

/// Pure-Swift binary parser and atomic writer for ID3v2.3/v2.4 (MP3/AIFF) and FLAC metadata blocks.
public struct AudioTagEditor: AudioTagEditorProtocol, Sendable {
    public init() {}

    public func readTags(from fileURL: URL) throws -> LocalAudioTag {
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        if data.starts(with: Data("fLaC".utf8)) {
            return try readFLACTags(from: data)
        }
        if data.count >= 10, data[0] == 0x49, data[1] == 0x44, data[2] == 0x33 {
            return try readID3v2Tags(from: data)
        }
        throw LastWaveError.unsupportedFormat("Expected FLAC or ID3v2 audio container")
    }

    public func writeTags(_ tags: LocalAudioTag, to fileURL: URL) throws {
        let data = try Data(contentsOf: fileURL)
        let updated: Data
        if data.starts(with: Data("fLaC".utf8)) {
            updated = try writeFLACTags(tags, into: data)
        } else if data.count >= 10, data[0] == 0x49, data[1] == 0x44, data[2] == 0x33 {
            updated = writeID3v2Tags(tags, into: data)
        } else if fileURL.pathExtension.lowercased() == "mp3" {
            updated = buildID3v24Header(for: tags) + data
        } else {
            throw LastWaveError.unsupportedFormat("Tag writing supports FLAC and ID3v2 MP3 files")
        }
        try updated.write(to: fileURL, options: .atomic)
    }

    // MARK: - ID3v2.3 / ID3v2.4

    private func readID3v2Tags(from data: Data) throws -> LocalAudioTag {
        let majorVersion = data[3]
        guard majorVersion == 3 || majorVersion == 4 else {
            throw LastWaveError.unsupportedFormat("Unsupported ID3v2.\(majorVersion)")
        }
        let flags = data[5]
        let tagSize = readSynchsafeUInt32(data, offset: 6)
        let end = min(data.count, 10 + Int(tagSize))
        var cursor = 10

        if (flags & 0x40) != 0, cursor + 4 <= end {
            let extSize = majorVersion == 4
                ? Int(readSynchsafeUInt32(data, offset: cursor))
                : Int(readBigEndianUInt32(data, offset: cursor))
            cursor += max(extSize, 4)
        }

        var tag = LocalAudioTag()
        while cursor + 10 <= end {
            let idBytes = data[cursor..<(cursor + 4)]
            if idBytes.allSatisfy({ $0 == 0 }) { break }
            guard let frameID = String(bytes: idBytes, encoding: .ascii) else { break }
            let frameSize = majorVersion == 4
                ? Int(readSynchsafeUInt32(data, offset: cursor + 4))
                : Int(readBigEndianUInt32(data, offset: cursor + 4))
            cursor += 10
            guard frameSize >= 0, cursor + frameSize <= end else { break }
            let payload = data[cursor..<(cursor + frameSize)]
            cursor += frameSize

            switch frameID {
            case "TIT2": tag.title = decodeID3Text(payload)
            case "TPE1": tag.artist = decodeID3Text(payload)
            case "TALB": tag.album = nonEmpty(decodeID3Text(payload))
            case "TPE2": tag.albumArtist = nonEmpty(decodeID3Text(payload))
            case "TCON": tag.genre = nonEmpty(decodeID3Text(payload))
            case "TDRC", "TYER":
                let yearStr = decodeID3Text(payload).prefix(4)
                tag.year = Int(yearStr)
            case "TRCK":
                let trackStr = decodeID3Text(payload).split(separator: "/").first.map(String.init) ?? ""
                tag.trackNumber = Int(trackStr)
            case "USLT":
                tag.lyrics = nonEmpty(decodeID3UnsyncedLyrics(payload))
            case "APIC":
                if let (mime, imageData) = decodeID3APIC(payload) {
                    tag.coverArtMimeType = mime
                    tag.coverArtData = imageData
                }
            default:
                break
            }
        }
        return tag
    }

    private func writeID3v2Tags(_ tags: LocalAudioTag, into data: Data) -> Data {
        let oldTagSize = Int(readSynchsafeUInt32(data, offset: 6))
        let audioStart = min(data.count, 10 + oldTagSize)
        return buildID3v24Header(for: tags) + data.suffix(from: audioStart)
    }

    private func buildID3v24Header(for tags: LocalAudioTag) -> Data {
        var frames = Data()
        func appendTextFrame(_ id: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            var body = Data([0x03]) // UTF-8
            body.append(Data(value.utf8))
            frames.append(id3Frame(id: id, payload: body))
        }

        appendTextFrame("TIT2", tags.title)
        appendTextFrame("TPE1", tags.artist)
        appendTextFrame("TALB", tags.album)
        appendTextFrame("TPE2", tags.albumArtist)
        appendTextFrame("TCON", tags.genre)
        if let year = tags.year { appendTextFrame("TDRC", "\(year)") }
        if let track = tags.trackNumber { appendTextFrame("TRCK", "\(track)") }
        if let lyrics = tags.lyrics, !lyrics.isEmpty {
            var body = Data([0x03]) // UTF-8
            body.append(Data("eng".utf8))
            body.append(0x00) // empty description terminator
            body.append(Data(lyrics.utf8))
            frames.append(id3Frame(id: "USLT", payload: body))
        }
        if let cover = tags.coverArtData, !cover.isEmpty {
            let mime = tags.coverArtMimeType ?? "image/jpeg"
            var body = Data([0x03]) // UTF-8
            body.append(Data(mime.utf8))
            body.append(0x00)
            body.append(0x03) // front cover
            body.append(0x00) // empty description
            body.append(cover)
            frames.append(id3Frame(id: "APIC", payload: body))
        }

        var header = Data([0x49, 0x44, 0x33, 0x04, 0x00, 0x00])
        header.append(encodeSynchsafeUInt32(UInt32(frames.count)))
        header.append(frames)
        return header
    }

    private func id3Frame(id: String, payload: Data) -> Data {
        var frame = Data(id.prefix(4).utf8)
        frame.append(encodeSynchsafeUInt32(UInt32(payload.count)))
        frame.append(contentsOf: [0x00, 0x00])
        frame.append(payload)
        return frame
    }

    private func decodeID3Text(_ payload: Data.SubSequence) -> String {
        guard let encodingByte = payload.first else { return "" }
        let content = Data(payload.dropFirst())
        let decoded: String
        switch encodingByte {
        case 0x00: decoded = String(data: content, encoding: .isoLatin1) ?? ""
        case 0x01: decoded = String(data: content, encoding: .utf16) ?? ""
        case 0x02: decoded = String(data: content, encoding: .utf16BigEndian) ?? ""
        case 0x03: decoded = String(data: content, encoding: .utf8) ?? ""
        default: decoded = String(data: content, encoding: .utf8) ?? ""
        }
        return decoded.trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
    }

    private func decodeID3UnsyncedLyrics(_ payload: Data.SubSequence) -> String {
        guard payload.count > 4 else { return "" }
        let encoding = payload[payload.startIndex]
        let afterLang = payload.index(payload.startIndex, offsetBy: 4)
        let rest = Data(payload[afterLang...])
        let terminatorSize = (encoding == 0x01 || encoding == 0x02) ? 2 : 1
        var textStart = 0
        if terminatorSize == 2 {
            var i = 0
            while i + 1 < rest.count {
                if rest[i] == 0 && rest[i + 1] == 0 {
                    textStart = i + 2
                    break
                }
                i += 2
            }
        } else if let idx = rest.firstIndex(of: 0) {
            textStart = idx + 1
        }
        let body = rest.subdata(in: min(textStart, rest.count)..<rest.count)
        switch encoding {
        case 0x00: return String(data: body, encoding: .isoLatin1) ?? ""
        case 0x01: return String(data: body, encoding: .utf16) ?? ""
        case 0x02: return String(data: body, encoding: .utf16BigEndian) ?? ""
        default: return String(data: body, encoding: .utf8) ?? ""
        }
    }

    private func decodeID3APIC(_ payload: Data.SubSequence) -> (String, Data)? {
        guard payload.count > 4 else { return nil }
        let raw = Data(payload)
        let encoding = raw[0]
        guard let mimeEnd = raw[1...].firstIndex(of: 0) else { return nil }
        let mime = String(data: raw[1..<mimeEnd], encoding: .ascii) ?? "image/jpeg"
        let descStart = mimeEnd + 2 // skip null + picture type
        guard descStart < raw.count else { return nil }
        var imageStart = descStart
        if encoding == 0x01 || encoding == 0x02 {
            var i = descStart
            while i + 1 < raw.count {
                if raw[i] == 0 && raw[i + 1] == 0 {
                    imageStart = i + 2
                    break
                }
                i += 2
            }
        } else if let descEnd = raw[descStart...].firstIndex(of: 0) {
            imageStart = descEnd + 1
        }
        guard imageStart < raw.count else { return nil }
        return (mime, raw.subdata(in: imageStart..<raw.count))
    }

    // MARK: - FLAC Metadata Blocks

    private func readFLACTags(from data: Data) throws -> LocalAudioTag {
        var cursor = 4 // skip "fLaC"
        var tag = LocalAudioTag()
        var isLast = false

        while !isLast && cursor + 4 <= data.count {
            let headerByte = data[cursor]
            isLast = (headerByte & 0x80) != 0
            let blockType = headerByte & 0x7F
            let blockLength = Int(readBigEndianUInt24(data, offset: cursor + 1))
            cursor += 4
            guard cursor + blockLength <= data.count else { break }
            let blockData = data.subdata(in: cursor..<(cursor + blockLength))
            cursor += blockLength

            switch blockType {
            case 0: // STREAMINFO
                if blockData.count >= 18 {
                    let b10 = UInt32(blockData[10])
                    let b11 = UInt32(blockData[11])
                    let b12 = UInt32(blockData[12])
                    let b13 = UInt32(blockData[13])
                    let sampleRate = (b10 << 12) | (b11 << 4) | (b12 >> 4)
                    let bpsMinusOne = ((b12 & 0x01) << 4) | (b13 >> 4)
                    tag.sampleRateHz = Double(sampleRate)
                    tag.bitDepth = Int(bpsMinusOne) + 1
                }
            case 4: // VORBIS_COMMENT
                parseVorbisComments(blockData, into: &tag)
            case 6: // PICTURE
                if let (mime, imageData) = parseFLACPicture(blockData) {
                    tag.coverArtMimeType = mime
                    tag.coverArtData = imageData
                }
            default:
                break
            }
        }
        return tag
    }

    private func writeFLACTags(_ tags: LocalAudioTag, into data: Data) throws -> Data {
        var cursor = 4
        var preservedBlocks: [(type: UInt8, payload: Data)] = []
        var isLast = false

        while !isLast && cursor + 4 <= data.count {
            let headerByte = data[cursor]
            isLast = (headerByte & 0x80) != 0
            let blockType = headerByte & 0x7F
            let blockLength = Int(readBigEndianUInt24(data, offset: cursor + 1))
            cursor += 4
            guard cursor + blockLength <= data.count else {
                throw LastWaveError.unsupportedFormat("Corrupted FLAC metadata block")
            }
            let payload = data.subdata(in: cursor..<(cursor + blockLength))
            cursor += blockLength
            if blockType != 4 && blockType != 6 && blockType != 1 {
                preservedBlocks.append((blockType, payload))
            }
        }

        let audioFrames = data.subdata(in: cursor..<data.count)
        preservedBlocks.append((4, buildVorbisCommentBlock(for: tags)))
        if let cover = tags.coverArtData, !cover.isEmpty {
            preservedBlocks.append((6, buildFLACPictureBlock(data: cover, mimeType: tags.coverArtMimeType ?? "image/jpeg")))
        }

        var output = Data("fLaC".utf8)
        for (idx, block) in preservedBlocks.enumerated() {
            let lastFlag: UInt8 = (idx == preservedBlocks.count - 1) ? 0x80 : 0x00
            output.append(lastFlag | (block.type & 0x7F))
            output.append(encodeBigEndianUInt24(UInt32(block.payload.count)))
            output.append(block.payload)
        }
        output.append(audioFrames)
        return output
    }

    private func parseVorbisComments(_ block: Data, into tag: inout LocalAudioTag) {
        var offset = 0
        guard block.count >= 4 else { return }
        let vendorLen = Int(readLittleEndianUInt32(block, offset: offset))
        offset += 4 + vendorLen
        guard offset + 4 <= block.count else { return }
        let count = Int(readLittleEndianUInt32(block, offset: offset))
        offset += 4

        for _ in 0..<count {
            guard offset + 4 <= block.count else { break }
            let len = Int(readLittleEndianUInt32(block, offset: offset))
            offset += 4
            guard offset + len <= block.count else { break }
            let comment = String(data: block.subdata(in: offset..<(offset + len)), encoding: .utf8) ?? ""
            offset += len
            guard let eq = comment.firstIndex(of: "=") else { continue }
            let key = comment[..<eq].uppercased()
            let value = String(comment[comment.index(after: eq)...])
            switch key {
            case "TITLE": tag.title = value
            case "ARTIST": tag.artist = value
            case "ALBUM": tag.album = nonEmpty(value)
            case "ALBUMARTIST": tag.albumArtist = nonEmpty(value)
            case "GENRE": tag.genre = nonEmpty(value)
            case "DATE", "YEAR": tag.year = Int(value.prefix(4))
            case "TRACKNUMBER": tag.trackNumber = Int(value.split(separator: "/").first.map(String.init) ?? "")
            case "LYRICS", "UNSYNCEDLYRICS": tag.lyrics = nonEmpty(value)
            default: break
            }
        }
    }

    private func buildVorbisCommentBlock(for tags: LocalAudioTag) -> Data {
        var comments: [String] = []
        if !tags.title.isEmpty { comments.append("TITLE=\(tags.title)") }
        if !tags.artist.isEmpty { comments.append("ARTIST=\(tags.artist)") }
        if let v = tags.album, !v.isEmpty { comments.append("ALBUM=\(v)") }
        if let v = tags.albumArtist, !v.isEmpty { comments.append("ALBUMARTIST=\(v)") }
        if let v = tags.genre, !v.isEmpty { comments.append("GENRE=\(v)") }
        if let v = tags.year { comments.append("DATE=\(v)") }
        if let v = tags.trackNumber { comments.append("TRACKNUMBER=\(v)") }
        if let v = tags.lyrics, !v.isEmpty { comments.append("LYRICS=\(v)") }

        var block = Data()
        let vendor = Data("LastWave-iOS".utf8)
        block.append(encodeLittleEndianUInt32(UInt32(vendor.count)))
        block.append(vendor)
        block.append(encodeLittleEndianUInt32(UInt32(comments.count)))
        for comment in comments {
            let bytes = Data(comment.utf8)
            block.append(encodeLittleEndianUInt32(UInt32(bytes.count)))
            block.append(bytes)
        }
        return block
    }

    private func parseFLACPicture(_ block: Data) -> (String, Data)? {
        var offset = 4 // skip picture type
        guard offset + 4 <= block.count else { return nil }
        let mimeLen = Int(readBigEndianUInt32(block, offset: offset))
        offset += 4
        guard offset + mimeLen + 4 <= block.count else { return nil }
        let mime = String(data: block.subdata(in: offset..<(offset + mimeLen)), encoding: .ascii) ?? "image/jpeg"
        offset += mimeLen
        let descLen = Int(readBigEndianUInt32(block, offset: offset))
        offset += 4 + descLen + 16 // width, height, depth, colors
        guard offset + 4 <= block.count else { return nil }
        let dataLen = Int(readBigEndianUInt32(block, offset: offset))
        offset += 4
        guard offset + dataLen <= block.count else { return nil }
        return (mime, block.subdata(in: offset..<(offset + dataLen)))
    }

    private func buildFLACPictureBlock(data: Data, mimeType: String) -> Data {
        var block = Data()
        let mimeBytes = Data(mimeType.utf8)
        block.append(encodeBigEndianUInt32(3)) // front cover
        block.append(encodeBigEndianUInt32(UInt32(mimeBytes.count)))
        block.append(mimeBytes)
        block.append(encodeBigEndianUInt32(0)) // description len
        block.append(encodeBigEndianUInt32(0)) // width
        block.append(encodeBigEndianUInt32(0)) // height
        block.append(encodeBigEndianUInt32(24)) // color depth
        block.append(encodeBigEndianUInt32(0)) // indexed colors
        block.append(encodeBigEndianUInt32(UInt32(data.count)))
        block.append(data)
        return block
    }

    // MARK: - Integer Helpers

    private func nonEmpty(_ value: String) -> String? { value.isEmpty ? nil : value }

    private func readSynchsafeUInt32(_ data: Data, offset: Int) -> UInt32 {
        (UInt32(data[offset] & 0x7F) << 21)
            | (UInt32(data[offset + 1] & 0x7F) << 14)
            | (UInt32(data[offset + 2] & 0x7F) << 7)
            | UInt32(data[offset + 3] & 0x7F)
    }

    private func encodeSynchsafeUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 21) & 0x7F),
            UInt8((value >> 14) & 0x7F),
            UInt8((value >> 7) & 0x7F),
            UInt8(value & 0x7F)
        ])
    }

    private func readBigEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }

    private func encodeBigEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ])
    }

    private func readBigEndianUInt24(_ data: Data, offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 16)
            | (UInt32(data[offset + 1]) << 8)
            | UInt32(data[offset + 2])
    }

    private func encodeBigEndianUInt24(_ value: UInt32) -> Data {
        Data([
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF)
        ])
    }

    private func readLittleEndianUInt32(_ data: Data, offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private func encodeLittleEndianUInt32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF)
        ])
    }
}
