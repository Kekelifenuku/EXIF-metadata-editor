import SwiftUI
import ImageIO
import CoreGraphics
import Photos
import PhotosUI
import CoreLocation
import MapKit
import UniformTypeIdentifiers
import Combine

// MARK: - Design System

extension Color {
    static let brand       = Color(red: 1.0,  green: 0.6,  blue: 0.0)
    static let brandDark   = Color(red: 0.85, green: 0.45, blue: 0.0)
    static let surface     = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let surface2    = Color(red: 0.16, green: 0.16, blue: 0.18)
    static let surface3    = Color(red: 0.22, green: 0.22, blue: 0.24)
    static let textPrimary = Color.white
    static let textSec     = Color(white: 0.6)
    static let textTert    = Color(white: 0.38)
    static let danger      = Color(red: 1.0, green: 0.27, blue: 0.27)
}

// MARK: - Model

struct EXIFData: Equatable, Codable {
    var make: String = ""
    var model: String = ""
    var software: String = ""
    var copyright: String = ""
    var artist: String = ""
    var userComment: String = ""
    var dateTimeOriginal: String = ""
    var dateTimeDigitized: String = ""
    var fNumber: String = ""
    var exposureTime: String = ""
    var isoSpeed: String = ""
    var focalLength: String = ""
    var flash: String = ""
    var whiteBalance: String = ""
    var exposureProgram: String = ""
    var meteringMode: String = ""
    var gpsLatitude: String = ""
    var gpsLongitude: String = ""
    var gpsAltitude: String = ""
    var gpsLatitudeRef: String = "N"
    var gpsLongitudeRef: String = "E"
    var gpsAltitudeRef: Int = 0
    var orientation: Int = 1
    var pixelXDimension: String = ""
    var pixelYDimension: String = ""
    var colorSpace: String = ""
    var xResolution: String = ""
    var yResolution: String = ""
    var fileSize: String = ""
    var lensModel: String = ""
    var title: String = ""
    var keywords: String = ""
    var description: String = ""

    func validate() -> [ValidationError] {
        var errors: [ValidationError] = []
        if let lat = Double(gpsLatitude), !gpsLatitude.isEmpty {
            if lat < -90 || lat > 90 { errors.append(.invalidLatitude) }
        }
        if let lon = Double(gpsLongitude), !gpsLongitude.isEmpty {
            if lon < -180 || lon > 180 { errors.append(.invalidLongitude) }
        }
        if !exposureTime.isEmpty && EXIFEngine.parseExposureTime(exposureTime) == nil {
            errors.append(.invalidExposureTime)
        }
        return errors
    }
}

enum ValidationError: String {
    case invalidLatitude    = "Latitude must be between -90 and 90"
    case invalidLongitude   = "Longitude must be between -180 and 180"
    case invalidExposureTime = "Exposure time should be like '1/250' or '0.5'"
}

// MARK: - EXIF Engine

final class EXIFEngine {

    enum ExportFormat: String, CaseIterable {
        case jpeg = "JPEG"
        case png  = "PNG"
        case tiff = "TIFF"

        var uti: CFString {
            switch self {
            case .jpeg: return "public.jpeg" as CFString
            case .png:  return "public.png"  as CFString
            case .tiff: return "public.tiff" as CFString
            }
        }
    }

