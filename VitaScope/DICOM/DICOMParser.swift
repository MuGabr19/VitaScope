import Foundation

/// One DICOM image (a single slice) with the attributes needed to build a volume.
struct DICOMSlice {
    var rows = 0
    var columns = 0
    var bitsAllocated = 16
    var pixelRepresentation = 0
    var samplesPerPixel = 1
    var rescaleSlope = 1.0
    var rescaleIntercept = 0.0
    /// Distance between adjacent rows / columns in mm (PixelSpacing = row\column).
    var rowSpacing = 1.0
    var columnSpacing = 1.0
    var position: SIMD3<Double>?
    /// Row direction cosines followed by column direction cosines.
    var orientation: [Double] = [1, 0, 0, 0, 1, 0]
    var sliceThickness: Double?
    var instanceNumber = 0
    var modality = ""
    var seriesUID = ""
    var seriesDescription = ""
    var bodyPart = ""
    var windowCenter: Double?
    var windowWidth: Double?
    var pixelBytes: [UInt8] = []

    var hasPixels: Bool { !pixelBytes.isEmpty }

    /// Pixel values after the modality rescale (Hounsfield units for CT), row-major.
    func values() -> [Float] {
        let count = rows * columns
        var out = [Float](repeating: 0, count: count)
        let slope = Float(rescaleSlope), intercept = Float(rescaleIntercept)
        if bitsAllocated == 16 {
            guard pixelBytes.count >= count * 2 else { return out }
            pixelBytes.withUnsafeBufferPointer { b in
                for i in 0..<count {
                    let raw = UInt16(b[2 * i]) | (UInt16(b[2 * i + 1]) << 8)
                    let v: Float = pixelRepresentation == 1 ? Float(Int16(bitPattern: raw)) : Float(raw)
                    out[i] = v * slope + intercept
                }
            }
        } else if bitsAllocated == 8 {
            guard pixelBytes.count >= count else { return out }
            for i in 0..<count { out[i] = Float(pixelBytes[i]) * slope + intercept }
        }
        return out
    }
}

enum DICOMError: LocalizedError {
    case notDICOM
    case unsupportedTransferSyntax(String)
    case truncated
    case unsupportedPixelFormat
    case noImages

    var errorDescription: String? {
        switch self {
        case .notDICOM: return "Not a DICOM file."
        case .unsupportedTransferSyntax(let name):
            return "Compressed DICOM (\(name)) is not supported yet. Export the study as uncompressed DICOM, or use the TotalSegmentator script on a computer."
        case .truncated: return "The DICOM file is truncated."
        case .unsupportedPixelFormat: return "Unsupported pixel format (only 8/16-bit greyscale is supported)."
        case .noImages: return "No usable greyscale DICOM images were found."
        }
    }
}

/// Minimal, dependency-free DICOM Part 10 reader for uncompressed little-endian images
/// (implicit and explicit VR), which covers most CT/MR exports.
enum DICOMParser {
    static func parse(url: URL, includePixels: Bool = true) throws -> DICOMSlice {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try parse(bytes: [UInt8](data), includePixels: includePixels)
    }

    static func parse(bytes: [UInt8], includePixels: Bool = true) throws -> DICOMSlice {
        var r = Reader(bytes: bytes)
        var slice = DICOMSlice()

        let hasPreamble = bytes.count > 132 && bytes[128] == 0x44 && bytes[129] == 0x49 && bytes[130] == 0x43 && bytes[131] == 0x4D
        r.offset = hasPreamble ? 132 : 0

        // File meta information (group 0002) is always explicit VR little endian.
        var transferSyntax = ""
        var sawMeta = false
        while r.remaining >= 8, r.peekUInt16() == 0x0002 {
            let el = try r.readElement(explicit: true)
            sawMeta = true
            if el.tag == 0x0002_0010 { transferSyntax = text(el.value) }
        }

        var explicit: Bool
        if sawMeta {
            switch transferSyntax {
            case "1.2.840.10008.1.2": explicit = false
            case "1.2.840.10008.1.2.1", "": explicit = true
            default: throw DICOMError.unsupportedTransferSyntax(syntaxName(transferSyntax))
            }
        } else {
            // No meta header: sniff for a VR after the first tag.
            guard r.remaining >= 8 else { throw DICOMError.notDICOM }
            let a = bytes[r.offset + 4], b = bytes[r.offset + 5]
            explicit = (65...90).contains(a) && (65...90).contains(b)
            if !hasPreamble && r.peekUInt16() != 0x0008 && r.peekUInt16() != 0x0002 { throw DICOMError.notDICOM }
        }

        while r.remaining >= 8 {
            let el = try r.readElement(explicit: explicit)
            switch el.tag {
            case 0x0008_0060: slice.modality = text(el.value)
            case 0x0008_103E: slice.seriesDescription = text(el.value)
            case 0x0018_0015: slice.bodyPart = text(el.value)
            case 0x0018_0050: slice.sliceThickness = numbers(el.value).first
            case 0x0020_000E: slice.seriesUID = text(el.value)
            case 0x0020_0013: slice.instanceNumber = Int(numbers(el.value).first ?? 0)
            case 0x0020_0032:
                let v = numbers(el.value)
                if v.count >= 3 { slice.position = SIMD3(v[0], v[1], v[2]) }
            case 0x0020_0037:
                let v = numbers(el.value)
                if v.count >= 6 { slice.orientation = Array(v.prefix(6)) }
            case 0x0028_0002: slice.samplesPerPixel = Int(uint16(el.value))
            case 0x0028_0010: slice.rows = Int(uint16(el.value))
            case 0x0028_0011: slice.columns = Int(uint16(el.value))
            case 0x0028_0030:
                let v = numbers(el.value)
                if v.count >= 2 { slice.rowSpacing = v[0]; slice.columnSpacing = v[1] }
            case 0x0028_0100: slice.bitsAllocated = Int(uint16(el.value))
            case 0x0028_0103: slice.pixelRepresentation = Int(uint16(el.value))
            case 0x0028_1050: slice.windowCenter = numbers(el.value).first
            case 0x0028_1051: slice.windowWidth = numbers(el.value).first
            case 0x0028_1052: slice.rescaleIntercept = numbers(el.value).first ?? 0
            case 0x0028_1053: slice.rescaleSlope = numbers(el.value).first ?? 1
            case 0x7FE0_0010:
                if includePixels { slice.pixelBytes = el.value }
                return slice
            default: break
            }
        }
        return slice
    }

