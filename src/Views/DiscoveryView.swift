import SwiftUI

/// Same offline catalogue as the public website. No session or API is used.
struct DiscoveryView: View {
    private let presentationOnly: Bool

    init(presentationOnly: Bool = false) {
        self.presentationOnly = presentationOnly
    }

    private struct SectionData: Decodable, Identifiable {
        let title: String
        let icon: String
        let intro: String
        let category: String
        let items: [[String]]
        var id: String { title }
        var symbol: String {
            switch icon {
            case "calendar": "calendar"
            case "book": "book"
            case "school": "graduationcap"
            case "cards": "rectangle.stack"
            case "settings": "slider.horizontal.3"
            case "phone": "iphone"
            case "folder": "folder"
            default: "sparkles"
            }
        }
    }

    private static let categories = ["Gérer mes études", "Apprendre et réviser", "Outils", "Méthodes de révision"]

    private static let guide: [SectionData] = {
        guard let url = Bundle.main.url(forResource: "Guide", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SectionData].self, from: data)) ?? []
    }()

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var expanded = Set<String>()

    private var matching: [SectionData] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.guide.compactMap { section in
            if query.isEmpty || (section.title + " " + section.intro).localizedStandardContains(query) {
                return section
            }
            let items = section.items.filter { $0.joined(separator: " ").localizedStandardContains(query) }
            return items.isEmpty ? nil : SectionData(title: section.title, icon: section.icon,
                                                       intro: section.intro, category: section.category, items: items)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty {
                    Section {
                        Text("Lumaris réunit devoirs, planning, cours, révisions et assistant IA dans une seule app.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        SampleWorkspace()
                            .listRowBackground(Color.indigo.opacity(0.25))
                        LumaQuizJoinButton {
                            Label("Rejoindre un LumaQuiz", systemImage: "trophy")
                        }
                    } footer: {
                        Text("Les outils disponibles dépendent de l’appareil et des services associés. La participation à un quiz est ouverte sans compte.")
                    }
                    if presentationOnly {
                        Section {
                            Link(destination: URL(string: "https://lumaris.fr.eu.org/pro")!) {
                                VStack(alignment: .leading, spacing: 9) {
                                    HStack {
                                        Label("Lumaris Pro", systemImage: "sparkles")
                                            .font(.headline.weight(.bold))
                                        Spacer(minLength: 8)
                                        Text("99 € / an")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.mint)
                                    }
                                    Text("Luma à la voix, les outils IA des chapitres, la synthèse globale et ÉcoleDirecte.")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Text("14 jours offerts à la création d’un compte · renouvellement manuel")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Label("Découvrir la formule", systemImage: "arrow.up.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.mint)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.mint.opacity(0.08))
                        }
                    }
                }
                let results = matching
                if results.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                ForEach(Self.categories, id: \.self) { category in
                    let sections = results.filter { $0.category == category }
                    if !sections.isEmpty {
                        Section(category) {
                            ForEach(sections) { section in
                                DisclosureGroup(isExpanded: Binding(
                                    get: { expanded.contains(section.id) },
                                    set: { open in
                                        if open { expanded.insert(section.id) }
                                        else { expanded.remove(section.id) }
                                    }
                                )) {
                                    ForEach(section.items, id: \.self) { item in
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(item.first ?? "").font(.headline)
                                            Text(item.last ?? "").foregroundStyle(.secondary)
                                        }.padding(.vertical, 6)
                                    }
                                } label: {
                                    Label(section.title, systemImage: section.symbol)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Découvrir Lumaris")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Cours, fichiers, Leitner…")
            .onChange(of: search) {
                expanded = search.isEmpty ? [] : Set(matching.map(\.id))
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .tint(AppTheme.uiAccent)
        .preferredColorScheme(.dark)
    }
}

/// Only local examples. The demo never reads a student's workspace.
private struct SampleWorkspace: View {
    private enum Tool: String, CaseIterable {
        case agenda = "Ma journée", lesson = "Cours", cards = "Flashcards", quiz = "LumaQuiz", grades = "Notes"
        var symbol: String {
            switch self {
            case .agenda: "calendar"
            case .lesson: "book"
            case .cards: "rectangle.stack"
            case .quiz: "trophy"
            case .grades: "graduationcap"
            }
        }
    }

    @State private var tool = Tool.agenda
    @State private var done: Set<Int> = [0]
    @State private var answer = false
    @State private var selected: String?
    @State private var mark = 18.0
    private let tasks = ["Terminer les exercices 4 et 5", "Revoir la photosynthèse", "Préparer le plan de la dissertation"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Démo · Données d’exemple").font(.caption.bold()).foregroundStyle(.mint)
            HStack(spacing: 4) {
                ForEach(Tool.allCases, id: \.self) { item in
                    Button { tool = item } label: {
                        Image(systemName: item.symbol)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(item == tool ? Color.indigo : Color.clear, in: .rect(cornerRadius: 12))
                    }
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(item == tool ? .isSelected : [])
                }
            }
            Text(tool.rawValue).font(.headline)
            switch tool {
            case .agenda:
                ProgressView(value: Double(done.count), total: Double(tasks.count))
                    .accessibilityLabel("Tâches terminées")
                ForEach(tasks.indices, id: \.self) { index in
                    Button {
                        if !done.insert(index).inserted { done.remove(index) }
                    } label: {
                        Label(tasks[index], systemImage: done.contains(index) ? "checkmark.circle.fill" : "circle")
                            .strikethrough(done.contains(index))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityValue(done.contains(index) ? "Terminée" : "À faire")
                }
            case .lesson:
                Text("La photosynthèse").font(.title3.bold())
                Text("Les plantes captent la lumière grâce à la chlorophylle. Dans les chloroplastes, cette énergie permet de fabriquer du glucose à partir d’eau et de dioxyde de carbone.")
                Button("Réviser avec une flashcard") { tool = .cards }.foregroundStyle(.mint)
            case .cards:
                Text(answer ? "La chlorophylle." : "Quel pigment capte la lumière pendant la photosynthèse ?")
                    .font(.title3.bold())
                Button { answer.toggle() } label: {
                    Label(answer ? "Revoir la question" : "Afficher la réponse", systemImage: "arrow.triangle.2.circlepath")
                }.foregroundStyle(.mint)
            case .quiz:
                Text("Quel gaz la plante libère-t-elle pendant la photosynthèse ?")
                ForEach(["Du diazote", "Du dioxygène", "Du méthane"], id: \.self) { option in
                    Button { selected = option } label: {
                        Label(option, systemImage: selected == option ? "checkmark.circle.fill" : "circle")
                    }
                }
                if let selected {
                    Text(selected == "Du dioxygène" ? "Bravo ! La plante libère du dioxygène." : "Essayez encore.")
                        .foregroundStyle(selected == "Du dioxygène" ? Color.mint : Color.orange)
                }
            case .grades:
                Text("Vous avez obtenu 14 et 16 sur 20 en SVT. Essayez une troisième note de même coefficient.")
                Text("Prochaine note · " + mark.formatted() + " / 20")
                Slider(value: $mark, in: 0...20, step: 0.5)
                    .accessibilityLabel("Prochaine note").accessibilityValue(mark.formatted())
                Text("Moyenne · " + ((30 + mark) / 3).formatted(.number.precision(.fractionLength(0...2))) + " / 20")
                    .font(.headline.monospacedDigit()).foregroundStyle(.mint)
            }
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
        .padding(.vertical, 8)
    }
}