    static func readMetadata(from data: Data) -> (exif: EXIFData, raw: [String: Any]) {
        var exif = EXIFData()
        var rawDict: [String: Any] = [:]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props  = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return (exif, rawDict) }
        rawDict = props
        exif.fileSize = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)

        if let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            exif.make        = tiff[kCGImagePropertyTIFFMake     as String] as? String ?? ""
            exif.model       = tiff[kCGImagePropertyTIFFModel    as String] as? String ?? ""
            exif.software    = tiff[kCGImagePropertyTIFFSoftware as String] as? String ?? ""
            exif.copyright   = tiff[kCGImagePropertyTIFFCopyright as String] as? String ?? ""
            exif.artist      = tiff[kCGImagePropertyTIFFArtist   as String] as? String ?? ""
            exif.xResolution = "\(tiff[kCGImagePropertyTIFFXResolution as String] ?? "")"
            exif.yResolution = "\(tiff[kCGImagePropertyTIFFYResolution as String] ?? "")"
            if let ori = tiff[kCGImagePropertyTIFFOrientation as String] as? Int { exif.orientation = ori }
        }
        if let ed = props[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            exif.dateTimeOriginal  = ed[kCGImagePropertyExifDateTimeOriginal  as String] as? String ?? ""
            exif.dateTimeDigitized = ed[kCGImagePropertyExifDateTimeDigitized as String] as? String ?? ""
            exif.userComment       = ed[kCGImagePropertyExifUserComment       as String] as? String ?? ""
            exif.focalLength       = "\(ed[kCGImagePropertyExifFocalLength    as String] ?? "")"
            exif.fNumber           = "\(ed[kCGImagePropertyExifFNumber        as String] ?? "")"
            exif.exposureTime      = exposureTimeString(ed[kCGImagePropertyExifExposureTime as String])
            exif.flash             = "\(ed[kCGImagePropertyExifFlash          as String] ?? "")"
            exif.whiteBalance      = "\(ed[kCGImagePropertyExifWhiteBalance   as String] ?? "")"
            exif.exposureProgram   = "\(ed[kCGImagePropertyExifExposureProgram as String] ?? "")"
            exif.meteringMode      = "\(ed[kCGImagePropertyExifMeteringMode   as String] ?? "")"
            exif.pixelXDimension   = "\(ed[kCGImagePropertyExifPixelXDimension as String] ?? "")"
            exif.pixelYDimension   = "\(ed[kCGImagePropertyExifPixelYDimension as String] ?? "")"
            exif.colorSpace        = "\(ed[kCGImagePropertyExifColorSpace     as String] ?? "")"
            exif.lensModel         = ed["LensModel"] as? String ?? ""
            if let arr = ed[kCGImagePropertyExifISOSpeedRatings as String] as? [Int], let f = arr.first {
                exif.isoSpeed = "\(f)"
            }
        }
        if let gps = props[kCGImagePropertyGPSDictionary as String] as? [String: Any] {
            exif.gpsLatitude     = gpsDecimalString(gps[kCGImagePropertyGPSLatitude    as String])
            exif.gpsLongitude    = gpsDecimalString(gps[kCGImagePropertyGPSLongitude   as String])
            exif.gpsAltitude     = "\(gps[kCGImagePropertyGPSAltitude as String] ?? "")"
            exif.gpsLatitudeRef  = gps[kCGImagePropertyGPSLatitudeRef  as String] as? String ?? "N"
            exif.gpsLongitudeRef = gps[kCGImagePropertyGPSLongitudeRef as String] as? String ?? "E"
            exif.gpsAltitudeRef  = gps[kCGImagePropertyGPSAltitudeRef  as String] as? Int ?? 0
        }
        if let iptc = props[kCGImagePropertyIPTCDictionary as String] as? [String: Any] {
            exif.title       = iptc[kCGImagePropertyIPTCObjectName      as String] as? String ?? ""
            exif.description = iptc[kCGImagePropertyIPTCCaptionAbstract as String] as? String ?? ""
            if let kw = iptc[kCGImagePropertyIPTCKeywords as String] as? [String] {
                exif.keywords = kw.joined(separator: ", ")
            }
        }
        return (exif, rawDict)
    }

    static func writeMetadata(_ exif: EXIFData, into originalData: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(originalData as CFData, nil) else { return nil }
        guard let rawUTI = CGImageSourceGetType(source) else { return nil }

        let heicTypes: Set<String> = ["public.heic", "public.heif", "public.avci", "com.apple.avci"]
        let uti: CFString = heicTypes.contains(rawUTI as String) ? ("public.jpeg" as CFString) : rawUTI

        let outputData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outputData, uti, 1, nil) else { return nil }

        var props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]

        var tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFMake      as String] = exif.make.isEmpty      ? nil : exif.make
        tiff[kCGImagePropertyTIFFModel     as String] = exif.model.isEmpty     ? nil : exif.model
        tiff[kCGImagePropertyTIFFSoftware  as String] = exif.software.isEmpty  ? nil : exif.software
        tiff[kCGImagePropertyTIFFCopyright as String] = exif.copyright.isEmpty ? nil : exif.copyright
        tiff[kCGImagePropertyTIFFArtist    as String] = exif.artist.isEmpty    ? nil : exif.artist
        tiff[kCGImagePropertyTIFFOrientation as String] = exif.orientation
        if let x = Double(exif.xResolution) { tiff[kCGImagePropertyTIFFXResolution as String] = x }
        if let y = Double(exif.yResolution) { tiff[kCGImagePropertyTIFFYResolution as String] = y }
        props[kCGImagePropertyTIFFDictionary as String] = tiff

        var ed = props[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        if !exif.dateTimeOriginal.isEmpty  { ed[kCGImagePropertyExifDateTimeOriginal  as String] = exif.dateTimeOriginal }
        if !exif.dateTimeDigitized.isEmpty { ed[kCGImagePropertyExifDateTimeDigitized as String] = exif.dateTimeDigitized }
        if !exif.userComment.isEmpty       { ed[kCGImagePropertyExifUserComment       as String] = exif.userComment }
        if let fn  = Double(exif.fNumber)      { ed[kCGImagePropertyExifFNumber        as String] = fn }
        if let fl  = Double(exif.focalLength)  { ed[kCGImagePropertyExifFocalLength    as String] = fl }
        if let iso = Int(exif.isoSpeed)        { ed[kCGImagePropertyExifISOSpeedRatings as String] = [iso] }
        if let et  = parseExposureTime(exif.exposureTime) { ed[kCGImagePropertyExifExposureTime as String] = et }
        if let fl2 = Int(exif.flash)           { ed[kCGImagePropertyExifFlash          as String] = fl2 }
        if let wb  = Int(exif.whiteBalance)    { ed[kCGImagePropertyExifWhiteBalance   as String] = wb }
        if let ep  = Int(exif.exposureProgram) { ed[kCGImagePropertyExifExposureProgram as String] = ep }
        if let mm  = Int(exif.meteringMode)    { ed[kCGImagePropertyExifMeteringMode   as String] = mm }
        props[kCGImagePropertyExifDictionary as String] = ed

        if !exif.gpsLatitude.isEmpty || !exif.gpsLongitude.isEmpty {
            var gps = props[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]
            if let lat = Double(exif.gpsLatitude) {
                gps[kCGImagePropertyGPSLatitude    as String] = abs(lat)
                gps[kCGImagePropertyGPSLatitudeRef as String] = lat >= 0 ? "N" : "S"
            }
            if let lon = Double(exif.gpsLongitude) {
                gps[kCGImagePropertyGPSLongitude    as String] = abs(lon)
                gps[kCGImagePropertyGPSLongitudeRef as String] = lon >= 0 ? "E" : "W"
            }
            if let alt = Double(exif.gpsAltitude) {
                gps[kCGImagePropertyGPSAltitude    as String] = abs(alt)
                gps[kCGImagePropertyGPSAltitudeRef as String] = alt >= 0 ? 0 : 1
            }
            props[kCGImagePropertyGPSDictionary as String] = gps
        } else {
            props[kCGImagePropertyGPSDictionary as String] = nil
        }

        var iptc = props[kCGImagePropertyIPTCDictionary as String] as? [String: Any] ?? [:]
        if !exif.title.isEmpty       { iptc[kCGImagePropertyIPTCObjectName      as String] = exif.title }
        if !exif.description.isEmpty { iptc[kCGImagePropertyIPTCCaptionAbstract as String] = exif.description }
        if !exif.keywords.isEmpty {
            iptc[kCGImagePropertyIPTCKeywords as String] = exif.keywords
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        props[kCGImagePropertyIPTCDictionary as String] = iptc

        CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outputData as Data
    }

    static func exportImage(_ data: Data, format: ExportFormat, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image  = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let outputData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outputData, format.uti, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outputData as Data
    }

    static func saveToPhotos(_ data: Data, completion: @escaping (Bool, Error?) -> Void) {
        func doSave() {
            print("📸 PHPhotoLibrary.performChanges starting...")
            PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: data, options: nil)
            } completionHandler: { success, error in
                print("📸 performChanges done — success: \(success), error: \(String(describing: error))")
                DispatchQueue.main.async { completion(success, error) }
            }
        }

        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        print("📸 saveToPhotos auth status: \(current.rawValue)")

        switch current {
        case .authorized, .limited:
            print("📸 Authorized — saving...")
            doSave()
        case .notDetermined:
            print("📸 Not determined — requesting...")
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                print("📸 Authorization result: \(status.rawValue)")
                if status == .authorized || status == .limited {
                    doSave()
                } else {
                    DispatchQueue.main.async {
                        completion(false, NSError(domain: "EXIFEditor", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Photos permission denied (status \(status.rawValue))"]))
                    }
                }
            }
        case .denied, .restricted:
            print("📸 Denied/restricted")
            DispatchQueue.main.async {
                completion(false, NSError(domain: "EXIFEditor", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Photos access denied. Go to Settings → Privacy & Security → Photos."]))
            }
        @unknown default:
            print("📸 Unknown auth status")
            DispatchQueue.main.async { completion(false, nil) }
        }
    }

    static func exposureTimeString(_ raw: Any?) -> String {
        guard let v = raw as? Double, v > 0 else { return "" }
        if v >= 1 { return String(format: "%.1f", v) }
        return "1/\(Int(round(1.0 / v)))"
    }

    static func parseExposureTime(_ s: String) -> Double? {
        let parts = s.split(separator: "/")
        if parts.count == 2, let n = Double(parts[0]), let d = Double(parts[1]), d != 0 { return n / d }
        return Double(s)
    }

    static func gpsDecimalString(_ raw: Any?) -> String {
        guard let v = raw as? Double else { return "" }
        return String(format: "%.7f", v)
    }
}

// MARK: - ViewModel

enum EXIFTab: String, CaseIterable {
    case camera = "Camera"; case dates = "Dates"; case gps = "GPS"
    case image  = "Image";  case meta  = "Meta";  case raw = "Raw"

    var icon: String {
        switch self {
        case .camera: return "camera.fill";   case .dates: return "calendar"
        case .gps:    return "location.fill"; case .image: return "photo.fill"
        case .meta:   return "tag.fill";      case .raw:   return "doc.text.fill"
        }
    }
}

struct MetadataTemplate: Identifiable, Codable {
    var id = UUID()
    let name: String
    let exifData: EXIFData
}

struct ShareableImage {
    let data: Data
    let format: EXIFEngine.ExportFormat
}

@MainActor
final class EXIFViewModel: ObservableObject {
    @Published var selectedItem: PhotosPickerItem?
    @Published var imageData: Data?
    @Published var uiImage: UIImage?
    @Published var exifData = EXIFData()
    @Published var originalExifData = EXIFData()
    @Published var rawMetadata: [String: Any] = [:]
    @Published var isLoading = false
    @Published var isProcessing = false
    @Published var isSaving = false
    @Published var showSaveAlert = false
    @Published var alertMessage = ""
    @Published var alertIsSuccess = false
    @Published var hasChanges = false
    @Published var selectedTab: EXIFTab = .camera
    @Published var rawSearchQuery = ""
    @Published var shareData: Data?
    @Published var showShareSheet = false
    @Published var showExportSheet = false
    @Published var showDatePicker = false
    @Published var datePickerTarget: DatePickerTarget = .original
    @Published var showConfirmStripGPS = false
    @Published var showValidationErrors = false
    @Published var validationErrors: [ValidationError] = []
    @Published var showTemplateSheet = false
    @Published var templates: [MetadataTemplate] = []
    @Published var selectedExportFormat: EXIFEngine.ExportFormat = .jpeg

    private var history: [EXIFData] = []
    private var currentHistoryIndex = -1

    enum DatePickerTarget { case original, digitized }

    init() { loadTemplates() }

    // MARK: History

    func saveToHistory() {
        if currentHistoryIndex < history.count - 1 {
            history = Array(history.prefix(currentHistoryIndex + 1))
        }
        history.append(exifData)
        if history.count > 50 { history.removeFirst(); currentHistoryIndex = history.count - 1 }
        else { currentHistoryIndex += 1 }
    }

    func undo() {
        guard currentHistoryIndex > 0 else { return }
        currentHistoryIndex -= 1
        exifData = history[currentHistoryIndex]
        hasChanges = exifData != originalExifData
    }

    func redo() {
        guard currentHistoryIndex < history.count - 1 else { return }
        currentHistoryIndex += 1
        exifData = history[currentHistoryIndex]
        hasChanges = exifData != originalExifData
    }

    var canUndo: Bool { currentHistoryIndex > 0 }
    var canRedo: Bool { currentHistoryIndex < history.count - 1 }

    // MARK: Templates

    private func loadTemplates() {
        guard let data = UserDefaults.standard.data(forKey: "metadataTemplates"),
              let decoded = try? JSONDecoder().decode([MetadataTemplate].self, from: data)
        else { return }
        templates = decoded
    }

    private func persistTemplates() {
        if let encoded = try? JSONEncoder().encode(templates) {
            UserDefaults.standard.set(encoded, forKey: "metadataTemplates")
        }
    }

    func saveAsTemplate(name: String) {
        templates.append(MetadataTemplate(name: name, exifData: exifData))
        persistTemplates()
    }

    func applyTemplate(_ template: MetadataTemplate) {
        saveToHistory()
        exifData = template.exifData
        hasChanges = true
    }

    func deleteTemplate(_ template: MetadataTemplate) {
        templates.removeAll { $0.id == template.id }
        persistTemplates()
    }

    // MARK: Load

    func loadSelectedItem() {
        guard let item = selectedItem else { return }
        isLoading = true
        Task {
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    imageData = data
                    uiImage = UIImage(data: data)
                    let (exif, raw) = EXIFEngine.readMetadata(from: data)
                    exifData = exif
                    originalExifData = exif
                    rawMetadata = raw
                    hasChanges = false
                    history = [exif]
                    currentHistoryIndex = 0
                }
            } catch {
                alertMessage = "Failed to load image: \(error.localizedDescription)"
                alertIsSuccess = false
                showSaveAlert = true
            }
            isLoading = false
        }
    }

    // MARK: Save

    func saveImage() {
        guard let data = imageData else {
            print("❌ No image data")
            return
        }

        print("📸 Starting save, data size: \(data.count)")

        validationErrors = exifData.validate()
        if !validationErrors.isEmpty {
            print("⚠️ Validation errors: \(validationErrors)")
            showValidationErrors = true
            return
        }

        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        print("📸 Auth status: \(status.rawValue)")

        if status == .denied || status == .restricted {
            alertMessage = "Photos access denied.\n\nGo to Settings → Privacy & Security → Photos."
            alertIsSuccess = false
            showSaveAlert = true
            return
        }

        isSaving = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        Task {
            print("📸 Writing metadata...")
            guard let modified = EXIFEngine.writeMetadata(exifData, into: data) else {
                print("❌ writeMetadata returned nil")
                await MainActor.run {
                    alertMessage = "Failed to encode metadata. The image format may not support EXIF writing."
                    alertIsSuccess = false
                    showSaveAlert = true
                    isSaving = false
                }
                return
            }

            print("📸 Metadata written OK, modified size: \(modified.count)")

            let heicTypes: Set<String> = ["public.heic", "public.heif"]
            var wasConverted = false
            if let src = CGImageSourceCreateWithData(data as CFData, nil),
               let uti = CGImageSourceGetType(src) as String? {
                wasConverted = heicTypes.contains(uti)
                print("📸 Source UTI: \(uti), wasConverted: \(wasConverted)")
            }

            print("📸 Calling saveToPhotos...")
            EXIFEngine.saveToPhotos(modified) { [weak self] success, error in
                guard let self else { return }
                print("📸 saveToPhotos result — success: \(success), error: \(String(describing: error))")
                Task { @MainActor in
                    self.isSaving = false
                    if success {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        self.alertMessage = wasConverted
                            ? "Saved to Photos ✓\nNote: HEIC was converted to JPEG."
                            : "Saved to Photos ✓"
                        self.alertIsSuccess = true
                        self.hasChanges = false
                        self.originalExifData = self.exifData
                        self.imageData = modified
                        print("✅ Save successful!")
                    } else {
                        UINotificationFeedbackGenerator().notificationOccurred(.error)
                        let msg = error?.localizedDescription ?? "Save failed. Check Photos permissions in Settings."
                        print("❌ Save failed: \(msg)")
                        self.alertMessage = msg
                        self.alertIsSuccess = false
                    }
                    self.showSaveAlert = true
                }
            }
        }
    }

    func prepareShare() {
        guard let data = imageData,
              let modified = EXIFEngine.writeMetadata(exifData, into: data) else { return }
        shareData = modified
        showShareSheet = true
    }

    func exportImage() {
        guard let data = imageData else { return }
        isProcessing = true
        Task {
            if let exported = EXIFEngine.exportImage(data, format: selectedExportFormat, quality: 0.9) {
                shareData = exported
                showExportSheet = true
            } else {
                alertMessage = "Failed to export image."
                alertIsSuccess = false
                showSaveAlert = true
            }
            isProcessing = false
        }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    func stripGPS() {
        saveToHistory()
        exifData.gpsLatitude = ""
        exifData.gpsLongitude = ""
        exifData.gpsAltitude = ""
        hasChanges = true
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    func reverseGeocodeLocation() {
        guard let lat = Double(exifData.gpsLatitude),
              let lon = Double(exifData.gpsLongitude) else { return }
        CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)) { [weak self] marks, _ in
            guard let self, let mark = marks?.first else { return }
            let addr = [mark.name, mark.locality, mark.administrativeArea, mark.country]
                .compactMap { $0 }.joined(separator: ", ")
            self.alertMessage = "📍 \(addr)"
            self.alertIsSuccess = true
            self.showSaveAlert = true
        }
    }

    func setDateToNow() {
        saveToHistory()
        let f = DateFormatter(); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let now = f.string(from: Date())
        exifData.dateTimeOriginal = now
        exifData.dateTimeDigitized = now
        hasChanges = true
    }

    func setDate(_ date: Date, target: DatePickerTarget) {
        saveToHistory()
        let f = DateFormatter(); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let str = f.string(from: date)
        if target == .original { exifData.dateTimeOriginal = str }
        else { exifData.dateTimeDigitized = str }
        hasChanges = true
    }

    func parsedDate(_ str: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: str)
    }

    func changedFields() -> [String] {
        let o = originalExifData, n = exifData
        var c: [String] = []
        if o.make != n.make           { c.append("Make") }
        if o.model != n.model         { c.append("Model") }
        if o.software != n.software   { c.append("Software") }
        if o.artist != n.artist       { c.append("Artist") }
        if o.copyright != n.copyright { c.append("Copyright") }
        if o.dateTimeOriginal  != n.dateTimeOriginal  { c.append("Date Taken") }
        if o.dateTimeDigitized != n.dateTimeDigitized { c.append("Date Digitized") }
        if o.fNumber != n.fNumber     { c.append("f-Number") }
        if o.exposureTime != n.exposureTime { c.append("Exposure") }
        if o.isoSpeed != n.isoSpeed   { c.append("ISO") }
        if o.focalLength != n.focalLength { c.append("Focal Length") }
        if o.gpsLatitude != n.gpsLatitude || o.gpsLongitude != n.gpsLongitude { c.append("GPS") }
        if o.title != n.title         { c.append("Title") }
        if o.keywords != n.keywords   { c.append("Keywords") }
        if o.userComment != n.userComment { c.append("Comment") }
        return c
    }

    // NOTE: markChanged does NOT call saveToHistory to avoid duplicate entries.
    // Call saveToHistory() explicitly before mutations, then markChanged() after.
    func markChanged() { hasChanges = true }

    func filteredRaw() -> [(String, Any?)] {
        let keys = rawMetadata.keys.sorted()
        guard !rawSearchQuery.isEmpty else { return keys.map { ($0, rawMetadata[$0]) } }
        return keys.filter { $0.localizedCaseInsensitiveContains(rawSearchQuery) }.map { ($0, rawMetadata[$0]) }
    }
}

