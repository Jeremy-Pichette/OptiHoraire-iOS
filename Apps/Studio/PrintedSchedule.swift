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
                Page(title: "Élève : \($0.name) (\($0.id))", lessons: library.lessons(for: .student($0.id)))
            }
        }
        return dataset.groups.map {
            Page(title: "Groupe : \($0)", lessons: library.lessons(for: .group($0)))
        }
    }

    static func render(_ pages: [Page], palette: Palette) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var box = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }

        let printed = Date.now.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_CA")))
        for (index, page) in pages.enumerated() {
            let renderer = ImageRenderer(content:
                PageView(page: page, palette: palette, footer: "OptiHoraire · \(printed) · page \(index + 1) sur \(pages.count)")
                    .frame(width: pageSize.width, height: pageSize.height)
                    .environment(\.colorScheme, .light))
            pdf.beginPDFPage(nil)
            renderer.render { _, draw in draw(pdf) }
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return data as Data
    }

    private struct PageView: View {
        let page: Page
        let palette: Palette
        let footer: String

        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                Text(page.title)
                    .font(.system(size: 18, weight: .bold))
                WeekGrid(lessons: page.lessons, palette: palette, slotHeight: 22, showsNow: false)
                Spacer(minLength: 0)
                Text(footer)
                    .font(.system(size: 8))
                    .foregroundStyle(.secondary)
            }
            .padding(32)
            .background(.white)
            .foregroundStyle(.black)
        }
    }
}
