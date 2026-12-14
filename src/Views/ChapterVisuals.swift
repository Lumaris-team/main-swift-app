import SwiftUI

// Chapter visuals — mind_card (JSON mind map) + diagram (animated schema).
// Both stored as JSON TEXT on chapters.mind_card / chapters.diagram.
// Inner text uses the course markup contract via MarkdownText.

extension Color {
    init?(hex: String) {
        var h = hex.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt64(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum VisualStyle {
    static let palette: [String: Color] = [
        "cyan": Color(red: 0.55, green: 0.925, blue: 1.0),
        "violet": Color(red: 0.65, green: 0.54, blue: 0.98),
        "blue": Color(red: 0.42, green: 0.66, blue: 1.0),
        "green": Color(red: 0.43, green: 0.91, blue: 0.63),
        "orange": Color(red: 0.98, green: 0.57, blue: 0.24),
        "pink": Color(red: 0.96, green: 0.45, blue: 0.71),
        "gray": Color(red: 0.60, green: 0.60, blue: 0.65),
        "red": Color(red: 0.98, green: 0.44, blue: 0.52),
        "yellow": Color(red: 0.98, green: 0.8, blue: 0.33),
        "teal": Color(red: 0.18, green: 0.83, blue: 0.75),
    ]

    static func color(_ v: String, fallback: Color = Color(red: 0.55, green: 0.925, blue: 1.0)) -> Color {
        let s = v.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#"), let c = Color(hex: s) { return c }
        return palette[s.lowercased()] ?? fallback
    }

    static func fillAlpha(_ v: String) -> Double {
        switch v.lowercased() {
        case "solid": return 0.20
        case "none": return 0.05
        default: return 0.11
        }
    }

    static func borderStyle(_ v: String) -> (isDashed: Bool, isDotted: Bool, none: Bool) {
        switch v.lowercased() {
        case "dashed": return (true, false, false)
        case "dotted": return (false, true, false)
        case "none": return (false, false, true)
        default: return (false, false, false)
        }
    }
}

// MARK: - Mind map (layout radial « cercle de rayon »)

/// Nœud positionné par le layout radial.
private struct MMNode {
    var node: [String: Any]
    var path: String
    var parent: String?
    var children: [String] = []
    var links: [(from: String, to: String, label: String, arrow: String)] = []
    var x: CGFloat = 0, y: CGFloat = 0
    var angle: CGFloat = 0
    var depth: Int = 0
    var rho: CGFloat = 0
    var ringR: CGFloat = 0
}

/// Layout radial : chaque bloc est le centre de son cercle — ses annexes
/// sont toutes à la même distance (rayon r) et également espacées. r est
/// calculé pour que les disques « rayons invisibles » ρ des sous-arbres
/// ne se superposent jamais (miroir de mmRadialPositions côté web).
private struct MindMapLayout {
    static let nodeW: CGFloat = 190
    static let nodeGap: CGFloat = 34

    var nodes: [String: MMNode] = [:]
    var order: [String] = []
    var treeEdges: [(String, String)] = []
    var linkEdges: [(String, String, String)] = [] // from, to, label
    var size: CGFloat = 0
    var center: CGFloat = 0
    private let measured: [String: CGSize]

    init(spec: [String: Any], measured: [String: CGSize] = [:]) {
        self.measured = measured
        buildTree(spec, path: "0", parent: nil, depth: 0)
        measure("0")
        place("0", x: 0, y: 0, angle: -.pi / 2)
        var maxExtent: CGFloat = 0
        for n in nodes.values {
            maxExtent = max(maxExtent, (n.x * n.x + n.y * n.y).squareRoot() + n.rho)
        }
        size = (2 * (maxExtent + 60)).rounded(.up)
        center = size / 2
        for path in nodes.keys {
            nodes[path]?.x += center
            nodes[path]?.y += center
        }
    }

    private func kids(_ n: [String: Any]) -> [[String: Any]] { J.array(n["children"] as Any) }

    private mutating func buildTree(_ n: [String: Any], path: String, parent: String?, depth: Int) {
        var node = MMNode(node: n, path: path, parent: parent, depth: depth)
        let children = kids(n)
        node.children = children.indices.map { "\(path).\($0)" }
        // Liens internes : from/to = index d'un enfant du même nœud.
        for l in J.array(n["links"] as Any) {
            let fi = J.int(l, "from"), ti = J.int(l, "to")
            guard children.indices.contains(fi), children.indices.contains(ti) else { continue }
            let f = "\(path).\(fi)", t = "\(path).\(ti)"
            node.links.append((f, t, J.str(l, "label"), J.str(l, "arrow")))
            linkEdges.append((f, t, J.str(l, "label")))
        }
        nodes[path] = node
        order.append(path)
        for (i, c) in children.enumerated() {
            let cp = "\(path).\(i)"
            buildTree(c, path: cp, parent: path, depth: depth + 1)
            treeEdges.append((path, cp))
        }
    }

    // MARK: estimations de taille (miroir web mmEstHeight/mmEstWidth)

    static func estHeight(_ n: [String: Any]) -> CGFloat {
        let title = J.str(n, "title")
        let text = J.str(n, "text").replacingOccurrences(of: "[#*`>_~\\[\\]()|:-]", with: " ", options: .regularExpression)
        let links = J.array(n["links"] as Any)
        var h: CGFloat = 18
        if !title.trimmingCharacters(in: .whitespaces).isEmpty {
            h += CGFloat(min(3, Int(ceil(Double(title.trimmingCharacters(in: .whitespaces).count) / 26.0)))) * 15 + 3
        }
        if !text.trimmingCharacters(in: .whitespaces).isEmpty {
            h += CGFloat(min(16, Int(ceil(Double(text.trimmingCharacters(in: .whitespaces).count) / 30.0)))) * 15.5 + 6
        }
        if !links.isEmpty {
            h += CGFloat(min(4, Int(ceil(Double(links.count) / 2.0)))) * 19 + 8
        }
        return min(h, 260)
    }

    static func estWidth(_ n: [String: Any]) -> CGFloat {
        if J.str(n, "type") != "leaf" { return nodeW }
        let text = J.str(n, "text")
        let chars = max(J.str(n, "title").count, text.count)
        return min(280, max(90, 30 + CGFloat(chars) * 6))
    }

    static func footprint(_ n: [String: Any], measured: CGSize? = nil) -> CGFloat {
        // Tailles réelles mesurées prioritaires : une carte plus grande que
        // l'estimation ne doit jamais chevaucher sa voisine (texte caché).
        if let m = measured, m.width > 0, m.height > 0 {
            return max(m.width, m.height) / 2 + 6
        }
        return max(estWidth(n), estHeight(n)) / 2
    }

    // MARK: mesure ρ + rayon du cercle (post-ordre)

    @discardableResult
    private mutating func measure(_ path: String) -> CGFloat {
        guard let node = nodes[path] else { return 0 }
        let selfFp = Self.footprint(node.node, measured: measured[path])
        if node.children.isEmpty {
            nodes[path]?.rho = selfFp
            nodes[path]?.ringR = 0
            return selfFp
        }
        let childRho = node.children.map { measure($0) }
        let n = childRho.count
        let maxChildRho = childRho.max() ?? 0
        var r = selfFp + maxChildRho + Self.nodeGap
        if n > 1 {
            for i in 0..<n {
                for j in (i + 1)..<n {
                    let dth = 2 * .pi * CGFloat(j - i) / CGFloat(n)
                    let sinHalf = sin(dth / 2)
                    if sinHalf < 1e-4 { continue }
                    r = max(r, (childRho[i] + childRho[j] + Self.nodeGap) / (2 * sinHalf))
                }
            }
        }
        nodes[path]?.ringR = r
        let total = max(selfFp, r + maxChildRho)
        nodes[path]?.rho = total
        return total
    }

    // MARK: placement (pré-ordre)

    private mutating func place(_ path: String, x: CGFloat, y: CGFloat, angle: CGFloat) {
        guard let node = nodes[path] else { return }
        nodes[path]?.x = x
        nodes[path]?.y = y
        nodes[path]?.angle = angle
        let kids = node.children
        guard !kids.isEmpty else { return }
        let r = node.ringR
        let n = kids.count
        for (i, cp) in kids.enumerated() {
            let a = n == 1 ? angle : angle + 2 * .pi * CGFloat(i) / CGFloat(n)
            place(cp, x: x + r * cos(a), y: y + r * sin(a), angle: a)
        }
    }
}

/// Preference-key rapportant la taille réelle de chaque carte — le layout
/// l'utilise pour recalculer les rayons invisibles sans jamais superposer.
private struct MMNodeSizeKey: PreferenceKey {
    static var defaultValue: [String: CGSize] = [:]
    static func reduce(value: inout [String: CGSize], nextValue: () -> [String: CGSize]) {
        value.merge(nextValue()) { $1 }
    }
}

struct MindMapView: View {
    let spec: [String: Any]
    @State private var measured: [String: CGSize] = [:]

    private var layout: MindMapLayout { MindMapLayout(spec: spec, measured: measured) }

    var body: some View {
        let lay = layout
        ScrollView([.horizontal, .vertical]) {
            ZStack {
                // Arêtes sous les nœuds — les cartes les masquent au centre.
                Canvas { ctx, _ in
                    for (from, to) in lay.treeEdges {
                        guard let a = lay.nodes[from], let b = lay.nodes[to] else { continue }
                        var p = Path()
                        p.move(to: CGPoint(x: a.x, y: a.y))
                        let mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2
                        p.addQuadCurve(to: CGPoint(x: b.x, y: b.y),
                                       control: CGPoint(x: mx, y: my))
                        ctx.stroke(p, with: .color(edgeColor(a.node)), lineWidth: 1.6)
                    }
                    for (from, to, _) in lay.linkEdges {
                        guard let a = lay.nodes[from], let b = lay.nodes[to] else { continue }
                        var p = Path()
                        p.move(to: CGPoint(x: a.x, y: a.y))
                        p.addLine(to: CGPoint(x: b.x, y: b.y))
                        ctx.stroke(p, with: .color(Color.orange.opacity(0.6)),
                                   style: StrokeStyle(lineWidth: 1.4, dash: [5, 4]))
                    }
                }
                ForEach(lay.order, id: \.self) { path in
                    if let n = lay.nodes[path] {
                        MindMapCard(node: n.node)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(key: MMNodeSizeKey.self, value: [path: geo.size])
                                }
                            )
                            .position(x: n.x, y: n.y)
                    }
                }
            }
            .frame(width: lay.size, height: lay.size)
        }
        .onPreferenceChange(MMNodeSizeKey.self) { new in
            if new != measured { measured = new }
        }
    }

    private func edgeColor(_ n: [String: Any]) -> Color {
        VisualStyle.color(J.str(n, "color"), fallback: J.str(n, "type") == "root"
            ? VisualStyle.palette["cyan"]! : VisualStyle.palette["violet"]!).opacity(0.55)
    }
}

/// Carte d'un nœud de la carte mentale (même style que l'ancien arbre).
private struct MindMapCard: View {
    let node: [String: Any]

