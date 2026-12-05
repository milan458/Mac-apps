import Foundation
import FitCore

/// Every v1 tool, in sidebar order. Adding a tool = one file implementing `FileTool`, plus one line here.
///
/// Batch Rename, Fix File & Photo Dates and Organize Files change the originals in place
/// (`ToolDescriptor.changesOriginals`). They still run through the job runner: each checks every
/// change before making any, refuses or renames around clashes so nothing is overwritten, undoes
/// its changes if one fails, has a Preview only option, and returns old → new as its result text.
public enum ToolRegistry {
    public static let all: [AnyTool] = [
        // Video
        AnyTool(CompressVideoTool()),
        AnyTool(ConvertVideoTool()),
        AnyTool(TrimMediaTool()),
        AnyTool(ResizeCropVideoTool()),
        AnyTool(MakeClipsTool()),
        AnyTool(VideoToGIFTool()),
        // Launch batch A
        AnyTool(ScreenRecordingToMP4Tool()),
        AnyTool(SplitVideoTool()),
        AnyTool(RotateFlipVideoTool()),
        AnyTool(ExtractFramesTool()),
        AnyTool(MediaInfoTool()),
        // Launch batch B
        AnyTool(ConvertSubtitlesTool()),
        AnyTool(ShiftSubtitlesTool()),
        AnyTool(DownloadVideoTool()),
        // Video editing (week 2)
        AnyTool(BurnSubtitlesTool()),
        AnyTool(MergeVideosTool()),
        AnyTool(ChangeSpeedTool()),
        AnyTool(ReplaceAudioTool()),
        // 1.1 video batch B
        AnyTool(GIFToVideoTool()),
        AnyTool(FixAudioSyncTool()),
        AnyTool(LoopVideoTool()),
        AnyTool(ExtractSubtitlesTool()),
        AnyTool(TranslateSubtitlesTool()),
        // Next 50: week 3
        AnyTool(RemoveVideoBackgroundTool()),
        // Next 50: week 7
        AnyTool(AddSubtitleTrackTool()),
        AnyTool(WatermarkVideoTool()),
        AnyTool(SideBySideVideoTool()),
        AnyTool(LivePhotoToVideoTool()),
        // Next 50: week 5
        AnyTool(ReverseMediaTool()),
        AnyTool(AudiogramTool()),
        AnyTool(PhotosToVideoTool()),
        // Audio
        AnyTool(ExtractAudioTool()),
        AnyTool(ConvertAudioTool()),
        // Launch batch B
        AnyTool(CompressAudioTool()),
        AnyTool(MergeAudioTool()),
        AnyTool(TranscribeTool()),
        // Audio batch B
        AnyTool(EditAudioTagsTool()),
        AnyTool(RingtoneMakerTool()),
        AnyTool(TextToSpeechTool()),
        AnyTool(MakeAudiobookTool()),
        // Audio batch A
        AnyTool(CleanUpAudioTool()),
        AnyTool(NormaliseLoudnessTool()),
        AnyTool(SplitAudioTool()),
        AnyTool(RemoveSilencesTool()),
        // Next 50: week 2
        AnyTool(VocalRemoverTool()),
        AnyTool(BPMKeyFinderTool()),
        // Next 50: week 5
        AnyTool(AudioEQTool()),
        AnyTool(ChangePitchTool()),
        // Images
        AnyTool(CompressImagesTool()),
        AnyTool(ConvertImagesTool()),
        AnyTool(ResizeImagesTool()),
        AnyTool(RemoveBackgroundTool()),
        AnyTool(ExtractTextTool()),
        AnyTool(RemoveMetadataTool()),
        // Launch batch A
        AnyTool(ImagesToGIFTool()),
        // Launch batch C
        AnyTool(WatermarkTool()),
        AnyTool(CropImagesTool()),
        AnyTool(RotateFlipImagesTool()),
        AnyTool(CombineImagesTool()),
        // Images batch
        AnyTool(BlurFacesTool()),
        AnyTool(RedactImageTool()),
        AnyTool(UpscaleImageTool()),
        AnyTool(CompressGIFTool()),
        AnyTool(QRCodeMakerTool()),
        AnyTool(ScanCodesTool()),
        // Next 50: week 2
        AnyTool(SignatureMakerTool()),
        AnyTool(ColourPickerTool()),
        // Next 50: week 3
        AnyTool(ImageToSVGTool()),
        AnyTool(EditGIFTool()),
        AnyTool(IconMakerTool()),
        // Next 50: week 7
        AnyTool(RemoveObjectTool()),
        AnyTool(BeautifyImagesTool()),
        // Next 50: week 4
        AnyTool(PassportPhotoTool()),
        AnyTool(EnhancePhotosTool()),
        AnyTool(SplitImageTool()),
        // Next 50: week 6
        AnyTool(BlurBackgroundTool()),
        // Next 50: week 1
        AnyTool(BarcodeMakerTool()),
        // PDF
        AnyTool(CompressPDFTool()),
        AnyTool(MergePDFsTool()),
        AnyTool(SplitPDFTool()),
        AnyTool(OrganizePagesTool()),
        AnyTool(ImagesToPDFTool()),
        AnyTool(PDFToImagesTool()),
        AnyTool(SignPDFTool()),
        AnyTool(PDFPasswordTool()),
        AnyTool(MakeSearchableTool()),
        // Launch batch D (PDF)
        AnyTool(RedactPDFTool()),
        AnyTool(FillFlattenFormsTool()),
        AnyTool(AddPageNumbersTool()),
        AnyTool(CropPDFTool()),
        AnyTool(GrayscalePDFTool()),
        AnyTool(WebToPDFTool()),
        AnyTool(WebClipperTool()),
        AnyTool(ExtractPDFImagesTool()),
        AnyTool(ScanDocumentTool()),
        AnyTool(CleanUpScansTool()),
        AnyTool(CombineOddEvenTool()),
        AnyTool(ChangePageSizeTool()),
        AnyTool(BookletNUpTool()),
        AnyTool(BatchPrintTool()),
        // Next 50: week 2
        AnyTool(EditPDFTool()),
        // Next 50: week 4
        AnyTool(PDFToExcelTool()),
        AnyTool(PDFToPowerPointTool()),
        AnyTool(PDFToEPUBTool()),
        // Next 50: week 6
        AnyTool(MakePDFFillableTool()),
        AnyTool(EmailToPDFTool()),
        // Next 50: week 1
        AnyTool(PDFToWordTool()),
        AnyTool(PowerPointToPDFTool()),
        AnyTool(ExcelToPDFTool()),
        // Files
        // Launch batch E
        AnyTool(BatchRenameTool()),
        AnyTool(FileChecksumsTool()),
        AnyTool(SplitJoinFilesTool()),
        AnyTool(FixFileDatesTool()),
        AnyTool(OrganizeFilesTool()),
        AnyTool(MergeCSVTool()),
        // Documents (week 6)
        AnyTool(ConvertDocumentsTool()),
        AnyTool(MarkdownToPDFTool()),
        AnyTool(ConvertToMarkdownTool()),
        AnyTool(CompressOfficeTool()),
        AnyTool(ConvertIWorkTool()),
        AnyTool(EPUBToPDFTool()),
        // Batch: data
        AnyTool(ConvertSpreadsheetsTool()),
        AnyTool(SplitCSVTool()),
        AnyTool(CleanUpCSVTool()),
        AnyTool(ConvertDataFormatsTool()),
        AnyTool(ConvertContactsTool()),
        AnyTool(JSONFormatterTool()),
        // Batch: files
        AnyTool(ZipUnzipTool()),
        AnyTool(FindDuplicateFilesTool()),
        // Next 50: week 2
        AnyTool(PlaceholderMakerTool()),
        AnyTool(TimestampConverterTool()),
        // Next 50: week 3
        AnyTool(CompareDocumentsTool()),
        AnyTool(CleanUpTextTool()),
        // Next 50: week 7
        AnyTool(ConvertFontsTool()),
        AnyTool(FindLargeFilesTool()),
        // Next 50: week 4
        AnyTool(JWTDecoderTool()),
        // Next 50: week 6
        AnyTool(TranslateDocumentsTool()),
        AnyTool(MergeWordDocumentsTool()),
        AnyTool(OpenWinmailTool()),
        AnyTool(OpenSQLiteTool()),
        // Next 50: week 5
        AnyTool(URLEncodeTool()),
        AnyTool(RegexTesterTool()),
        // Next 50: week 1
        AnyTool(WordCounterTool()),
        AnyTool(Base64Tool()),
        AnyTool(UUIDGeneratorTool()),
    ]