// MARK: - Root View

struct ContentView: View {
    @StateObject private var vm = EXIFViewModel()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.surface.ignoresSafeArea()
                if vm.imageData == nil {
                    PickerLandingView(vm: vm)
                } else {
                    EditorView(vm: vm)
                }
                if vm.isProcessing {
                    Color.black.opacity(0.4).ignoresSafeArea()
                        .overlay {
                            VStack(spacing: 16) {
                                ProgressView().scaleEffect(1.4).tint(.brand)
                                Text("Processing…").font(.headline).foregroundColor(.white)
                            }
                            .padding(28)
                            .background(Color.surface2, in: RoundedRectangle(cornerRadius: 18))
                        }
                }
            }
            .navigationTitle("")
            .navigationBarHidden(true)
            .onChange(of: vm.selectedItem) { _ in vm.loadSelectedItem() }
        }
        .preferredColorScheme(.dark)
        // ── ALL sheets and alerts live here on the root view ──
        .sheet(isPresented: $vm.showShareSheet) {
            if let d = vm.shareData { ActivityView(data: d) }
        }
        .sheet(isPresented: $vm.showExportSheet) {
            if let d = vm.shareData { ActivityView(data: d) }
        }
        .sheet(isPresented: $vm.showDatePicker) {
            DatePickerSheet(vm: vm)
        }
        .sheet(isPresented: $vm.showTemplateSheet) {
            TemplateSheet(vm: vm)
        }
        .alert(vm.alertMessage, isPresented: $vm.showSaveAlert) {
            if !vm.alertIsSuccess {
                Button("Open Settings") { vm.openSettings() }
            }
            Button("OK", role: .cancel) {}
        }
        .alert("Validation Errors", isPresented: $vm.showValidationErrors) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(vm.validationErrors.map { $0.rawValue }.joined(separator: "\n"))
        }
        .confirmationDialog("Strip all GPS data?", isPresented: $vm.showConfirmStripGPS, titleVisibility: .visible) {
            Button("Strip GPS", role: .destructive) { vm.stripGPS() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove location data from the saved image.")
        }
    }
}