    private func kids(_ n: [String: Any]) -> [[String: Any]] { J.array(n["children"] as Any) }

    var body: some View {
        let children = kids(node)
        let color = VisualStyle.color(J.str(node, "color"), fallback: J.str(node, "type") == "root" ? VisualStyle.palette["cyan"]! : VisualStyle.palette["violet"]!)
        let border = VisualStyle.borderStyle(J.str(node, "border"))
        let links = J.array(node["links"] as Any)
        let type = J.str(node, "type")
        let title = J.str(node, "title")
        let text = J.str(node, "text")
        let fill = VisualStyle.fillAlpha(J.str(node, "fill"))
        let isRoot = type == "root"
        let isLeaf = type == "leaf"

        VStack(alignment: .leading, spacing: 3) {
            if !title.isEmpty {
                Text(title)
                    .font(isRoot ? .headline : (isLeaf ? .subheadline.weight(.semibold) : .subheadline.weight(.bold)))
                    .foregroundStyle(.primary)
            }
            if !text.isEmpty {
                MarkdownText(text: text, accent: color, font: .caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !links.isEmpty {
                linkChips(links, children: children)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isLeaf ? 5 : 8)
        .frame(minWidth: isLeaf ? 90 : 150, maxWidth: 260, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: isLeaf ? 999 : (type == "frame" ? 18 : 13))
                .fill(color.opacity(fill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: isLeaf ? 999 : (type == "frame" ? 18 : 13))
                .strokeBorder(
                    border.none ? .clear : color.opacity(0.9),
                    style: StrokeStyle(lineWidth: isRoot ? 2 : 1.4, dash: border.isDashed ? [6, 4] : (border.isDotted ? [2, 3] : []))
                )
        )
    }

    private func linkChips(_ links: [[String: Any]], children: [[String: Any]]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(links.enumerated()), id: \.offset) { _, l in
                let from = J.int(l, "from"), to = J.int(l, "to")
                let ft = from >= 0 && from < children.count ? J.str(children[from], "title") : "#\(from)"
                let tt = to >= 0 && to < children.count ? J.str(children[to], "title") : "#\(to)"
                let arrow = ["back": "⇠", "both": "⇄", "none": "—"][J.str(l, "arrow")] ?? "→"
                let label = J.str(l, "label")
                Text("\(arrow) \(label.isEmpty ? "\(ft) → \(tt)" : label)")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(red: 0.98, green: 0.57, blue: 0.24))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color.orange.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.8))
            }
        }
    }
}

