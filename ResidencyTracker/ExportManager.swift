import Foundation
import UIKit

class ExportManager {
    private let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let margin: CGFloat = 50
    private let contentTop: CGFloat = 150

    /// The PDF always prints in light colors, regardless of the device appearance.
    private let lightTraits = UITraitCollection(userInterfaceStyle: .light)

    /// Printed at the foot of every page of the report being rendered.
    private var footerText = ""

    private var pageWidth: CGFloat { pageRect.width - margin * 2 }
    private var bottomLimit: CGFloat { pageRect.height - margin }

    /// Builds the audit report for `forYear`: summary with rules and coverage, a calendar page, and every entry.
    func generatePDF(allRecords: [ResidencyTracker], evidence: [Evidence] = [], forYear year: Int, name: String, location: String, today: Date = Date()) -> URL? {
        let yearRecords = ResidencyStats.records(allRecords, inYear: year)
        let fingerprint = DataFingerprint(records: yearRecords)
        footerText = localizedInflected("Data fingerprint \(fingerprint.short) · ^[\(fingerprint.entryCount) entry](inflect: true) in \(String(year)). The same data always produces the same fingerprint.")
        let yearEvidence = evidence
            .filter { DayKey.year(of: $0.dayKey ?? "") == year }
            .sorted { ($0.dayKey ?? "") < ($1.dayKey ?? "") }
        let validRecords = yearRecords
            .filter(\.countsTowardResidency)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }

        guard !validRecords.isEmpty else { return nil }

        let stats = ResidencyStats.compute(allRecords: allRecords, year: year, today: today)
        let gaps = ResidencyStats.gaps(from: ResidencyStats.missingDays(in: year, allRecords: allRecords, today: today))
        let calendarModel = YearCalendarModel(year: year, allRecords: allRecords, today: today)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ResidencyReport_\(year).pdf")

        do {
            try pdfRenderer.writePDF(to: url) { context in
                var page = PageWriter(context: context, top: contentTop, bottom: bottomLimit) { [self] number in
                    drawHeader(title: number == 1 ? "\(year) Residency Summary" : "\(year) Residency Summary (cont. \(number))", name: name, location: location)
                }
                page.begin()

                for stat in stats {
                    page.ensureSpace(62)
                    drawStat(stat, at: page.y, cgContext: context.cgContext)
                    page.y += 62
                }

                drawCoverage(gaps: gaps, records: yearRecords, page: &page)
                drawEvidence(yearEvidence, page: &page)

                context.beginPage()
                drawHeader(title: "\(year) Calendar", name: name, location: location)
                drawCalendar(calendarModel, cgContext: context.cgContext)

                drawDetailPages(validRecords, year: year, name: name, location: location, context: context)
            }
            FileManager.default.protectCompletely(url)
            return url
        } catch {
            FileLogger.shared.log("PDF Generation Error: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - Summary

    private func drawStat(_ stat: LocationStat, at y: CGFloat, cgContext: CGContext) {
        let title = stat.isGroup
            ? "\(stat.name): \(stat.days) Days"
            : "\(stat.name): \(stat.days) Days (\(stat.uniqueDays) exclusively)"
        title.draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 14), .foregroundColor: UIColor.black])

