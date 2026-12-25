import AppKit
import BlasKit
import CraCore
import SwiftUI
import UniformTypeIdentifiers

/// All the layers on one sheet, to keep or to print: a layer for each month.
struct BlasPoster: View {
    let layers: [Layer]
    let showsNames: Bool
    static let size = CGSize(width: 1200, height: 1800)
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                BlasDrawing(art: BlasPicture.lockup, tone: .ink).frame(width: 210)
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(range).font(BlasType.slip(BlasLook.Size.posterText))
                    Text("\(layers.count) months").font(BlasType.slip(BlasLook.Size.posterText)).foregroundStyle(.blas(.muted))
                }
            }
            Text("Layers").font(BlasType.slip(BlasLook.Size.poster)).padding(.top, 46)
            Text("\(layers.reduce(0) { $0 + $1.new }.formatted()) pages").font(BlasType.slip(BlasLook.Size.day)).foregroundStyle(.blas(.muted)).padding(.top, 2)
            drawing.padding(.top, 34)
            BlasRule().padding(.top, 26)
            HStack(spacing: 0) {
                ForEach(BlasRock.allCases, id: \.self) { rock in
                    HStack(spacing: 11) { BlasRockSample(rock: rock, size: CGSize(width: 46, height: 28)); Text(rock.name).font(BlasType.slip(BlasLook.Size.intro)).fixedSize() }
                    if rock != BlasRock.allCases.last { Spacer(minLength: 0) }
                }
            }.padding(.top, 22)
        }
        .padding(76)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .foregroundStyle(.blas(.ink)).background(.blas(.canvas))
        .overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1).padding(30) }
    }

    private var range: String {
        guard let first = layers.last?.start, let last = layers.first?.start else { return "" }
        return "\(first.formatted(.dateTime.month(.wide).year())) to \(last.formatted(.dateTime.month(.wide).year()))"
    }

    private var drawing: some View {
        Canvas { context, size in
            let core = BlasCore(width: 440), top = core.sag + 4, room = size.height - top - core.sag - 8, left: CGFloat = 128
            // As thick as they have pages, and none too thin for its month.
            let least = min(30, room / CGFloat(max(1, layers.count)) * 0.6), parts = layers.map { pow(CGFloat($0.pages), 0.8) }, sum = max(1, parts.reduce(0, +))
            var y = top, inside = context
            inside.translateBy(x: left, y: 0)
            for (index, layer) in layers.enumerated() {
                let height = least + (room - least * CGFloat(layers.count)) * parts[index] / sum
                let under = index + 1 < layers.count ? BlasCoreDrawing.seed(layers[index + 1].start) : 1
                BlasCoreDrawing.draw(layer, core: core, top: y, height: height, under: under, isFirst: index == 0, picked: false, dark: scheme == .dark, in: inside)
                if index == 0 { BlasCoreDrawing.face(core, at: y, in: inside) }
                if index == layers.count - 1 { BlasCoreDrawing.floor(core, at: y + height, under: under, in: inside) }
                var leader = Path()
                leader.move(to: CGPoint(x: left + core.width, y: y)); leader.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(leader, with: .color(.blas(.rule)), lineWidth: 1)
                let isNewYear = index == 0 || BlasLayersView.year(layers[index - 1].start) != BlasLayersView.year(layer.start)
                context.draw(Self.text(layer.start.formatted(.dateTime.month(.abbreviated)), BlasType.slip(BlasLook.Size.intro), .muted), at: CGPoint(x: left - 18, y: y + 5), anchor: .topTrailing)
                if isNewYear { context.draw(Self.text(layer.start.formatted(.dateTime.year()), BlasType.slip(BlasLook.Size.posterText), .ink), at: CGPoint(x: 0, y: y + 2), anchor: .topLeading) }
                let column = left + core.width + 26
                context.draw(Self.text(layer.pages.formatted(), .system(size: BlasLook.Size.intro).monospacedDigit(), .muted), at: CGPoint(x: size.width, y: y + 6), anchor: .topTrailing)
                if showsNames, height >= 27 {
                    context.draw(Self.text(Self.fitted(layer.names.map(\.name), to: size.width - column - 70), .system(size: BlasLook.Size.intro), .ink), at: CGPoint(x: column, y: y + 6), anchor: .topLeading)
                }
                y += height
            }
        }
        .frame(maxHeight: .infinity)
    }

    private static func text(_ words: String, _ font: Font, _ tone: BlasLook.Tone) -> Text { Text(words).font(font).foregroundColor(.blas(tone)) }

    /// As many whole names as there is room for on one line.
    private static func fitted(_ names: [String], to width: CGFloat) -> String {
        let font = NSFont.systemFont(ofSize: BlasLook.Size.intro)
        var line = ""
        for name in names {
            let longer = line.isEmpty ? name : line + ", " + name
            if (longer as NSString).size(withAttributes: [.font: font]).width > width { continue }
            line = longer
        }
        return line
    }

    @MainActor static func png(_ layers: [Layer], names: Bool, dark: Bool) -> Data? {
        let renderer = ImageRenderer(content: BlasPoster(layers: layers, showsNames: names).environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    @MainActor static func save(_ layers: [Layer]) {
        let names = NSButton(checkboxWithTitle: "Include names", target: nil, action: nil), dark = NSButton(checkboxWithTitle: "Dark", target: nil, action: nil)
        names.state = .on
        dark.state = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .on : .off
        let row = NSStackView(views: [names, dark])
        row.spacing = 18
        row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Layers \(BlasReader.dayName(Date())).png"
        panel.allowedContentTypes = [.png]
        panel.accessoryView = row
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try png(layers, names: names.state == .on, dark: dark.state == .on)?.write(to: url) } catch { BlasService.shared.app?.main?.showToast("The picture can't be saved") }
    }
}
