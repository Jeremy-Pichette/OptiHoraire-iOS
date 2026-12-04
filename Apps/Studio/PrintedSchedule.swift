import SwiftUI
import OptiKit
import OptiInterface

/// A4 landscape PDF, one page per student (every course of every group they
/// take), or one page per group when no student is enrolled — the same
/// layout as the desktop export.
enum PrintedSchedule {
    struct Page {
        var title: String
        var lessons: [Lesson]
    }

    static let pageSize = CGSize(width: 842, height: 595)

    static func pages(for library: Library) -> [Page] {
        let dataset = library.dataset
        let students = dataset.students.sorted { $0.id < $1.id }
        if !students.isEmpty {
            return students.map {
                Page(title: String(localized: "Élève\u{00A0}: \($0.name) (\($0.id))"), lessons: library.lessons(for: .student($0.id)))
            }
        }
        return dataset.groups.map {
            Page(title: String(localized: "Groupe\u{00A0}: \($0)"), lessons: library.lessons(for: .group($0)))
        }
    }

    static func render(_ pages: [Page], palette: Palette) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var box = CGRect(origin: .zero, size: pageSize)
        // Title and creator show in Preview, Finder and screen readers' document info.
        let info = [
            kCGPDFContextTitle as String: String(localized: "Horaire"),
            kCGPDFContextCreator as String: "OptiHoraire",
        ] as CFDictionary
        guard let pdf = CGContext(consumer: consumer, mediaBox: &box, info) else { return nil }

        let printed = Date.now.formatted(.dateTime.day().month(.wide).year())
        for (index, page) in pages.enumerated() {
            let renderer = ImageRenderer(content:
                PageView(page: page, palette: palette, footer: String(localized: "OptiHoraire · \(printed) · page \(index + 1) sur \(pages.count)"))
                    .frame(width: pageSize.width, height: pageSize.height)
                    // Paper is always light, at a fixed text size and full
                    // contrast, whatever the screen settings.
                    .environment(\.colorScheme, .light)
                    .environment(\.dynamicTypeSize, .large))
            pdf.beginPDFPage(nil)
            renderer.render { _, draw in draw(pdf) }
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return data as Data
    }

    private struct PageView: View {
        /// Dark grey on white, about 7:1: `.secondary` prints near 3:1.
        static let muted = Color(white: 0.3)

        let page: Page
        let palette: Palette
        let footer: String

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.title)
                        .font(.system(size: 18, weight: .bold))
                    Text("Semaine type, du lundi au vendredi, de 8 h à 18 h")
                        .font(.system(size: 9))
                        .foregroundStyle(Self.muted)
                }
                if page.lessons.isEmpty {
                    Text("Aucune séance.")
                        .font(.system(size: 12))
                        .foregroundStyle(Self.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    WeekGrid(lessons: page.lessons, palette: palette, slotHeight: 22, showsNow: false, layout: .grid)
                }
                Spacer(minLength: 0)
                Text(footer)
                    .font(.system(size: 8))
                    .foregroundStyle(Self.muted)
            }
            .padding(32)
            .background(.white)
            .foregroundStyle(.black)
        }
    }
}
