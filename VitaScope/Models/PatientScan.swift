import Foundation

/// Imaging attached to the patient: either surfaces reconstructed on device from DICOM,
/// or a segmented anatomy package (USDZ) produced by Tools/segment_scan.py.
struct PatientScan {
    var title: String
    var regionHint: String
    var meshes: [ScanMesh] = []
    var packageURL: URL?
    var volume: DICOMVolume?

    var summary: String {
        if packageURL != nil { return "\(title) • segmented organs" }
        if meshes.isEmpty { return "\(title) • slices only" }
        return "\(title) • " + meshes.map(\.name).joined(separator: ", ")
    }
}
