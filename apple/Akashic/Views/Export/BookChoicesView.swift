import SwiftUI

/// DIFF-22 — the family's choices about the book's story: the closing page's words, the highlight,
/// which days share a chapter, and the photograph that opens each chapter.
///
/// Everything here edits a `BookOptions` the export sheet owns and saves per journey, so a book made
/// again after more photographs arrive keeps every choice. Defaults are always sensible — a family
/// that never opens this screen still gets chapters, a highlight on the highest point and curated
/// openers — so this is for making the book theirs, not for making it work.
struct BookChoicesView: View {
    let journey: Journey
    @Binding var options: BookOptions

    @EnvironmentObject private var store: JourneyStore
    @State private var photosByDay: [Int: [Photo]] = [:]

    private var story: BookStory {
        BookStory(journey: journey, photosByDay: photosByDay, heroPhotoID: nil, options: options,
                  formatter: StoryFormatting())
    }

    private var days: [Int] { Array(Set(journey.camps.map(\.dayNumber))).sorted() }

    var body: some View {
        List {
            Section {
                TextField("Who was there", text: $options.people, axis: .vertical)
                TextField("Dedication", text: $options.dedication, axis: .vertical)
            } header: {
                Text("Closing page")
            } footer: {
                Text("Printed on the last page under a calm photograph, with the totals. Leave them empty to leave them out.")
            }

            Section {
                Picker("Highlight", selection: $options.highlightDay) {
                    Text("Highest point").tag(nil as Int?)
                    ForEach(days, id: \.self) { day in
                        Text(dayTitle(day)).tag(day as Int?)
                    }
                }
            } footer: {
                Text("The highlight gets one full-page photograph with no text, facing the whole journey's profile with the day marked. It is the only spread of its kind in the book.")
            }

            Section {
                // Chapters of photographs only (travel days without a camp) have no choices to make.
                ForEach(Array(story.chapters().filter { !$0.isPhotosOnly }.enumerated()), id: \.offset) { _, chapter in
                    chapterRow(chapter)
                }
            } header: {
                Text("Chapters")
            } footer: {
                Text("Each chapter opens with one large photograph. Tap one to choose it; otherwise the first photograph of the day is used, which is the best one once you have accepted Curate.")
            }
        }
        .navigationTitle("Story")
        .navigationBarTitleDisplayMode(.inline)
        .task { photosByDay = store.photosByDay(forJourneyID: journey.id).byDay }
    }

    private func dayTitle(_ day: Int) -> String {
        let names = journey.camps.filter { $0.dayNumber == day }.map(\.name)
        return String(localized: "Day \(day)") + " – " + names.joined(separator: ", ")
    }

    @ViewBuilder
    private func chapterRow(_ chapter: BookStory.Chapter) -> some View {
        let firstDay = chapter.dayNumbers.first ?? 0
        let photos = story.photos(for: chapter)
        let chosen = story.chapterHero(chapter, from: photos)?.id
        VStack(alignment: .leading, spacing: 10) {
            Text(StoryFormatting().chapterTitle(chapter.camps))
                .font(.headline)
            (chapter.dayNumbers.count > 1
                 ? Text("Days \(chapter.dayNumbers.first ?? 0)–\(chapter.dayNumbers.last ?? 0)")
                 : Text("Day \(firstDay)"))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)

            // Each later day of a merged chapter can be split off again here.
            ForEach(chapter.dayNumbers.dropFirst(), id: \.self) { day in
                Toggle(isOn: mergeBinding(day)) { Text("Day \(day) continues this chapter") }
                    .font(.subheadline)
            }

            if photos.isEmpty {
                Text("No photographs for this chapter yet.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(photos) { photo in
                            Button {
                                options.chapterHeroes[firstDay] = photo.id
                            } label: {
                                thumbnail(photo)
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .stroke(photo.id == chosen ? Theme.accent : .clear, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(photo.caption ?? String(localized: "Photo"))
                            .accessibilityAddTraits(photo.id == chosen ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)

        // The next chapter can join this one, unless either lies off the route (where the story
        // would ignore the choice and the toggle would do nothing).
        let all = story.chapters()
        if let index = all.firstIndex(where: { $0.dayNumbers == chapter.dayNumbers }), index + 1 < all.count,
           !chapter.offRoute, !all[index + 1].offRoute, let next = all[index + 1].dayNumbers.first {
            Toggle(isOn: mergeBinding(next)) { Text("Join day \(next) to this chapter") }
                .font(.subheadline)
        }
    }

    private func mergeBinding(_ day: Int) -> Binding<Bool> {
        Binding(
            get: { options.mergedDays.contains(day) },
            set: { join in
                if join { options.mergedDays.insert(day) } else { options.mergedDays.remove(day) }
            })
    }

    private func thumbnail(_ photo: Photo) -> some View {
        Group {
            if let url = photo.thumbnailFileURL, let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Theme.fillSubtle
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