// MARK: - Landing View

struct PickerLandingView: View {
    @ObservedObject var vm: EXIFViewModel
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("EXIF")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundColor(.brand)
                        Text("Metadata Editor")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.textPrimary)
                    }
                    Spacer()
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 40))
                        .foregroundColor(.brand)
                        .rotationEffect(.degrees(pulse ? 15 : 0))
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: pulse)
                }
                .padding(.horizontal, 28).padding(.top, 60).padding(.bottom, 48)

                VStack(spacing: 12) {
                    FeaturePill(icon: "location.slash.fill",    text: "Strip GPS & location data")
                    FeaturePill(icon: "calendar.badge.clock",   text: "Edit timestamps precisely")
                    FeaturePill(icon: "camera.fill",            text: "Modify camera & lens info")
                    FeaturePill(icon: "tag.fill",               text: "Add IPTC title, keywords & description")
                    FeaturePill(icon: "square.and.arrow.up",    text: "Share modified image instantly")
                    FeaturePill(icon: "arrow.uturn.backward",   text: "Undo / Redo support")
                    FeaturePill(icon: "square.on.square",       text: "Save & apply metadata templates")
                }
                .padding(.horizontal, 24)

                Spacer(minLength: 40)

                PhotosPicker(selection: $vm.selectedItem, matching: .images) {
                    HStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled").font(.title3.bold())
                        Text("Choose a Photo").font(.system(size: 18, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.brand, in: RoundedRectangle(cornerRadius: 18))
                }
                .padding(.horizontal, 24).padding(.bottom, 24)

                Text("Supports JPEG · HEIC · PNG · TIFF")
                    .font(.caption).foregroundColor(.textTert).padding(.bottom, 32)
            }
        }
        .onAppear { pulse = true }
    }
}

