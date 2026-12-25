import CraCore
import BlasKit
import SwiftUI
import UniformTypeIdentifiers

struct BlasSettingsView: View {
    @Environment(BlasFreshness.self) private var fresh
    @State private var stats: BlasStats?
    @State private var never = ""
    @State private var visitsOnly = ""
    @State private var everything = ""
    @State private var key = ""
    @State private var hasKey = BlasKey.saved != nil
    @State private var serverModels: [String] = []
    @State private var message = ""
    @State private var busy = false
    @Bindable private var service = BlasService.shared

    var body: some View {
        BlasColumn(crumbs: ["Settings"]) {
            BlasHeader(number: BlasPlace.of(.settings).number, kind: "Memory", title: "Settings", intro: "What is recorded, who answers, and what is kept.").padding(.bottom, -8)
            BlasSection(title: "Recording") {
                Toggle("Remember the pages I visit", isOn: $service.settings.recording)
                note("Everything is kept on this Mac, in \(service.paths.database.path). Incognito windows, sign-in pages and pages with a password field are never read.")
                HStack {
                    Button("Forget the Last Hour…") { BlasForget.since(Date().addingTimeInterval(-3600), named: "the last hour") }
                    Button("Forget Today…") { BlasForget.since(Calendar.current.startOfDay(for: Date()), named: "today") }
                }
            }
            BlasSection(title: "Sites") {
                note("One a line. A site covers its subdomains; =example.com is that host alone; example.com/path is that part of it.")
                HStack(alignment: .top, spacing: 14) {
                    sites("Never remember", $never)
                    sites("Visits only, no text", $visitsOnly)
                    sites("Always in full", $everything)
                }
                HStack {
                    Button("Save Sites") { saveSites() }.disabled(!sitesChanged)
                    if sitesChanged { note("Saving forgets what is kept from sites under Never.") }
                }
            }
            BlasSection(title: "Assistant") {
                Picker("Answers come from", selection: Binding(get: { service.providerKind }, set: { service.settings.provider = $0 })) {
                    ForEach(BlasSettings.Provider.allCases) { Text($0.name).tag($0) }
                }.fixedSize()
                switch service.providerKind {
                case .claudeCode:
                    note(ClaudeCodeProvider.find().map { "Uses \($0.path), signed in as you are in Terminal. Your question, the page and the pages found are sent to Anthropic." } ?? "Claude Code wasn't found. Install it from claude.com/code, or choose another model.")
                    Picker("Model", selection: $service.settings.claudeCodeModel) { Text("Its default").tag(""); ForEach(["opus", "sonnet", "haiku"], id: \.self) { Text($0.capitalized).tag($0) } }.fixedSize()
                    effort
                case .claudeAPI:
                    note("Billed to your Claude Console account. Your question, the page and the pages found are sent to Anthropic. The key is kept in your Keychain.")
                    HStack {
                        SecureField(hasKey ? "A key is saved" : "API key", text: $key).textFieldStyle(BlasField()).frame(maxWidth: 320)
                        Button("Save") { hasKey = BlasKey.save(key) && !key.isEmpty; key = "" }.disabled(key.isEmpty)
                        if hasKey { Button("Remove") { BlasKey.save(""); hasKey = false } }
                    }
                    Picker("Model", selection: $service.settings.claudeAPIModel) { ForEach(ClaudeAPIProvider.models, id: \.self) { Text($0).tag($0) } }.fixedSize()
                    effort
                case .onDevice: note("Apple's model. Nothing leaves this Mac. It is small: good for summaries, weaker at joining many pages.")
                case .chatServer:
                    TextField("Address", text: $service.settings.serverAddress).textFieldStyle(BlasField()).frame(maxWidth: 320)
                    HStack {
                        if serverModels.isEmpty { TextField("Model", text: $service.settings.serverModel).textFieldStyle(BlasField()).frame(maxWidth: 220) }
                        else { Picker("Model", selection: $service.settings.serverModel) { Text("Choose").tag(""); ForEach(serverModels, id: \.self) { Text($0).tag($0) } }.fixedSize() }
                        Button("Find Models") { findModels() }
                    }
                    note("Any server that speaks the OpenAI chat format. The default address is Ollama on this Mac.")
                }
            }
            BlasSection(title: "In the background") {
                Toggle("Summarize pages I read, and note who and what they are about", isOn: $service.settings.digests)
                Toggle("Write a journal entry for the day before", isOn: $service.settings.journal)
                Toggle("Read imported pages that have only a title", isOn: $service.settings.fillsIn)
                note("Asks each page's site for it again, a few pages at a time and without your cookies. Addresses that hold a key or a sign-in are left out. This one does use the network; it is off until you turn it on.")
                Toggle("Keep a backup of the last three days", isOn: $service.settings.backups)
                note("Summaries and the journal are written by the model on this Mac, after the keyboard has been still for a while. Nothing read is sent anywhere.")
            }
            BlasSection(title: "On pages") {
                Toggle("Mark the text I saved", isOn: $service.settings.marksPages)
                Toggle("Offer to continue a long page where I stopped", isOn: $service.settings.offersPlace)
                Toggle("Offer the kept text when a page is gone", isOn: $service.settings.helpsWhenGone)
                note("Select text and press ⌥⌘S to save it. Press the same keys on saved text to remove it. The Web Archive is asked for a page only when you press its button.")
            }
            BlasSection(title: "Command bar") { Toggle("Suggest remembered pages", isOn: $service.settings.suggestsInCommandBar) }
            BlasSection(title: "Import and export") {
                HStack {
                    Button("Import Pages…") { importPages() }
                    Button("Export as Markdown…") { export() }
                    if busy { ProgressView().controlSize(.small) }
                }.disabled(busy)
                note(message.isEmpty ? "Imports a file of JSON lines with a url on each. Exports a folder of linked Markdown files that Obsidian can open." : message)
            }
            BlasSection(title: "Other assistants") {
                note("Any assistant that speaks MCP can look things up in your memory, whether or not the browser is open. For Claude Code, run this in Terminal:")
                HStack(alignment: .top) {
                    Text(mcpCommand).font(BlasType.code(BlasLook.Size.code)).textSelection(.enabled).padding(10).background(.blas(.surface)).overlay { Rectangle().strokeBorder(.blas(.rule), lineWidth: 1) }
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(mcpCommand, forType: .string) } label: { Image(systemName: "doc.on.doc") }.help("Copy").accessibilityLabel("Copy Command")
                }
            }
            if let stats {
                BlasSection(title: "Recorded so far") {
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                        line("Pages", "\(stats.pages.formatted()), \(stats.read.formatted()) with their text")
                        line("Visits", "\(stats.visits.formatted()), \(BlasText.time(stats.seconds)) of reading")
                        line("Names", "\(stats.entities.formatted()) on \(stats.mentions.formatted()) mentions")
                        line("Searches and notes", "\(stats.searches.formatted()) and \(stats.notes.formatted())")
                        if stats.waitingToEmbed > 0 { line("Waiting to be linked", stats.waitingToEmbed.formatted()) }
                        line("On disk", ByteCountFormatter.string(fromByteCount: Int64(stats.bytes), countStyle: .file))
                    }.font(.system(size: BlasLook.Size.body))
                }
            }
        }
        .buttonStyle(BlasButton())
        .onAppear(perform: loadSites)
        .task(id: fresh.revision) { stats = try? await service.reader?.stats() }
    }

    private var effort: some View {
        HStack(spacing: 10) {
            Text("Effort")
            BlasChoice(name: "Effort", options: ["low", "medium", "high"].map { ($0, $0.capitalized) }, picked: $service.settings.effort)
        }
    }
    private func note(_ text: String) -> some View { Text(text).font(.system(size: BlasLook.Size.note)).foregroundStyle(.blas(.muted)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
    private func line(_ name: String, _ value: String) -> some View { GridRow { Text(name).foregroundStyle(.blas(.muted)); Text(value).monospacedDigit() } }
    private func sites(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            BlasLabel(title, tone: .ink)
            TextEditor(text: text).font(BlasType.code(BlasLook.Size.code)).frame(height: 130).scrollContentBackground(.hidden).padding(6).blasField().accessibilityLabel(title)
        }
    }

    private static func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var sitesChanged: Bool { Self.lines(never) != service.rules.never || Self.lines(visitsOnly) != service.rules.visitsOnly || Self.lines(everything) != service.rules.everything }
    private func loadSites() {
        never = service.rules.never.joined(separator: "\n")
        visitsOnly = service.rules.visitsOnly.joined(separator: "\n")
        everything = service.rules.everything.joined(separator: "\n")
    }
    private func saveSites() {
        let added = Set(Self.lines(never)).subtracting(service.rules.never)
        if !added.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Forget what is kept from \(added.count == 1 ? added.first! : "\(added.count) sites")?"
            alert.informativeText = "Their pages, visits and notes will be deleted, and new visits won't be kept. The deletion can't be undone."
            alert.addButton(withTitle: "Save and Forget").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        var rules = service.rules
        (rules.never, rules.visitsOnly, rules.everything) = (Self.lines(never), Self.lines(visitsOnly), Self.lines(everything))
        service.setRules(rules)
        loadSites()
    }

    private func findModels() {
        guard let base = URL(string: service.settings.serverAddress) else { return }
        Task {
            do { serverModels = try await ChatServerProvider(base: base, model: "").models() } catch { message = "No server answered at \(base.absoluteString)." }
            if serverModels.count == 1 { service.settings.serverModel = serverModels[0] }
        }
    }

    private func importPages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "jsonl") ?? .data, .json, .plainText]
        guard panel.runModal() == .OK, let file = panel.url, let store = service.store else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await store.bring(file: file, from: "import")
                message = "\(result.added.formatted()) pages added, \(result.known.formatted()) already known, \(result.searches.formatted()) searches, \(result.keptOut.formatted()) kept out by your rules."
            } catch { message = "The file can't be read. (\(error.localizedDescription))" }
            service.changed()
        }
    }

    private func export() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
        panel.prompt = "Export Here"
        guard panel.runModal() == .OK, let folder = panel.url, let reader = service.reader else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await MarkdownExport.write(reader, to: folder.appendingPathComponent("Blas"))
                message = "\(result.pages) pages, \(result.entities) names and \(result.days) days written to \(folder.appendingPathComponent("Blas").path)."
            } catch { message = "The export stopped. (\(error.localizedDescription))" }
        }
    }

    private var mcpCommand: String {
        let command = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("blas").path ?? "blas"
        return "claude mcp add --scope user blas -- '\(command)' mcp --data '\(service.paths.folder.path)'"
    }
}
