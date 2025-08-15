import SwiftUI

struct Note: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var body: String
    var date: Date
}

class NotesViewModel: ObservableObject {
    @Published var notes: [Note] = [] {
        didSet { saveNotes() }
    }
    private let notesKey = "userNotesArray"
    
    init() {
        loadNotes()
    }
    
    func addNote(title: String, body: String) {
        let note = Note(id: UUID(), title: title, body: body, date: Date())
        notes.insert(note, at: 0)
    }
    
    func updateNote(_ note: Note, title: String, body: String) {
        if let idx = notes.firstIndex(of: note) {
            notes[idx].title = title
            notes[idx].body = body
            notes[idx].date = Date()
        }
    }
    
    func deleteNote(at offsets: IndexSet) {
        notes.remove(atOffsets: offsets)
    }
    
    private func saveNotes() {
        if let data = try? JSONEncoder().encode(notes) {
            UserDefaults.standard.set(data, forKey: notesKey)
        }
    }
    
    private func loadNotes() {
        if let data = UserDefaults.standard.data(forKey: notesKey),
           let saved = try? JSONDecoder().decode([Note].self, from: data) {
            notes = saved
        }
    }
}

struct NotesView: View {
    @StateObject private var vm = NotesViewModel()
    @State private var showEditor = false
    @State private var editingNote: Note? = nil
    @State private var noteTitle: String = ""
    @State private var noteBody: String = ""
    
    var body: some View {
        NavigationView {
            List {
                ForEach(vm.notes) { note in
                    Button {
                        editingNote = note
                        noteTitle = note.title
                        noteBody = note.body
                        showEditor = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.title)
                                .font(.headline)
                                .lineLimit(1)
                            if !note.body.isEmpty {
                                Text(note.body)
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Text(formattedDate(note.date))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete(perform: vm.deleteNote)
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Noter")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        editingNote = nil
                        noteTitle = ""
                        noteBody = ""
                        showEditor = true
                    }) {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Tilføj note")
                }
            }
            .sheet(isPresented: $showEditor) {
                NavigationView {
                    VStack(alignment: .leading, spacing: 16) {
                        TextField("Titel", text: $noteTitle)
                            .font(.title2)
                            .padding(8)
                            .background(Color(.systemGray6))
                            .cornerRadius(8)
                        TextEditor(text: $noteBody)
                            .padding(8)
                            .background(Color(.systemGray6))
                            .cornerRadius(8)
                            .frame(minHeight: 180)
                        Spacer()
                    }
                    .padding()
                    .navigationTitle(editingNote == nil ? "Ny note" : "Rediger note")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Annuller") { showEditor = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Gem") {
                                let trimmedTitle = noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                let trimmedBody = noteBody.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmedTitle.isEmpty else { return }
                                if let note = editingNote {
                                    vm.updateNote(note, title: trimmedTitle, body: trimmedBody)
                                } else {
                                    vm.addNote(title: trimmedTitle, body: trimmedBody)
                                }
                                showEditor = false
                            }
                            .disabled(noteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
        }
    }
    
    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "da_DK")
        return formatter.string(from: date)
    }
}

struct NotesView_Previews: PreviewProvider {
    static var previews: some View {
        NotesView()
    }
}