struct FeaturePill: View {
    let icon: String; let text: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                .foregroundColor(.brand).frame(width: 32)
            Text(text).font(.system(size: 15, weight: .medium)).foregroundColor(.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.surface2, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Editor View

struct EditorView: View {
    @ObservedObject var vm: EXIFViewModel

    var body: some View {
        VStack(spacing: 0) {
            EditorTopBar(vm: vm)

            if let img = vm.uiImage {
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        Image(uiImage: img)
                            .resizable().scaledToFill()
                            .frame(width: geo.size.width, height: 200).clipped()
                        LinearGradient(colors: [.clear, Color.surface.opacity(0.95)],
                                       startPoint: .top, endPoint: .bottom).frame(height: 80)
                        HStack(spacing: 10) {
                            if !vm.exifData.fileSize.isEmpty {
                                MetaBadge(icon: "doc.fill", text: vm.exifData.fileSize)
                            }
                            if !vm.exifData.pixelXDimension.isEmpty {
                                MetaBadge(icon: "aspectratio.fill",
                                          text: "\(vm.exifData.pixelXDimension)×\(vm.exifData.pixelYDimension)")
                            }
                            if !vm.exifData.model.isEmpty {
                                MetaBadge(icon: "camera.fill", text: vm.exifData.model)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 16).padding(.bottom, 10)
                    }
                }
                .frame(height: 200)
            }

            if vm.hasChanges { ChangesRibbon(fields: vm.changedFields()) }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(EXIFTab.allCases, id: \.self) { tab in
                        TabChip(tab: tab, isSelected: vm.selectedTab == tab) {
                            withAnimation(.spring(response: 0.3)) { vm.selectedTab = tab }
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .background(Color.surface2)

            Divider().overlay(Color.surface3)

            ScrollView {
                VStack(spacing: 0) {
                    switch vm.selectedTab {
                    case .camera: CameraTab(vm: vm)
                    case .dates:  DatesTab(vm: vm)
                    case .gps:    GPSTab(vm: vm)
                    case .image:  ImageTab(vm: vm)
                    case .meta:   MetaTab(vm: vm)
                    case .raw:    RawTab(vm: vm)
                    }
                }
                .padding(.bottom, 40)
            }
            .background(Color.surface)
        }
        .background(Color.surface)
        // ── All sheets/alerts on EditorView so they always fire ──
    }
}

// MARK: - Top Bar

struct EditorTopBar: View {
    @ObservedObject var vm: EXIFViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Row 1: back + title + save
            HStack(spacing: 0) {
                PhotosPicker(selection: $vm.selectedItem, matching: .images) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                        Text("Library")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.brand)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color.surface3, in: Capsule())
                }

                Spacer()

                VStack(spacing: 1) {
                    Text("EXIF EDITOR")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(.brand)
                        .tracking(2)
                    if vm.hasChanges {
                        Text("\(vm.changedFields().count) field\(vm.changedFields().count == 1 ? "" : "s") modified")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.textTert)
                    } else {
                        Text("no changes")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.textTert)
                    }
                }

                Spacer()

                // Save button
                Button {
                    vm.saveImage()
                } label: {
                    ZStack {
                        if vm.isSaving {
                            ProgressView().tint(.black).scaleEffect(0.75)
                                .frame(width: 72, height: 32)
                                .background(Color.brand, in: Capsule())
                        } else {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 11, weight: .bold))
                                Text("Save")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundColor(vm.hasChanges ? .black : .textTert)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(
                                vm.hasChanges ? Color.brand : Color.surface3,
                                in: Capsule()
                            )
                        }
                    }
                }
                .disabled(vm.isSaving || !vm.hasChanges)
                .animation(.spring(response: 0.25), value: vm.hasChanges)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider().overlay(Color.surface3)

            // Row 2: action buttons
            HStack(spacing: 0) {
                ToolbarActionButton(
                    icon: "square.and.arrow.up",
                    label: "Share"
                ) { vm.prepareShare() }

                Divider().frame(height: 28).overlay(Color.surface3)

                Menu {
                    ForEach(EXIFEngine.ExportFormat.allCases, id: \.self) { fmt in
                        Button {
                            vm.selectedExportFormat = fmt
                            vm.exportImage()
                        } label: {
                            Label("Export as \(fmt.rawValue)", systemImage: "arrow.up.doc")
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: "arrow.up.doc.on.clipboard")
                            .font(.system(size: 16, weight: .medium))
                        Text("Export")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(.textSec)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Divider().frame(height: 28).overlay(Color.surface3)

                ToolbarActionButton(
                    icon: "square.on.square",
                    label: "Templates"
                ) { vm.showTemplateSheet = true }

                Divider().frame(height: 28).overlay(Color.surface3)

                ToolbarActionButton(
                    icon: "arrow.uturn.backward",
                    label: "Undo",
                    color: vm.canUndo ? .textSec : .textTert
                ) { vm.undo() }
                .disabled(!vm.canUndo)

                Divider().frame(height: 28).overlay(Color.surface3)

                ToolbarActionButton(
                    icon: "arrow.uturn.forward",
                    label: "Redo",
                    color: vm.canRedo ? .textSec : .textTert
                ) { vm.redo() }
                .disabled(!vm.canRedo)
            }
            .background(Color.surface2)
        }
        .background(Color.surface2)
    }
}

