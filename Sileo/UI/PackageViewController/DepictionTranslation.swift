/*
MIT License

Copyright (c) 2026 OwnGoal Studio

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
//
//  DepictionTranslation.swift
//  Irisin
//
//  Created by Lakr Aream on 2026/9/19.
//  Copyright © 2026 Lakr Aream. All rights reserved.
//

import Foundation

/// What in a depiction is prose, and the depiction again with that prose
/// replaced. The json is translated, never the views: the page is rendered
/// from the answer through the same renderer as the original.
///
/// Only what an author wrote as sentences is taken: markdown, labels,
/// headers, review titles and the names of tabs. Table rows (a version, a
/// name), buttons and html stay as they are. Markdown goes to the engine a line at a
/// time with its syntax held back, since an engine handed `[text](link)` or
/// a code span returns something that no longer parses.
enum DepictionTranslation {
    /// Every piece of prose in `depiction`, once each, in reading order.
    static func texts(in depiction: [String: Any]) -> [String] {
        var seen = Set<String>()
        var texts: [String] = []
        _ = rewrite(depiction) { text in
            if seen.insert(text).inserted {
                texts.append(text)
            }
            return text
        }
        return texts
    }

    /// `depiction` with each piece of prose looked up in `translations`; a
    /// piece that is not there stays in its own language. `comparing` keeps
    /// what the author wrote and puts the translation under it: line under
    /// line in markdown, so a list stays a list with every item said twice.
    static func replacing(
        _ depiction: [String: Any],
        with translations: [String: String],
        comparing: Bool = false
    ) -> [String: Any] {
        rewrite(depiction, comparing: comparing) { translations[$0] ?? $0 }
    }

    // MARK: - The json

    private static func rewrite(
        _ view: [String: Any],
        comparing: Bool = false,
        _ transform: (String) -> String
    ) -> [String: Any] {
        var view = view
        for key in proseKeys(of: view) {
            guard let text = view[key] as? String else { continue }
            if key == "markdown" {
                view[key] = rewrite(markdown: text, comparing: comparing, transform)
            } else {
                let rewritten = rewrite(plain: text, transform)
                // a tab has room for one name: compared, it wears the translation
                view[key] = comparing && key != "tabname" && rewritten != text
                    ? text + "\n" + rewritten
                    : rewritten
            }
        }
        for (key, value) in view {
            switch value {
            case let child as [String: Any]:
                view[key] = rewrite(child, comparing: comparing, transform)
            case let children as [[String: Any]]:
                view[key] = children.map { rewrite($0, comparing: comparing, transform) }
            default:
                break
            }
        }
        return view
    }

    private static func proseKeys(of view: [String: Any]) -> [String] {
        // a tab is a stack like any other, told apart by having a name
        if view["tabname"] is String {
            return ["tabname"]
        }
        return switch view["class"] as? String {
        case "DepictionMarkdownView":
            (view["useRawFormat"] as? Bool) == true ? [] : ["markdown"]
        case "DepictionReviewView":
            ["title", "markdown"]
        case "DepictionLabelView":
            ["text"]
        case "DepictionHeaderView", "DepictionSubheaderView":
            ["title"]
        default:
            []
        }
    }

    // MARK: - The text

    private static func rewrite(plain text: String, _ transform: (String) -> String) -> String {
        let prose = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard prose.contains(where: \.isLetter) else { return text }
        return text.replacingOccurrences(of: prose, with: transform(prose))
    }

    static func rewrite(markdown: String, comparing: Bool = false, _ transform: (String) -> String) -> String {
        var fence: Substring?
        return markdown.components(separatedBy: "\n").map { line in
            let opening = line.drop(while: \.isWhitespace).prefix(3)
            if opening == "```" || opening == "~~~" {
                if fence == nil {
                    fence = opening
                } else if fence == opening {
                    fence = nil
                }
                return line
            }
            guard fence == nil else { return line }

            let marker = MarkdownSyntax.lineMarkerPrefix(of: line)
            let rewritten = rewrite(line: line, after: marker, transform)
            // a line the engine left alone is not said twice; a paragraph's
            // translation is a paragraph of its own, a list item's the next item
            guard comparing, rewritten != line else { return rewritten }
            return line + (marker.isEmpty ? "\n\n" : "\n") + rewritten
        }.joined(separator: "\n")
    }

    private static func rewrite(line: String, after marker: String, _ transform: (String) -> String) -> String {
        let body = String(line.dropFirst(marker.count))
        var rewritten = marker
        var cursor = body.startIndex
        for range in MarkdownSyntax.heldBackRanges(in: body) {
            rewritten += rewrite(plain: String(body[cursor ..< range.lowerBound]), transform)
            rewritten += body[range]
            cursor = range.upperBound
        }
        return rewritten + rewrite(plain: String(body[cursor...]), transform)
    }

    private enum MarkdownSyntax {
        private static let lineMarker = expression(#"^(?:\s*(?:#{1,6}\s+|[-*+]\s+|\d+[.)]\s+|>\s?))+"#)
        private static let heldBack = expression(#"`[^`]+`|!?\[|\]\([^)]*\)|\]|<[^>]+>|https?://\S+|[*_~]+"#)
        private static func expression(_ pattern: String) -> NSRegularExpression {
            // literals, checked by the tests
            try! NSRegularExpression(pattern: pattern)
        }

        static func lineMarkerPrefix(of line: String) -> String {
            let whole = NSRange(line.startIndex..., in: line)
            guard let match = lineMarker.firstMatch(in: line, options: .anchored, range: whole),
                  let range = Range(match.range, in: line)
            else { return "" }
            return String(line[range])
        }

        static func heldBackRanges(in body: String) -> [Range<String.Index>] {
            let whole = NSRange(body.startIndex..., in: body)
            return heldBack.matches(in: body, range: whole).compactMap { Range($0.range, in: body) }
        }


    }
}

final class TranslationCache {
    private let packages = NSCache<NSString, NSMutableDictionary>()

    init() { packages.countLimit = 50 }

    func store(_ translations: [String: String], package: String, pair: String) {
        let key = package as NSString
        let pairs = packages.object(forKey: key) ?? NSMutableDictionary()
        var texts = pairs[pair] as? [String: String] ?? [:]
        texts.merge(translations) { _, latest in latest }
        pairs[pair] = texts
        packages.setObject(pairs, forKey: key)
    }

    func translations(package: String, pair: String) -> [String: String]? {
        packages.object(forKey: package as NSString)?[pair] as? [String: String]
    }
}
