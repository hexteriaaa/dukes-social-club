//
//  FlexibleWrap.swift
//  Dukes
//
//  A simple wrapping layout (like a left-aligned flow of chips) using the
//  SwiftUI Layout protocol.
//

import SwiftUI

struct FlexibleWrap: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rows = arrange(subviews: subviews, maxWidth: maxWidth)
        let height = rows.reduce(CGFloat.zero) { partial, row in
            partial + row.height + (row.isFirst ? 0 : lineSpacing)
        }
        // Width is the widest row (bounded by the proposal when finite).
        let width = rows.map(\.width).max() ?? 0
        rows.removeAll()
        let boundedWidth = proposal.width.map { min($0, width) } ?? width
        return CGSize(width: boundedWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let rows = arrange(subviews: subviews, maxWidth: bounds.width)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            if !row.isFirst { y += lineSpacing }
            for index in row.range {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height
        }
    }

    // MARK: Row math

    private struct Row {
        var range: Range<Int>
        var width: CGFloat
        var height: CGFloat
        var isFirst: Bool
    }

    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var start = 0
        var x: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rowWidth: CGFloat = 0

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = (x == 0) ? size.width : x + spacing + size.width
            if needed > maxWidth && x > 0 {
                rows.append(Row(range: start..<index, width: rowWidth, height: rowHeight, isFirst: rows.isEmpty))
                start = index
                x = size.width
                rowWidth = size.width
                rowHeight = size.height
            } else {
                x = needed
                rowWidth = needed
                rowHeight = max(rowHeight, size.height)
            }
        }
        if start < subviews.count {
            rows.append(Row(range: start..<subviews.count, width: rowWidth, height: rowHeight, isFirst: rows.isEmpty))
        }
        return rows
    }
}
