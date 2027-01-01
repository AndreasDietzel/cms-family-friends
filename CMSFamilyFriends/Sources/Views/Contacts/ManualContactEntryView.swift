import SwiftUI
import SwiftData

/// Dialog zum Nachdokumentieren (oder Bearbeiten) eines manuellen Kontakts:
/// Datum (ohne Uhrzeit) und Medium frei wählbar, z.B. für Gespräche über ein anderes Telefon.
struct ManualContactEntryView: View {
    let contact: TrackedContact
    var editing: CommunicationEvent? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var day: Date
    @State private var channel: CommunicationChannel
    @State private var direction: CommunicationDirection

    init(contact: TrackedContact, editing: CommunicationEvent? = nil) {
        self.contact = contact
        self.editing = editing
        _day = State(initialValue: editing?.date ?? Date())
        _channel = State(initialValue: editing?.channel ?? .reallife)
        _direction = State(initialValue: editing?.direction == .incoming ? .incoming : .outgoing)
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text(editing == nil ? "Kontakt dokumentieren" : "Eintrag bearbeiten")
                    .font(.title2)
                    .fontWeight(.bold)
                Text(contact.fullName)
                    .foregroundStyle(.secondary)
            }

            DatePicker("Datum", selection: $day, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(maxWidth: 280)

            VStack(alignment: .leading, spacing: 8) {
                Text("Medium")
                    .font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                    ForEach(CommunicationChannel.manualChoices, id: \.self) { option in
                        channelButton(option)
                    }
                }
                if channel.supportsDirectionChoice {
                    Picker("Richtung", selection: $direction) {
                        Text("Gesendet").tag(CommunicationDirection.outgoing)
                        Text("Erhalten").tag(CommunicationDirection.incoming)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Text("Gilt auch für Kontakte über ein anderes Telefon oder Gerät.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Speichern") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    @ViewBuilder
    private func channelButton(_ option: CommunicationChannel) -> some View {
        let selected = option == channel
        Button {
            channel = option
        } label: {
            Label(option.displayName, systemImage: option.icon)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(selected ? .accentColor : .secondary)
        .controlSize(.regular)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() {
        // Unveränderter Tag beim Bearbeiten: ursprüngliche Uhrzeit behalten.
        let newDate: Date
        if let editing, Calendar.current.isDate(day, inSameDayAs: editing.date) {
            newDate = editing.date
        } else {
            newDate = ContactDateLogic.eventDate(forDay: day)
        }

        let dir = ContactDateLogic.direction(for: channel, chosen: direction)
        let summary = ContactDateLogic.summary(for: channel, direction: dir)

        if let editing {
            contact.recalculateLastContact(removing: editing)
            editing.date = newDate
            editing.channel = channel
            editing.direction = dir
            editing.summary = summary
        } else {
            let event = CommunicationEvent(
                channel: channel,
                direction: dir,
                date: newDate,
                summary: summary,
                isAutoDetected: false
            )
            event.contact = contact
            modelContext.insert(event)
        }
        contact.registerContact(on: newDate)
        try? modelContext.save()
        dismiss()
    }
}
