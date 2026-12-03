import Foundation
import UIKit

class ExportManager {
    private let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
    private let margin: CGFloat = 50

    func generatePDF(records: [ResidencyTracker], forYear: Int, name: String, location: String) -> URL? {
        let validRecords = records
            .filter(\.countsTowardResidency)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }

        guard !validRecords.isEmpty else { return nil }

        let stats = ResidencyStats.compute(validRecords)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ResidencyReport_\(forYear).pdf")

        do {
            try pdfRenderer.writePDF(to: url) { context in
                let pageWidth = pageRect.width - (margin * 2)
                let bottomLimit = pageRect.height - margin

                // Summary pages; continue onto a new page when the list doesn't fit.
                var summaryPage = 1
                context.beginPage()
                drawHeader(title: "\(forYear) Residency Summary", margin: margin, name: name, location: location)
                var currentY: CGFloat = 150

                for stat in stats {
                    if currentY + 50 > bottomLimit {
                        summaryPage += 1
                        context.beginPage()
                        drawHeader(title: "\(forYear) Residency Summary (cont. \(summaryPage))", margin: margin, name: name, location: location)
                        currentY = 150
                    }

                    let statText = "\(stat.name): \(stat.days) Days (\(stat.uniqueDays) exclusively)"
                    let progress = min(Double(stat.days) / Double(Constants.residencyThreshold), 1.0)

                    statText.draw(at: CGPoint(x: margin, y: currentY), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 14)])

                    let bgRect = CGRect(x: margin, y: currentY + 20, width: pageWidth, height: 4)
                    let barRect = CGRect(x: margin, y: currentY + 20, width: pageWidth * CGFloat(progress), height: 4)

                    UIColor.lightGray.withAlphaComponent(0.2).setFill()
                    context.cgContext.fill(bgRect)

                    (stat.isMet ? UIColor.systemGreen : UIColor.systemBlue).setFill()
                    context.cgContext.fill(barRect)

                    currentY += 50
                }

                let itemsPerPage = 30
                let chunks = validRecords.chunked(into: itemsPerPage)

                for (pageIndex, pageRecords) in chunks.enumerated() {
                    context.beginPage()
                    drawHeader(title: "\(forYear) Audit Detail - Page \(pageIndex + 1) of \(chunks.count)", margin: margin, name: name, location: location)

                    var logY: CGFloat = 150

                    "Date".draw(at: CGPoint(x: margin, y: logY), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 10)])
                    "Location / State".draw(at: CGPoint(x: margin + 150, y: logY), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 10)])

                    logY += 20

                    for record in pageRecords {
                        let dateStr = record.date?.formatted(date: .abbreviated, time: .shortened) ?? record.effectiveDayKey
                        dateStr.draw(at: CGPoint(x: margin, y: logY), withAttributes: [.font: UIFont.systemFont(ofSize: 9)])

                        (record.locationName ?? Constants.unknown).draw(at: CGPoint(x: margin + 150, y: logY), withAttributes: [.font: UIFont.systemFont(ofSize: 9)])

                        logY += 18
                    }
                }
            }
            return url
        } catch {
            FileLogger.shared.log("PDF Generation Error: \(error.localizedDescription)")
            return nil
        }
    }

    private func drawHeader(title: String, margin: CGFloat, name: String, location: String) {
        let titleAttr: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 22)]
        title.draw(at: CGPoint(x: margin, y: 50), withAttributes: titleAttr)

        let subTitle = "Generated via ResidencyTracker on \(Date().formatted(date: .abbreviated, time: .shortened))"
        subTitle.draw(at: CGPoint(x: margin, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.darkGray])

        if !name.isEmpty || !location.isEmpty {
            let profileStr = "\(name.isEmpty ? "" : "Name: \(name)")  \(location.isEmpty ? "" : "Residence: \(location)")"
            profileStr.draw(at: CGPoint(x: margin, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.black])
        }

        let cgContext = UIGraphicsGetCurrentContext()
        cgContext?.setStrokeColor(UIColor.lightGray.cgColor)
        cgContext?.setLineWidth(1)
        cgContext?.move(to: CGPoint(x: margin, y: 130))
        cgContext?.addLine(to: CGPoint(x: pageRect.width - margin, y: 130))
        cgContext?.strokePath()
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}