struct ToolbarActionButton: View {
    let icon: String
    let label: String
    var color: Color = .textSec
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

struct MetaBadge: View {
    let icon: String; let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.caption2)
            Text(text).font(.caption2.bold())
        }
        .foregroundColor(.textPrimary)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

struct ChangesRibbon: View {
    let fields: [String]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.circle.fill").font(.caption.bold()).foregroundColor(.brand)
                Text("Modified:").font(.caption.bold()).foregroundColor(.brand)
                ForEach(fields, id: \.self) { f in
                    Text(f).font(.caption).foregroundColor(.textPrimary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.surface3, in: Capsule())
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(Color.brandDark.opacity(0.18))
    }
}

struct TabChip: View {
    let tab: EXIFTab; let isSelected: Bool; let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: tab.icon).font(.system(size: 11, weight: .semibold))
                Text(tab.rawValue).font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(isSelected ? .black : .textSec)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(isSelected ? Color.brand : Color.surface3, in: Capsule())
        }
    }
}

// MARK: - Camera Tab

struct CameraTab: View {
    @ObservedObject var vm: EXIFViewModel
    var body: some View {
        DarkSection(title: "Device") {
            DarkField("Make",     text: $vm.exifData.make,      vm: vm, placeholder: "e.g. Apple")
            DarkField("Model",    text: $vm.exifData.model,     vm: vm, placeholder: "e.g. iPhone 15 Pro")
            DarkField("Software", text: $vm.exifData.software,  vm: vm, placeholder: "e.g. 17.0")
            DarkField("Lens",     text: $vm.exifData.lensModel, vm: vm, placeholder: "e.g. iPhone 15 Pro back camera")
        }
        DarkSection(title: "Ownership") {
            DarkField("Artist",    text: $vm.exifData.artist,    vm: vm, placeholder: "Photographer name")
            DarkField("Copyright", text: $vm.exifData.copyright, vm: vm, placeholder: "© 2025 Your Name")
        }
        DarkSection(title: "Camera Settings") {
            DarkField("f-Number",      text: $vm.exifData.fNumber,      vm: vm, placeholder: "e.g. 2.8",   kb: .decimalPad)
            DarkField("Exposure Time", text: $vm.exifData.exposureTime, vm: vm, placeholder: "e.g. 1/250", kb: .numbersAndPunctuation)
            DarkField("ISO",           text: $vm.exifData.isoSpeed,     vm: vm, placeholder: "e.g. 800",   kb: .numberPad)
            DarkField("Focal Length",  text: $vm.exifData.focalLength,  vm: vm, placeholder: "mm",         kb: .decimalPad)
        }
        DarkSection(title: "Comment") {
            DarkMultilineField("User Comment", text: $vm.exifData.userComment, vm: vm)
        }
    }
}

// MARK: - Dates Tab