    /// Sidebar and search aliases that open a tool with a preset.
    public static let shortcuts: [ToolShortcut] = [
        ToolShortcut(id: "heic-to-jpg", name: "HEIC to JPG", toolID: "convert-images", presetName: "JPG",
                     keywords: ["heic", "iphone photos", "jpeg"]),
        // Next 50: week 1
        ToolShortcut(id: "word-to-pdf", name: "Word to PDF", toolID: "convert-documents", presetName: "PDF",
                     keywords: ["word to pdf", "docx to pdf", "doc to pdf", "convert word to pdf", "word", "docx", "doc"]),
    ]

    public static var descriptors: [ToolDescriptor] { all.map(\.descriptor) }

    public static func tool(id: String) -> AnyTool? {
        let key = id.lowercased()
        if let t = all.first(where: { $0.id == key }) { return t }
        if let s = shortcuts.first(where: { $0.id == key }) { return all.first { $0.id == s.toolID } }
        return nil
    }

    public static func tools(in category: ToolCategory) -> [AnyTool] {
        all.filter { $0.descriptor.categories.contains(category) }
    }

    /// Smart picker: tools that fit the dropped files, best first.
    public static func suggestions(for urls: [URL]) -> [AnyTool] {
        ToolSearch.suggestions(for: urls, among: descriptors).compactMap { d in all.first { $0.id == d.id } }
    }
}
