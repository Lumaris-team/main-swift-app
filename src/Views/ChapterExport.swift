import SwiftUI
import UIKit

// MARK: - Export chapitre → PDF / PNG, 100% local (rien n'est envoyé au backend)
// Mirrors chapter-export.js on the web: the D1 columns are read, converted to
// a styled "paper" document and shared through the iOS share sheet.

/// Content picker → generates files → UIActivityViewController.
struct ChapterExportSheet: View {
    @ObservedObject var store: WorkspaceStore
    let chapter: [String: Any]
    @Environment(\.dismiss) private var dismiss

    @State private var includeCourse = true
    @State private var includeLexicon = false
    @State private var includeErrors = false
    @State private var includeFlashcards = false
    @State private var includeAnswers = true
    @State private var formatPDF = true
    @State private var generating = false
    @State private var files: [URL] = []
    @State private var error: String?
    @State private var ready = false

    private var hasCourse: Bool { !WorkspaceStore.courseDays(of: chapter).isEmpty }
    private var canGenerate: Bool {
        (includeCourse && hasCourse) || includeLexicon || includeErrors || includeFlashcards
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Choisis le contenu et le format — le fichier est généré sur l'appareil, rien n'est envoyé au serveur.")
                        .font(.subheadline).foregroundStyle(.secondary)

                    section("CONTENU") {
                        check("Cours", icon: "doc.text", has: hasCourse, isOn: $includeCourse)
                        check("Lexique (définitions, notions, traductions)", icon: "book", has: includeLexicon, isOn: $includeLexicon)
                        check("Journal des erreurs", icon: "exclamationmark.triangle", has: includeErrors, isOn: $includeErrors)
                        check("Flashcards", icon: "rectangle.on.rectangle", has: includeFlashcards, isOn: $includeFlashcards)
                        if includeFlashcards || includeErrors {
                            Toggle(isOn: $includeAnswers) {
                                Label("Inclure les corrigés / réponses", systemImage: "checkmark.circle")
                                    .font(.subheadline)
                            }
                            .tint(AppTheme.uiAccent)
                        }
                    }

                    section("FORMAT") {
                        Picker("Format", selection: $formatPDF) {
                            Text("PDF").tag(true)
                            Text("Image PNG").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }

                    if let error { Text(error).font(.subheadline).foregroundStyle(.red) }

                    Button {
                        Task { await generate() }
                    } label: {
                        if generating { ProgressView().frame(maxWidth: .infinity) }
                        else { Text(formatPDF ? "Générer le PDF" : "Générer l'image").frame(maxWidth: .infinity) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canGenerate || generating)

                    if !files.isEmpty {
                        ShareLink(items: files) {
                            Label("Partager \(files.count) fichier\(files.count > 1 ? "s" : "")", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
            }
            .navigationTitle("Exporter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
            .onAppear {
                guard !ready else { return }
                ready = true
                includeLexicon = ChapterLexicon.hasContent(chapter)
                includeErrors = !ChapterErrorLog.parse(chapter).isEmpty
                includeFlashcards = !ChapterDetailView.flashcards(of: chapter).isEmpty
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).eyebrowStyle
            content()
        }
    }

    private func check(_ title: String, icon: String, has: Bool, isOn: Binding<Bool>) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 22).foregroundStyle(has ? AppTheme.uiAccent : .secondary)
                Text(title).font(.subheadline)
                Spacer()
                Image(systemName: isOn.wrappedValue && has ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn.wrappedValue && has ? AppTheme.uiAccent : .secondary)
            }
            .padding(10)
            .background(AppTheme.uiPanel, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!has)
        .opacity(has ? 1 : 0.45)
    }

    private func generate() async {
        generating = true; error = nil; files = []
        defer { generating = false }
        do {
            let doc = ExportDocumentView(
                chapter: chapter,
                store: store,
                includeCourse: includeCourse && hasCourse,
                includeLexicon: includeLexicon,
                includeErrors: includeErrors,
                includeFlashcards: includeFlashcards,
                includeAnswers: includeAnswers
            )
            let urls = try await ChapterExporter.render(doc, asPDF: formatPDF)
            files = urls
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Document de rendu (style "papier")

struct ExportDocumentView: View {
    let chapter: [String: Any]
    @ObservedObject var store: WorkspaceStore
    let includeCourse: Bool
    let includeLexicon: Bool
    let includeErrors: Bool
    let includeFlashcards: Bool
    let includeAnswers: Bool

    private var subjectName: String {
        store.subjectName(J.int(chapter, "subject_id"))
    }
    var exportTitle: String { J.str(chapter, "lesson_name").isEmpty ? "chapitre" : J.str(chapter, "lesson_name") }
    private var chapterName: String { exportTitle }
    private let paperAccent = Color(red: 0.25, green: 0.45, blue: 0.85)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Header
            VStack(alignment: .leading, spacing: 4) {
                Text("Lumaris").font(.system(size: 13, weight: .bold)).foregroundStyle(paperAccent)
                Text(chapterName.isEmpty ? "Chapitre" : chapterName)
                    .font(.system(size: 24, weight: .bold))
                if !subjectName.isEmpty {
                    Text(subjectName).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Text(Date().formatted(date: .long, time: .omitted))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.gray.opacity(0.25)).frame(height: 1)
            }

            if includeCourse { courseSection }
            if includeLexicon { lexiconSection }
            if includeErrors { errorsSection }
            if includeFlashcards { flashcardsSection }

            Text("Généré par Lumaris — \(Date().formatted(date: .abbreviated, time: .shortened))")
                .font(.system(size: 9)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.top, 10)
        }
        .padding(40)
        .frame(width: 720, alignment: .leading)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    @ViewBuilder private var courseSection: some View {
        sectionTitle("Cours")
        ForEach(Array(WorkspaceStore.courseDays(of: chapter).enumerated()), id: \.offset) { _, day in
            if day.day != "legacy" {
                Text(day.day).font(.system(size: 13, weight: .semibold)).foregroundStyle(paperAccent)
                    .padding(.top, 8)
            }
            MarkdownText(text: day.content, accent: paperAccent, font: .system(size: 13))
        }
    }

    @ViewBuilder private var lexiconSection: some View {
        sectionTitle("Lexique")
        let lex = ChapterLexicon.parse(chapter)
        if !lex.definitions.isEmpty {
            Text("Définitions").font(.system(size: 14, weight: .bold)).padding(.top, 6)
            ForEach(lex.definitions) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text("• \(d.term) — \(d.definition)").font(.system(size: 12))
                    if !d.example.isEmpty { Text("   ex. \(d.example)").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
            }
        }
        if !lex.notions.isEmpty {
            Text("Notions & vocabulaire").font(.system(size: 14, weight: .bold)).padding(.top, 10)
            ForEach(lex.notions) { n in
                VStack(alignment: .leading, spacing: 2) {
                    Text("• \(n.term)\(n.isVocabulary ? " (vocabulaire)" : "")").font(.system(size: 12, weight: .semibold))
                    if !n.note.isEmpty { Text(n.note).font(.system(size: 11)).foregroundStyle(.secondary) }
                    if !n.definition.isEmpty { Text(n.definition).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
            }
        }
        if !lex.translations.isEmpty {
            Text("Traductions\(lex.language.isEmpty ? "" : " (\(lex.language))")").font(.system(size: 14, weight: .bold)).padding(.top, 10)
            ForEach(lex.translations) { t in
                Text("• \(t.term) → \(t.translation)").font(.system(size: 12))
            }
        }
    }

    @ViewBuilder private var errorsSection: some View {
        sectionTitle("Journal des erreurs")
        let log = ChapterErrorLog.parse(chapter)
        ForEach(log.entries) { e in
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(degreeLabel(e.degree)).font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(degreeColor(e.degree).opacity(0.15), in: Capsule())
                        .foregroundStyle(degreeColor(e.degree))
                    if e.count > 1 { Text("×\(e.count)").font(.system(size: 10)).foregroundStyle(.secondary) }
                    if !e.notion.isEmpty { Text(e.notion).font(.system(size: 11)).foregroundStyle(.secondary) }
                    Spacer()
                    Text(e.date.isEmpty ? e.lastSeen : e.date).font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if !e.question.isEmpty { Text(e.question).font(.system(size: 12, weight: .medium)) }
                if !e.given.isEmpty { Text("Donné : \(e.given)").font(.system(size: 11)).foregroundStyle(.red) }
                if !e.expected.isEmpty { Text("Attendu : \(e.expected)").font(.system(size: 11)).foregroundStyle(.green) }
            }
            .padding(.vertical, 5)
        }
    }

    @ViewBuilder private var flashcardsSection: some View {
        sectionTitle("Flashcards")
        ForEach(ChapterDetailView.flashcards(of: chapter).prefix(200), id: \.self.frontHash) { card in
            VStack(alignment: .leading, spacing: 3) {
                Text("Q : \(J.str(card, "front"))").font(.system(size: 12, weight: .medium))
                if includeAnswers {
                    Text("R : \(J.str(card, "back"))").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.system(size: 11, weight: .heavy)).tracking(1.4)
            .foregroundStyle(paperAccent)
            .padding(.top, 8)
    }

    private func degreeLabel(_ d: String) -> String {
        d == "forte" ? "Forte" : d == "moyenne" ? "Moyenne" : "Légère"
    }
    private func degreeColor(_ d: String) -> Color {
        d == "forte" ? .red : d == "moyenne" ? .orange : .yellow
    }
}

private extension Dictionary where Key == String, Value == Any {
    var frontHash: Int { J.str(self, "front").hashValue }
}

// MARK: - Rendering

@MainActor
enum ChapterExporter {
    /// Renders the document to PNG image(s) and/or a paginated PDF.
    static func render(_ doc: ExportDocumentView, asPDF: Bool) async throws -> [URL] {
        let renderer = ImageRenderer(content: doc)
        renderer.scale = 2
        renderer.proposedSize = .init(width: 720, height: nil)
        guard let image = renderer.uiImage else { throw CocoaError(.coderInvalidValue) }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lumaris-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let slug = doc.exportTitle
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "-")
        let safeSlug = slug.isEmpty ? "chapitre" : slug

        if !asPDF {
            let url = dir.appendingPathComponent("\(safeSlug).png")
            try image.pngData()?.write(to: url)
            return [url]
        }

        // Slice the tall render into A4 pages.
        let pageSize = CGSize(width: 595, height: 842) // A4 pt
        let format = UIGraphicsPDFRendererFormat()
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)
        let url = dir.appendingPathComponent("\(safeSlug).pdf")
        try pdfRenderer.writePDF(to: url) { ctx in
            let imgSize = image.size
            let scale = pageSize.width / imgSize.width
            let totalHeight = imgSize.height * scale
            var offset: CGFloat = 0
            while offset < totalHeight {
                ctx.beginPage()
                let sliceHeight = min(pageSize.height, totalHeight - offset)
                // Source rect in image pixels.
                let srcH = sliceHeight / scale
                let srcY = offset / scale
                let cg = image.cgImage?.cropping(to: CGRect(x: 0, y: Int(srcY), width: image.cgImage!.width, height: min(Int(srcH), image.cgImage!.height - Int(srcY))))
                if let cg {
                    ctx.cgContext.draw(cg, in: CGRect(x: 0, y: 0, width: pageSize.width, height: sliceHeight))
                } else {
                    image.draw(in: CGRect(x: 0, y: 0, width: pageSize.width, height: sliceHeight), blendMode: .normal, alpha: 1)
                }
                offset += sliceHeight
            }
        }
        return [url]
    }
}