// MARK: - Animated diagram (normalized coords, animated edges, tags)

struct ChapterDiagramView: View {
    let spec: [String: Any]
    @State private var appeared = false

    // Alignement léger (miroir web) : grille ~2 % + fusion des bords
    // quasi-alignés (<1,4 %) pour des rangées/colonnes nettes.
    private func nodes() -> [[String: Any]] {
        var ns = J.array(spec["nodes"] as Any)
        guard !ns.isEmpty else { return ns }
        func unit(_ n: [String: Any], _ k: String) -> Double {
            var v = Double(J.str(n, k)) ?? 0
            if v > 1.5 { v /= 100 }
            return min(1, max(0, v))
        }
        func snap(_ v: Double, _ s: Double) -> Double { (v / s).rounded() * s }
        for i in ns.indices {
            let x = snap(unit(ns[i], "x"), 0.02), y = snap(unit(ns[i], "y"), 0.02)
            let w = max(0.04, snap(unit(ns[i], "w"), 0.04)), h = max(0.04, snap(unit(ns[i], "h"), 0.04))
            ns[i]["x"] = x; ns[i]["y"] = y
            ns[i]["w"] = min(w, 1 - x); ns[i]["h"] = min(h, 1 - y)
        }
        func mergeAxis(_ key: String, tol: Double = 0.014) {
            let order = ns.indices.sorted { unit(ns[$0], key) < unit(ns[$1], key) }
            var i = 0
            while i < order.count {
                var j = i + 1, sum = unit(ns[order[i]], key), cnt = 1
                while j < order.count {
                    let prev = unit(ns[order[j - 1]], key), v = unit(ns[order[j]], key)
                    if v - prev <= tol { sum += v; cnt += 1; j += 1 } else { break }
                }
                if cnt > 1 {
                    let avg = sum / Double(cnt)
                    for k in i..<j { ns[order[k]][key] = avg }
                }
                i = j
            }
        }
        mergeAxis("y"); mergeAxis("x")
        return ns
    }
    private func edges() -> [[String: Any]] { J.array(spec["edges"] as Any) }
    private func labels() -> [[String: Any]] { J.array(spec["labels"] as Any) }