    // MARK: Value decoding

    static func text(_ v: [UInt8]) -> String {
        String(decoding: v, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: " \0"))
    }

    static func numbers(_ v: [UInt8]) -> [Double] {
        text(v).split(separator: "\\").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
    }

    static func uint16(_ v: [UInt8]) -> UInt16 {
        v.count >= 2 ? UInt16(v[0]) | (UInt16(v[1]) << 8) : 0
    }

    static func syntaxName(_ uid: String) -> String {
        switch uid {
        case "1.2.840.10008.1.2.2": return "explicit VR big endian"
        case "1.2.840.10008.1.2.1.99": return "deflate"
        case "1.2.840.10008.1.2.5": return "RLE"
        case let s where s.hasPrefix("1.2.840.10008.1.2.4.9"): return "JPEG 2000"
        case let s where s.hasPrefix("1.2.840.10008.1.2.4.8"): return "JPEG-LS"
        case let s where s.hasPrefix("1.2.840.10008.1.2.4"): return "JPEG"
        default: return uid
        }
    }
}

private struct Element {
    let tag: UInt32
    let value: [UInt8]
}

private struct Reader {
    let bytes: [UInt8]
    var offset = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    var remaining: Int { bytes.count - offset }

    static let longVRs: Set<String> = ["OB", "OD", "OF", "OL", "OV", "OW", "SQ", "SV", "UC", "UN", "UR", "UT", "UV"]

    func peekUInt16() -> UInt16 {
        guard remaining >= 2 else { return 0 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    mutating func readUInt16() throws -> UInt16 {
        guard remaining >= 2 else { throw DICOMError.truncated }
        let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        offset += 2
        return v
    }

    mutating func readUInt32() throws -> UInt32 {
        guard remaining >= 4 else { throw DICOMError.truncated }
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(bytes[offset + i]) << (8 * UInt32(i)) }
        offset += 4
        return v
    }

    mutating func readElement(explicit: Bool) throws -> Element {
        let group = try readUInt16()
        let element = try readUInt16()
        let tag = (UInt32(group) << 16) | UInt32(element)

        // Item / delimitation tags never carry a VR.
        if group == 0xFFFE {
            let length = try readUInt32()
            if length != 0xFFFF_FFFF { try skip(Int(length)) }
            return Element(tag: tag, value: [])
        }

        let length: UInt32
        if explicit {
            guard remaining >= 2 else { throw DICOMError.truncated }
            let vr = String(bytes: bytes[offset..<offset + 2], encoding: .ascii) ?? ""
            offset += 2
            if Reader.longVRs.contains(vr) {
                try skip(2)
                length = try readUInt32()
            } else {
                length = UInt32(try readUInt16())
            }
        } else {
            length = try readUInt32()
        }

        if length == 0xFFFF_FFFF {
            if tag == 0x7FE0_0010 { throw DICOMError.unsupportedTransferSyntax("encapsulated / compressed pixel data") }
            try skipUndefinedSequence(explicit: explicit)
            return Element(tag: tag, value: [])
        }
        let n = Int(length)
        guard remaining >= n else { throw DICOMError.truncated }
        let value = Array(bytes[offset..<offset + n])
        offset += n
        return Element(tag: tag, value: value)
    }

    mutating func skip(_ n: Int) throws {
        guard remaining >= n else { throw DICOMError.truncated }
        offset += n
    }

    /// Skips a sequence of undefined length, including nested sequences and items.
    mutating func skipUndefinedSequence(explicit: Bool) throws {
        while remaining >= 8 {
            let group = try readUInt16()
            let element = try readUInt16()
            let length = try readUInt32()
            guard group == 0xFFFE else { throw DICOMError.truncated }
            if element == 0xE0DD { return }               // sequence delimitation
            if element == 0xE000 {                        // item
                if length != 0xFFFF_FFFF {
                    try skip(Int(length))
                } else {
                    // Item of undefined length: read elements until the item delimitation.
                    while remaining >= 8 {
                        if peekUInt16() == 0xFFFE && bytes[offset + 2] == 0x0D && bytes[offset + 3] == 0xE0 {
                            offset += 8
                            break
                        }
                        _ = try readElement(explicit: explicit)
                    }
                }
            }
        }
    }
}