        let ruleLine = localizedInflected("\(stat.rule.summary). ^[\(stat.ruleDays) day](inflect: true) counted (\(stat.periodLabel)): \(stat.statusText).")
        ruleLine.draw(
            in: CGRect(x: margin, y: y + 18, width: pageWidth, height: 14),
            withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray]
        )

        let progress = min(Double(stat.ruleDays) / Double(stat.rule.requiredDays), 1.0)
        let bgRect = CGRect(x: margin, y: y + 36, width: pageWidth, height: 4)
        let barRect = CGRect(x: margin, y: y + 36, width: pageWidth * CGFloat(progress), height: 4)
        UIColor.lightGray.withAlphaComponent(0.2).setFill()
        cgContext.fill(bgRect)
        (stat.isMet ? UIColor.systemGreen : UIColor.systemBlue).resolvedColor(with: lightTraits).setFill()
        cgContext.fill(barRect)
    }

    private func drawCoverage(gaps: [DayGap], records: [ResidencyTracker], page: inout PageWriter) {
        let headingFont = UIFont.boldSystemFont(ofSize: 14)
        let bodyAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.black]

        page.ensureSpace(80)
        page.y += 10
        "Record Coverage".draw(at: CGPoint(x: margin, y: page.y), withAttributes: [.font: headingFont])
        page.y += 22

        let missingCount = gaps.reduce(0) { $0 + $1.dayCount }
        let sourceCounts = Dictionary(grouping: records) { $0.entrySource?.shortName ?? "Not recorded" }.mapValues(\.count)
        let sourceSummary = sourceCounts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        let editedCount = records.filter(\.wasEdited).count

        var lines = [
            missingCount == 0 ? "Every tracked day has an entry." : "Days with no entry: \(missingCount)",
            "Entries by source: \(sourceSummary)",
            "Entries edited after recording: \(editedCount)"
        ]
        if !gaps.isEmpty {
            lines.append("Missing days:")
            lines += gaps.map { "    " + localizedInflected("\($0.formattedRange) (^[\($0.dayCount) day](inflect: true))") }
        }

        for line in lines {
            page.ensureSpace(16)
            line.draw(at: CGPoint(x: margin, y: page.y), withAttributes: bodyAttributes)
            page.y += 16
        }
    }

    private func drawEvidence(_ evidence: [Evidence], page: inout PageWriter) {
        guard !evidence.isEmpty else { return }
        let bodyAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.black]

        page.ensureSpace(60)
        page.y += 10
        "Supporting Evidence".draw(at: CGPoint(x: margin, y: page.y), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 14)])
        page.y += 22

        for item in evidence {
            let day = ResidencyStats.date(forDayKey: item.dayKey ?? "")?.formatted(date: .abbreviated, time: .omitted) ?? (item.dayKey ?? "")
            var line = "\(day): \(item.title ?? "Evidence")"
            if let fileName = item.fileName {
                line += " (attached file: \(fileName))"
            }
            page.ensureSpace(16)
            line.draw(in: CGRect(x: margin, y: page.y, width: pageWidth, height: 14), withAttributes: bodyAttributes)
            page.y += 16
        }
    }

    // MARK: - CSV

    /// Every entry in the year as a spreadsheet, one row per entry, oldest first.
    func generateCSV(allRecords: [ResidencyTracker], evidence: [Evidence] = [], forYear year: Int) -> URL? {
        let records = ResidencyStats.records(allRecords, inYear: year)
            .sorted { ($0.effectiveDayKey, $0.date ?? .distantPast) < ($1.effectiveDayKey, $1.date ?? .distantPast) }
        guard !records.isEmpty else { return nil }

        let evidenceCounts = Dictionary(grouping: evidence, by: { $0.dayKey ?? "" }).mapValues(\.count)
        let header = ["Day", "Recorded At", "Time Zone", "Location", "Location Code", "Counts Toward Residency", "Status", "Source", "Latitude", "Longitude", "Last Edited", "Originally Recorded As", "Evidence Items"]
        let timestampFormatter = ISO8601DateFormatter()

        let rows = records.map { record -> [String] in
            timestampFormatter.timeZone = record.recordedTimeZone
            return [
                record.effectiveDayKey,
                record.date.map(timestampFormatter.string(from:)) ?? "",
                record.recordedTimeZone.identifier,
                record.locationName ?? "",
                record.locationCode ?? "",
                record.countsTowardResidency ? "Yes" : "No",
                record.status ?? "",
                record.entrySource?.shortName ?? "",
                record.latitude.map { String(format: "%.5f", $0) } ?? "",
                record.longitude.map { String(format: "%.5f", $0) } ?? "",
                record.modifiedAt.map { $0.formatted(.iso8601) } ?? "",
                record.originalLocationName ?? "",
                String(evidenceCounts[record.effectiveDayKey] ?? 0)
            ]
        }

        let csv = ([header] + rows)
            .map { $0.map(Self.csvField).joined(separator: ",") }
            .joined(separator: "\r\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ResidencyEntries_\(year).csv")
        do {
            try Data(csv.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch {
            FileLogger.shared.log("CSV Export Error: \(error.localizedDescription)")
            return nil
        }
    }

    /// Quotes a field when it contains a comma, quote or line break (RFC 4180).
    static func csvField(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - Calendar

    private func drawCalendar(_ model: YearCalendarModel, cgContext: CGContext) {
        let columns = 3
        let columnGap: CGFloat = 16
        let monthWidth = (pageWidth - columnGap * CGFloat(columns - 1)) / CGFloat(columns)
        let cellGap: CGFloat = 2
        let cellSize = (monthWidth - cellGap * 6) / 7
        let monthHeight = 28 + cellSize * 6 + cellGap * 5 + 12
        let weekdays = YearCalendarModel.weekdaySymbols()
        let smallFont = UIFont.systemFont(ofSize: 7)

        for (index, month) in model.months.enumerated() {
            let originX = margin + CGFloat(index % columns) * (monthWidth + columnGap)
            let originY = contentTop + CGFloat(index / columns) * monthHeight

            month.name.draw(at: CGPoint(x: originX, y: originY), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 10)])
            for (column, symbol) in weekdays.enumerated() {
                symbol.draw(at: CGPoint(x: originX + CGFloat(column) * (cellSize + cellGap) + cellSize / 2 - 2, y: originY + 14), withAttributes: [.font: smallFont, .foregroundColor: UIColor.darkGray])
            }

            for (offset, day) in month.days.enumerated() {
                let position = offset + month.leadingBlanks
                let rect = CGRect(
                    x: originX + CGFloat(position % 7) * (cellSize + cellGap),
                    y: originY + 26 + CGFloat(position / 7) * (cellSize + cellGap),
                    width: cellSize,
                    height: cellSize
                )
                drawCell(day.state, in: rect, cgContext: cgContext)
            }
        }

        // Legend under the grid, so identity never depends on color alone.
        var legendX = margin
        let legendY = contentTop + monthHeight * 4 + 4
        for item in model.legend {
            let swatch = CGRect(x: legendX, y: legendY + 1, width: 10, height: 10)
            if item.isOutline {
                cgContext.setStrokeColor(item.color.resolvedColor(with: lightTraits).cgColor)
                cgContext.setLineWidth(1.5)
                cgContext.stroke(swatch.insetBy(dx: 0.75, dy: 0.75))
            } else {
                item.color.resolvedColor(with: lightTraits).setFill()
                UIBezierPath(roundedRect: swatch, cornerRadius: 2).fill()
            }
            let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.black]
            item.name.draw(at: CGPoint(x: legendX + 14, y: legendY), withAttributes: attributes)
            legendX += 14 + (item.name as NSString).size(withAttributes: attributes).width + 16
        }
        "Split cells: more than one location that day. Gray outline: location not yet resolved."
            .draw(at: CGPoint(x: margin, y: legendY + 16), withAttributes: [.font: smallFont, .foregroundColor: UIColor.darkGray])
    }

    private func drawCell(_ state: CalendarDay.State, in rect: CGRect, cgContext: CGContext) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 2)
        switch state {
        case .recorded(let slots):
            cgContext.saveGState()
            path.addClip()
            slots[0].color.resolvedColor(with: lightTraits).setFill()
            cgContext.fill(rect)
            if slots.count > 1 {
                // Lower-right triangle carries the second location.
                let triangle = UIBezierPath()
                triangle.move(to: CGPoint(x: rect.maxX, y: rect.minY))
                triangle.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                triangle.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                triangle.close()
                slots[1].color.resolvedColor(with: lightTraits).setFill()
                triangle.fill()
            }
            cgContext.restoreGState()
        case .pending:
            CalendarPalette.other.resolvedColor(with: lightTraits).setStroke()
            path.lineWidth = 1
            path.stroke()
        case .missing:
            CalendarPalette.missing.setStroke()
            let inset = UIBezierPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 2)
            inset.lineWidth = 1.5
            inset.stroke()
        case .none:
            CalendarPalette.empty.resolvedColor(with: lightTraits).setFill()
            path.fill()
        }
    }

    // MARK: - Detail

    private func drawDetailPages(_ records: [ResidencyTracker], year: Int, name: String, location: String, context: UIGraphicsPDFRendererContext) {
        let itemsPerPage = 30
        let chunks = records.chunked(into: itemsPerPage)
        let headerFont = UIFont.boldSystemFont(ofSize: 10)
        let rowAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.black]
        let columns: [CGFloat] = [margin, margin + 160, margin + 290, margin + 360]

        for (pageIndex, pageRecords) in chunks.enumerated() {
            context.beginPage()
            drawHeader(title: "\(year) Audit Detail - Page \(pageIndex + 1) of \(chunks.count)", name: name, location: location)

            var logY = contentTop
            for (title, x) in zip(["Date & Time (as recorded)", "Location", "Source", "Notes"], columns) {
                title.draw(at: CGPoint(x: x, y: logY), withAttributes: [.font: headerFont])
            }
            logY += 20

            for record in pageRecords {
                record.formattedRecordedDateTime.draw(at: CGPoint(x: columns[0], y: logY), withAttributes: rowAttributes)
                (record.locationName ?? Constants.unknown).draw(at: CGPoint(x: columns[1], y: logY), withAttributes: rowAttributes)
                (record.entrySource?.shortName ?? "—").draw(at: CGPoint(x: columns[2], y: logY), withAttributes: rowAttributes)
                notes(for: record).draw(
                    in: CGRect(x: columns[3], y: logY, width: pageRect.width - margin - columns[3], height: 12),
                    withAttributes: rowAttributes
                )
                logY += 18
            }
        }
    }

    private func notes(for record: ResidencyTracker) -> String {
        guard let modified = record.modifiedAt else { return "" }
        var note = "Edited \(modified.formatted(date: .abbreviated, time: .omitted))"
        if let original = record.originalLocationName {
            note += "; recorded as \(original)"
        }
        return note
    }

    // MARK: - Shared

    private func drawHeader(title: String, name: String, location: String) {
        let titleAttr: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22), .foregroundColor: UIColor.black]
        title.draw(at: CGPoint(x: margin, y: 50), withAttributes: titleAttr)

        let subTitle = "Generated via ResidencyTracker on \(Date().formatted(date: .abbreviated, time: .shortened)). Times are shown in the time zone where each entry was recorded."
        subTitle.draw(at: CGPoint(x: margin, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray])

        if !name.isEmpty || !location.isEmpty {
            let profileStr = [name.isEmpty ? nil : "Name: \(name)", location.isEmpty ? nil : "Residence: \(location)"]
                .compactMap { $0 }
                .joined(separator: "    ")
            profileStr.draw(at: CGPoint(x: margin, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.black])
        }

        footerText.draw(
            in: CGRect(x: margin, y: pageRect.height - 32, width: pageWidth, height: 12),
            withAttributes: [.font: UIFont.systemFont(ofSize: 7), .foregroundColor: UIColor.darkGray]
        )

        let cgContext = UIGraphicsGetCurrentContext()
        cgContext?.setStrokeColor(UIColor.lightGray.cgColor)
        cgContext?.setLineWidth(1)
        cgContext?.move(to: CGPoint(x: margin, y: 130))
        cgContext?.addLine(to: CGPoint(x: pageRect.width - margin, y: 130))
        cgContext?.strokePath()
    }
}

/// Tracks the vertical position on a run of pages, starting a new page when content won't fit.
private struct PageWriter {
    let context: UIGraphicsPDFRendererContext
    let top: CGFloat
    let bottom: CGFloat
    let drawHeader: (Int) -> Void
    var y: CGFloat = 0
    private var pageNumber = 0

    init(context: UIGraphicsPDFRendererContext, top: CGFloat, bottom: CGFloat, drawHeader: @escaping (Int) -> Void) {
        self.context = context
        self.top = top
        self.bottom = bottom
        self.drawHeader = drawHeader
    }

    mutating func begin() {
        pageNumber += 1
        context.beginPage()
        drawHeader(pageNumber)
        y = top
    }

    mutating func ensureSpace(_ height: CGFloat) {
        if y + height > bottom { begin() }
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