struct DatesTab: View {
    @ObservedObject var vm: EXIFViewModel
    var body: some View {
        DarkSection(title: "Timestamps", footer: "Format: YYYY:MM:DD HH:MM:SS") {
            HStack {
                Text("Date Taken").font(.subheadline).foregroundColor(.textPrimary)
                    .frame(width: 120, alignment: .leading)
                TextField("2024:06:15 14:30:00", text: $vm.exifData.dateTimeOriginal)
                    .font(.subheadline).keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .foregroundColor(.textSec).multilineTextAlignment(.trailing)
                    .onChange(of: vm.exifData.dateTimeOriginal) { _ in vm.markChanged() }
                Button {
                    vm.datePickerTarget = .original
                    vm.showDatePicker = true
                } label: {
                    Image(systemName: "calendar.badge.clock").foregroundColor(.brand).font(.system(size: 17))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            Divider().overlay(Color.surface3).padding(.leading, 16)

            HStack {
                Text("Date Digitized").font(.subheadline).foregroundColor(.textPrimary)
                    .frame(width: 120, alignment: .leading)
                TextField("2024:06:15 14:30:00", text: $vm.exifData.dateTimeDigitized)
                    .font(.subheadline).keyboardType(.numbersAndPunctuation)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .foregroundColor(.textSec).multilineTextAlignment(.trailing)
                    .onChange(of: vm.exifData.dateTimeDigitized) { _ in vm.markChanged() }
                Button {
                    vm.datePickerTarget = .digitized
                    vm.showDatePicker = true
                } label: {
                    Image(systemName: "calendar.badge.clock").foregroundColor(.brand).font(.system(size: 17))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
        }

        DarkSection(title: "Quick Actions") {
            Button { vm.setDateToNow() } label: {
                HStack {
                    Image(systemName: "clock.arrow.circlepath").foregroundColor(.brand)
                    Text("Set Both to Current Time").foregroundColor(.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundColor(.textTert)
                }
                .padding(.horizontal, 16).padding(.vertical, 13)
            }
            Divider().overlay(Color.surface3).padding(.leading, 16)
            Button {
                vm.saveToHistory()
                vm.exifData.dateTimeDigitized = vm.exifData.dateTimeOriginal
                vm.markChanged()
            } label: {
                HStack {
                    Image(systemName: "arrow.right.square.fill").foregroundColor(.brand)
                    Text("Copy \"Date Taken\" → \"Date Digitized\"").foregroundColor(.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundColor(.textTert)
                }
                .padding(.horizontal, 16).padding(.vertical, 13)
            }
        }
    }
}

// MARK: - GPS Tab

struct GPSTab: View {
    @ObservedObject var vm: EXIFViewModel
    @State private var searchQuery = ""

    var coordinate: CLLocationCoordinate2D? {
        guard let lat = Double(vm.exifData.gpsLatitude),
              let lon = Double(vm.exifData.gpsLongitude),
              lat >= -90, lat <= 90, lon >= -180, lon <= 180,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let coord = coordinate {
                MapPreviewView(coordinate: coord)
                    .frame(height: 220)
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("📍 \(String(format: "%.5f", coord.latitude))°, \(String(format: "%.5f", coord.longitude))°")
                                .font(.caption.monospaced()).foregroundColor(.white)
                            Button("Reverse Geocode") { vm.reverseGeocodeLocation() }
                                .font(.caption2).foregroundColor(.brand)
                        }
                        .padding(8)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .padding(12)
                    }
            }

            DarkSection(title: "Coordinates",
                        footer: "Negative latitude = South  ·  Negative longitude = West") {
                DarkField("Latitude",     text: $vm.exifData.gpsLatitude,  vm: vm, placeholder: "e.g. 37.7749",   kb: .decimalPad)
                DarkField("Longitude",    text: $vm.exifData.gpsLongitude, vm: vm, placeholder: "e.g. -122.4194", kb: .decimalPad)
                DarkField("Altitude (m)", text: $vm.exifData.gpsAltitude,  vm: vm, placeholder: "e.g. 10.5",      kb: .decimalPad)
            }

            DarkSection(title: "Search Location") {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundColor(.textTert)
                    TextField("Search for a place…", text: $searchQuery)
                        .foregroundColor(.textPrimary)
                        .autocorrectionDisabled()
                        .onSubmit { performSearch() }
                    Button("Go") { performSearch() }
                        .foregroundColor(.brand).fontWeight(.semibold)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }

            DarkSection(title: "Privacy") {
                Button { vm.showConfirmStripGPS = true } label: {
                    HStack {
                        Image(systemName: "location.slash.fill")
                        Text("Strip All GPS Data")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.textTert)
                    }
                    .foregroundColor(.danger)
                    .padding(.horizontal, 16).padding(.vertical, 13)
                }
            }
        }
    }

    private func performSearch() {
        guard !searchQuery.isEmpty else { return }
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = searchQuery
        MKLocalSearch(request: req).start { response, _ in
            guard let item = response?.mapItems.first,
                  let loc  = item.placemark.location else { return }
            vm.saveToHistory()
            vm.exifData.gpsLatitude  = String(format: "%.7f", loc.coordinate.latitude)
            vm.exifData.gpsLongitude = String(format: "%.7f", loc.coordinate.longitude)
            if loc.altitude != 0 {
                vm.exifData.gpsAltitude = String(format: "%.1f", loc.altitude)
            }
            vm.markChanged()
        }
    }
}

// MARK: - Map Preview (UIViewRepresentable — works on iOS 15+)

struct MapPreviewView: UIViewRepresentable {
    let coordinate: CLLocationCoordinate2D

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isScrollEnabled = false
        map.isZoomEnabled   = false
        map.isUserInteractionEnabled = false
        map.mapType = .standard
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        guard CLLocationCoordinate2DIsValid(coordinate),
              coordinate.latitude  >= -90,  coordinate.latitude  <= 90,
              coordinate.longitude >= -180, coordinate.longitude <= 180
        else { return }
        map.setRegion(MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        ), animated: false)
        map.removeAnnotations(map.annotations)
        let pin = MKPointAnnotation()
        pin.coordinate = coordinate
        map.addAnnotation(pin)
    }
}

// MARK: - Image Tab

struct ImageTab: View {
    @ObservedObject var vm: EXIFViewModel
    let orientationLabels = [
        1:"Normal", 2:"Flip H", 3:"Rotate 180°", 4:"Flip V",
        5:"Transpose", 6:"Rotate 90° CW", 7:"Transverse", 8:"Rotate 90° CCW"
    ]
    var body: some View {
        DarkSection(title: "Dimensions") {
            DarkReadonlyField("Width",       value: vm.exifData.pixelXDimension.isEmpty ? "—" : "\(vm.exifData.pixelXDimension) px")
            DarkReadonlyField("Height",      value: vm.exifData.pixelYDimension.isEmpty ? "—" : "\(vm.exifData.pixelYDimension) px")
            DarkReadonlyField("Color Space", value: vm.exifData.colorSpace)
            DarkReadonlyField("File Size",   value: vm.exifData.fileSize)
        }
        DarkSection(title: "Resolution") {
            DarkField("X Resolution", text: $vm.exifData.xResolution, vm: vm, placeholder: "72", kb: .numberPad)
            DarkField("Y Resolution", text: $vm.exifData.yResolution, vm: vm, placeholder: "72", kb: .numberPad)
        }
        DarkSection(title: "Orientation") {
            Picker("Orientation", selection: $vm.exifData.orientation) {
                ForEach(1...8, id: \.self) { val in
                    Text("\(val) – \(orientationLabels[val] ?? "")").tag(val)
                }
            }
            .pickerStyle(.menu).tint(.brand)
            .onChange(of: vm.exifData.orientation) { _ in vm.markChanged() }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
    }
}

// MARK: - Meta Tab

struct MetaTab: View {
    @ObservedObject var vm: EXIFViewModel
    var body: some View {
        DarkSection(title: "IPTC Metadata",
                    footer: "Standard metadata used by stock photo agencies and media.") {
            DarkField("Title",    text: $vm.exifData.title,    vm: vm, placeholder: "Photo title")
            DarkField("Keywords", text: $vm.exifData.keywords, vm: vm, placeholder: "Comma separated: nature, travel")
        }
        DarkSection(title: "Description") {
            DarkMultilineField("Description", text: $vm.exifData.description, vm: vm)
        }
    }
}

// MARK: - Raw Tab

struct RawTab: View {
    @ObservedObject var vm: EXIFViewModel
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundColor(.textTert)
            TextField("Search keys…", text: $vm.rawSearchQuery)
                .foregroundColor(.textPrimary).autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.surface2, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.top, 16)