    private func unitCoord(_ raw: String) -> CGFloat {
        var v = Double(raw) ?? 0
        if v > 1.5 { v /= 100 }
        v = min(1, max(0, v))
        return CGFloat((v / 0.02).rounded() * 0.02)
    }

    var body: some View {
        GeometryReader { geo in
            let W = geo.size.width, H = geo.size.height
            ZStack {
                // edges first (under nodes)
                ForEach(Array(edges().enumerated()), id: \.offset) { idx, e in
                    edgePath(e, W: W, H: H)
                        .trim(from: 0, to: appeared ? 1 : 0)
                        .stroke(edgeColor(e), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: isFlow(e) ? [7, 6] : []))
                        .opacity(appeared ? 1 : 0)
                        .animation(.easeOut(duration: 0.5).delay(0.4 + Double(idx) * 0.15), value: appeared)
                }
                // edge labels
                ForEach(Array(edges().enumerated()), id: \.offset) { _, e in
                    if !J.str(e, "label").isEmpty, let p = edgeLabelPoint(e, W: W, H: H) {
                        Text(J.str(e, "label"))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .position(p)
                            .opacity(appeared ? 1 : 0)
                    }
                }
                // nodes
                ForEach(Array(nodes().enumerated()), id: \.offset) { idx, n in
                    nodeView(n, W: W, H: H)
                        .position(nodeCenter(n, W: W, H: H))
                        .opacity(appeared ? 1 : 0)
                        .scaleEffect(appeared ? 1 : 0.85)
                        .animation(.spring(response: 0.5, dampingFraction: 0.75).delay(Double(idx) * 0.12), value: appeared)
                }
                // floating labels
                ForEach(Array(labels().enumerated()), id: \.offset) { _, l in
                    floatingLabel(l)
                        .position(x: unitCoord(J.str(l, "x")) * W,
                                  y: unitCoord(J.str(l, "y")) * H)
                        .opacity(appeared ? 1 : 0)
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .onAppear {
            withAnimation { appeared = true }
        }
    }

    private var aspect: CGFloat {
        let w = Double(J.str(spec, "width")) ?? 0, h = Double(J.str(spec, "height")) ?? 0
        guard w > 0, h > 0 else { return 1000.0 / 640.0 }
        return CGFloat(w / h)
    }

    // MARK: geometry helpers — normalized 0..1 → points

    private func rect(_ n: [String: Any], W: CGFloat, H: CGFloat) -> CGRect {
        let x = CGFloat(Double(J.str(n, "x")) ?? 0) * W
        let y = CGFloat(Double(J.str(n, "y")) ?? 0) * H
        let w = max(20, CGFloat(Double(J.str(n, "w")) ?? 0.2) * W)
        let h = max(16, CGFloat(Double(J.str(n, "h")) ?? 0.1) * H)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func nodeCenter(_ n: [String: Any], W: CGFloat, H: CGFloat) -> CGPoint {
        let r = rect(n, W: W, H: H)
        return CGPoint(x: r.midX, y: r.midY)
    }

    private func nodeMap() -> [String: [String: Any]] {
        var m: [String: [String: Any]] = [:]
        for n in nodes() { let id = J.str(n, "id"); if !id.isEmpty { m[id] = n } }
        return m
    }

    private func anchor(_ n: [String: Any], side: String, W: CGFloat, H: CGFloat) -> CGPoint {
        let r = rect(n, W: W, H: H)
        switch side {
        case "top": return CGPoint(x: r.midX, y: r.minY)
        case "bottom": return CGPoint(x: r.midX, y: r.maxY)
        case "left": return CGPoint(x: r.minX, y: r.midY)
        default: return CGPoint(x: r.maxX, y: r.midY)
        }
    }

    private func isFlow(_ e: [String: Any]) -> Bool { J.bool(e, "animated") }

    private func edgePoints(_ e: [String: Any], W: CGFloat, H: CGFloat) -> (CGPoint, CGPoint, String)? {
        let map = nodeMap()
        guard let a = map[J.str(e, "from")], let b = map[J.str(e, "to")] else { return nil }
        let ac = nodeCenter(a, W: W, H: H), bc = nodeCenter(b, W: W, H: H)
        let dx = bc.x - ac.x, dy = bc.y - ac.y
        let aSide = abs(dx) > abs(dy) ? (dx > 0 ? "right" : "left") : (dy > 0 ? "bottom" : "top")
        let bSide = abs(dx) > abs(dy) ? (dx > 0 ? "left" : "right") : (dy > 0 ? "top" : "bottom")
        return (anchor(a, side: aSide, W: W, H: H), anchor(b, side: bSide, W: W, H: H), J.str(e, "style"))
    }

    private func edgePath(_ e: [String: Any], W: CGFloat, H: CGFloat) -> Path {
        var path = Path()
        guard let (pa, pb, style) = edgePoints(e, W: W, H: H) else { return path }
        if style == "straight" {
            path.move(to: pa); path.addLine(to: pb)
        } else if style == "orthogonal" {
            let mx = (pa.x + pb.x) / 2
            path.move(to: pa); path.addLine(to: CGPoint(x: mx, y: pa.y))
            path.addLine(to: CGPoint(x: mx, y: pb.y)); path.addLine(to: pb)
        } else {
            let dist = hypot(pb.x - pa.x, pb.y - pa.y)
            let k = min(60, dist * 0.25)
            let c1 = CGPoint(x: pa.x + (pb.x - pa.x) * 0.4, y: pa.y + (pb.y >= pa.y ? k : -k))
            let c2 = CGPoint(x: pa.x + (pb.x - pa.x) * 0.6, y: pb.y + (pb.y >= pa.y ? -k : k))
            path.move(to: pa)
            path.addCurve(to: pb, control1: c1, control2: c2)
        }
        return path
    }

    private func edgeLabelPoint(_ e: [String: Any], W: CGFloat, H: CGFloat) -> CGPoint? {
        guard let (pa, pb, _) = edgePoints(e, W: W, H: H) else { return nil }
        return CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2 - 8)
    }

    private func edgeColor(_ e: [String: Any]) -> Color {
        VisualStyle.color(J.str(e, "color"))
    }

    // MARK: node rendering

    @ViewBuilder
    private func nodeView(_ n: [String: Any], W: CGFloat, H: CGFloat) -> some View {
        let r = rect(n, W: W, H: H)
        let color = VisualStyle.color(J.str(n, "color"))
        let border = VisualStyle.borderStyle(J.str(n, "border"))
        let kind = J.str(n, "kind")
        let tag = J.str(n, "tag")
        let title = J.str(n, "title")
        let text = J.str(n, "text")
        let icon = J.str(n, "icon")

        ZStack {
            shapeView(kind: kind)
                .fill(color.opacity(VisualStyle.fillAlpha(J.str(n, "fill"))))
                .overlay(
                    shapeView(kind: kind)
                        .stroke(
                            border.none ? .clear : color.opacity(0.9),
                            style: StrokeStyle(lineWidth: 1.6, dash: border.isDashed ? [6, 4] : (border.isDotted ? [2, 3] : []))
                        )
                )
                .frame(width: r.width, height: r.height)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 4)

            VStack(spacing: 2) {
                if let sym = Self.iconSymbol(icon) {
                    Image(systemName: sym).font(.system(size: 13)).foregroundStyle(color)
                }
                if !title.isEmpty {
                    Text(title).font(.system(size: 10.5, weight: .bold)).foregroundStyle(.primary).multilineTextAlignment(.center)
                }
                if !text.isEmpty {
                    MarkdownText(text: text, accent: color, font: .system(size: 8.5))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(6)
            .frame(width: max(10, r.width - 10), height: max(10, r.height - 10))

            if !tag.isEmpty {
                Text(tag)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.6), lineWidth: 0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(3)
            }
        }
        .frame(width: r.width, height: r.height)
    }

    private func shapeView(kind: String) -> AnyShape {
        switch kind {
        case "circle": AnyShape(Ellipse())
        case "diamond": AnyShape(Diamond())
        case "pill": AnyShape(Capsule())
        default: AnyShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private struct Diamond: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
            return p
        }
    }

    static func iconSymbol(_ icon: String) -> String? {
        switch icon {
        case "book": return "book"
        case "bolt": return "bolt.fill"
        case "target": return "target"
        case "clock": return "clock"
        case "users": return "person.2"
        case "warning": return "exclamationmark.triangle"
        case "check": return "checkmark.circle"
        case "star": return "star"
        case "brain": return "brain"
        case "link": return "link"
        default: return nil
        }
    }

    private func floatingLabel(_ l: [String: Any]) -> some View {
        let color = VisualStyle.color(J.str(l, "color"))
        let style = J.str(l, "style")
        let tag = J.str(l, "tag")
        let text = J.str(l, "text")
        return VStack(spacing: 2) {
            if !tag.isEmpty {
                Text(tag).font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(color)
            }
            if !text.isEmpty {
                Text(text).font(.system(size: 9)).foregroundStyle(.primary).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(color.opacity(style == "banner" ? 0.2 : 0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(style == "tag" ? 0.8 : 0.7), style: StrokeStyle(lineWidth: 1.2, dash: style == "tag" ? [4, 3] : [])))
        .frame(maxWidth: 200)
    }
}

struct VisualsTab: Identifiable { let id: Int }

// MARK: - Entry points used by ChapterDetailView

struct ChapterVisualsSheet: View {
    let chapter: [String: Any]
    var initialTab: Int = 0
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Int

    private var mindSpec: [String: Any]? {
        guard let raw = J.optStr(chapter, "mind_card"),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    private var diagramSpec: [String: Any]? {
        guard let raw = J.optStr(chapter, "diagram"),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj
    }

    init(chapter: [String: Any], initialTab: Int = 0) {
        self.chapter = chapter
        self.initialTab = initialTab
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Visuel", selection: $tab) {
                    Text("Carte mentale").tag(0)
                    Text("Schéma").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()
                Group {
                    if tab == 0 {
                        if let spec = mindSpec { MindMapView(spec: spec) }
                        else { ContentUnavailableView("Pas encore de carte mentale", systemImage: "circle.hexagongrid", description: Text("Elle est générée avec le cours.")) }
                    } else {
                        if let spec = diagramSpec { ChapterDiagramView(spec: spec).padding() }
                        else { ContentUnavailableView("Pas encore de schéma", systemImage: "rectangle.on.rectangle", description: Text("Il est généré avec le cours.")) }
                    }
                }
            }
            .navigationTitle("Visuels — \(J.str(chapter, "lesson_name"))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { dismiss() } } }
        }
    }
}