        DarkSection(title: "Raw Properties (\(vm.filteredRaw().count))") {
            if vm.rawMetadata.isEmpty {
                Text("No metadata found.").font(.caption).foregroundColor(.textTert).padding()
            } else if vm.filteredRaw().isEmpty {
                Text("No keys match \"\(vm.rawSearchQuery)\"")
                    .font(.caption).foregroundColor(.textTert).padding()
            } else {
                ForEach(vm.filteredRaw(), id: \.0) { key, value in
                    RawRow(key: key, value: value)
                }
            }
        }
    }
}

struct RawRow: View {
    let key: String; let value: Any?
    var displayValue: String {
        if let d = value as? [String: Any] { return "{ \(d.count) keys }" }
        if let a = value as? [Any]         { return "[ \(a.count) items ]" }
        return "\(value ?? "—")"
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Text(key).font(.caption.monospaced()).foregroundColor(.brand)
                    .frame(maxWidth: 160, alignment: .leading).lineLimit(2)
                Spacer()
                Text(displayValue).font(.caption.monospaced()).foregroundColor(.textSec)
                    .multilineTextAlignment(.trailing).lineLimit(3).textSelection(.enabled)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            Divider().overlay(Color.surface3).padding(.leading, 16)
        }
    }
}

// MARK: - Template Sheet

struct TemplateSheet: View {
    @ObservedObject var vm: EXIFViewModel
    @Environment(\.dismiss) var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Color.surface.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Save current metadata as template")
                                .font(.subheadline).foregroundColor(.textSec)
                            HStack {
                                TextField("Template name", text: $name)
                                    .padding(10)
                                    .background(Color.surface3, in: RoundedRectangle(cornerRadius: 10))
                                    .foregroundColor(.textPrimary)
                                Button("Save") {
                                    if !name.isEmpty {
                                        vm.saveAsTemplate(name: name)
                                        name = ""
                                    }
                                }
                                .foregroundColor(.brand).fontWeight(.bold)
                                .disabled(name.isEmpty)
                            }
                        }
                        .padding()
                        .background(Color.surface2, in: RoundedRectangle(cornerRadius: 14))

                        if !vm.templates.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("YOUR TEMPLATES")
                                    .font(.system(size: 11, weight: .bold)).foregroundColor(.textTert)
                                    .tracking(0.8).padding(.horizontal, 4).padding(.bottom, 8)

                                ForEach(vm.templates) { t in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(t.name).foregroundColor(.textPrimary).fontWeight(.medium)
                                            Text("\(t.exifData.make) \(t.exifData.model)".trimmingCharacters(in: .whitespaces))
                                                .font(.caption).foregroundColor(.textSec)
                                        }
                                        Spacer()
                                        Button("Apply") { vm.applyTemplate(t); dismiss() }
                                            .foregroundColor(.brand).fontWeight(.semibold)
                                        Button { vm.deleteTemplate(t) } label: {
                                            Image(systemName: "trash").foregroundColor(.danger)
                                        }
                                        .padding(.leading, 8)
                                    }
                                    .padding(.horizontal, 16).padding(.vertical, 12)
                                    .background(Color.surface2, in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Metadata Templates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.foregroundColor(.brand)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Date Picker Sheet

struct DatePickerSheet: View {
    @ObservedObject var vm: EXIFViewModel
    @State private var selectedDate = Date()
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.surface.ignoresSafeArea()
                VStack(spacing: 24) {
                    DatePicker("", selection: $selectedDate, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.wheel).labelsHidden().colorScheme(.dark).tint(.brand)
                    Text("Editing: \(vm.datePickerTarget == .original ? "Date Taken" : "Date Digitized")")
                        .font(.subheadline).foregroundColor(.textSec)
                }
                .padding()
            }
            .navigationTitle("Pick Date & Time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundColor(.brand)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set") { vm.setDate(selectedDate, target: vm.datePickerTarget); dismiss() }
                        .foregroundColor(.brand).fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            let str = vm.datePickerTarget == .original
                ? vm.exifData.dateTimeOriginal : vm.exifData.dateTimeDigitized
            selectedDate = vm.parsedDate(str) ?? Date()
        }
    }
}

// MARK: - Activity / Share Sheet

struct ActivityView: UIViewControllerRepresentable {
    let data: Data
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [data], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Reusable Components

struct DarkSection<Content: View>: View {
    let title: String; var footer: String? = nil
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold)).foregroundColor(.textTert)
                .tracking(0.8).padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
            VStack(spacing: 0) { content() }
                .background(Color.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            if let footer {
                Text(footer).font(.caption2).foregroundColor(.textTert)
                    .padding(.horizontal, 20).padding(.top, 5)
            }
        }
    }
}

struct DarkField: View {
    let label: String
    @Binding var text: String
    @ObservedObject var vm: EXIFViewModel
    var placeholder: String = ""
    var kb: UIKeyboardType = .default

    init(_ label: String, text: Binding<String>, vm: EXIFViewModel,
         placeholder: String = "", kb: UIKeyboardType = .default) {
        self.label = label; self._text = text; self.vm = vm
        self.placeholder = placeholder; self.kb = kb
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.subheadline).foregroundColor(.textPrimary)
                    .frame(width: 120, alignment: .leading)
                TextField(placeholder, text: $text)
                    .font(.subheadline).keyboardType(kb)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .multilineTextAlignment(.trailing).foregroundColor(.textSec)
                    .onChange(of: text) { _ in vm.markChanged() }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().overlay(Color.surface3).padding(.leading, 16)
        }
    }
}

struct DarkReadonlyField: View {
    let label: String; let value: String
    init(_ label: String, value: String) { self.label = label; self.value = value }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.subheadline).foregroundColor(.textPrimary)
                    .frame(width: 120, alignment: .leading)
                Spacer()
                Text(value.isEmpty ? "—" : value)
                    .font(.subheadline.monospaced()).foregroundColor(.textSec).textSelection(.enabled)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider().overlay(Color.surface3).padding(.leading, 16)
        }
    }
}

struct DarkMultilineField: View {
    let label: String
    @Binding var text: String
    @ObservedObject var vm: EXIFViewModel
    init(_ label: String, text: Binding<String>, vm: EXIFViewModel) {
        self.label = label; self._text = text; self.vm = vm
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundColor(.textPrimary)
                .padding(.horizontal, 16).padding(.top, 12)
            TextEditor(text: $text)
                .font(.subheadline).foregroundColor(.textSec)
                .scrollContentBackground(.hidden).background(Color.clear)
                .frame(minHeight: 80).padding(.horizontal, 12)
                .onChange(of: text) { _ in vm.markChanged() }
        }
        .padding(.bottom, 8)
    }
}

// MARK: - Preview

#Preview { ContentView() }
