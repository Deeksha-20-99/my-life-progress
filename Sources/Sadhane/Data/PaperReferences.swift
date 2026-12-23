import Foundation

enum PaperCitationStyle: String, CaseIterable, Identifiable {
    case ieee = "IEEE", acm = "ACM", apa = "APA"
    var id: Self { self }
}

enum PaperReferenceFormat: String, CaseIterable, Identifiable {
    case bib = "BibTeX", ris = "RIS"
    var id: Self { self }
    var suffix: String { self == .bib ? "bib" : "ris" }

    func read(_ string: String) -> [ResearchItem] {
        switch self {
        case .bib: Self.readBib(string)
        case .ris: Self.readRIS(string)
        }
    }

    func write(_ papers: [ResearchItem]) -> String {
        papers.map { self == .bib ? Self.bib($0) : Self.ris($0) }.joined(separator: "\n\n")
    }

    static func doi(_ string: String) -> String {
        var result = string.trimmed.lowercased()
        for prefix in ["https://doi.org/", "http://dx.doi.org/", "http://doi.org/", "doi:"] where result.hasPrefix(prefix) {
            result.removeFirst(prefix.count)
        }
        return result.trimmed
    }

    static func duplicates(_ lhs: ResearchItem, _ rhs: ResearchItem) -> Bool {
        let a = doi(lhs.academic?.paper?.doi ?? lhs.reference)
        let b = doi(rhs.academic?.paper?.doi ?? rhs.reference)
        if a.hasPrefix("10."), a == b { return true }
        if lhs.title.trimmed.caseInsensitiveCompare(rhs.title.trimmed) == .orderedSame {
            let x = lhs.academic?.paper?.year
            let y = rhs.academic?.paper?.year
            return x == nil || y == nil || x == y
        }
        return false
    }

    private static func paper(_ fields: [String: String]) -> ResearchItem? {
        guard let title = fields["title"]?.trimmed, !title.isEmpty else { return nil }
        var details = PaperData(authors: fields["author"] ?? "", year: fields["year"].flatMap { Int($0.prefix(4)) },
                                venue: fields["journal"] ?? fields["booktitle"] ?? "",
                                publisher: fields["publisher"] ?? "", doi: fields["doi"] ?? "",
                                website: fields["url"] ?? "", abstract: fields["abstract"] ?? "",
                                keywords: fields["keywords"] ?? "", citationKey: fields["key"] ?? "")
        details.referenceType = fields["type"]
        details.volume = fields["volume"]
        details.issue = fields["number"]
        details.pages = fields["pages"]
        return ResearchItem(title: title, kind: .paper, academic: AcademicItemData(paper: details))
    }

    private static func readRIS(_ string: String) -> [ResearchItem] {
        let mapping = ["TI": "title", "T1": "title", "AU": "author", "A1": "author", "PY": "year", "Y1": "year",
                       "JO": "journal", "JF": "journal", "T2": "journal", "PB": "publisher", "DO": "doi", "UR": "url",
                       "AB": "abstract", "N2": "abstract", "KW": "keywords", "ID": "key", "TY": "type",
                       "VL": "volume", "IS": "number", "SP": "pages", "EP": "endpage"]
        var result: [ResearchItem] = []
        var fields: [String: String] = [:]
        var last: String?
        func append() {
            if let end = fields["endpage"], let start = fields["pages"] { fields["pages"] = "\(start)–\(end)" }
            if let value = paper(fields) { result.append(value) }
            fields.removeAll()
            last = nil
        }
        for line in string.components(separatedBy: .newlines) {
            guard let divider = line.range(of: "  -") else {
                if let last, !line.trimmed.isEmpty { fields[last, default: ""] += "\n" + line.trimmed }
                continue
            }
            let tag = String(line[..<divider.lowerBound]).trimmed
            let value = String(line[divider.upperBound...]).trimmed
            if tag == "TY" || tag == "ER" { append() }
            guard let key = mapping[tag] else { last = nil; continue }
            if (key == "author" || key == "keywords") && fields[key] != nil {
                fields[key, default: ""] += "; " + value
            } else { fields[key] = value }
            last = key
        }
        append()
        return result
    }

    private static func readBib(_ string: String) -> [ResearchItem] {
        var cursor = string[...]
        var result: [ResearchItem] = []
        while let at = cursor.firstIndex(of: "@") {
            cursor = cursor[cursor.index(after: at)...]
            guard let brace = cursor.firstIndex(where: { $0 == "{" || $0 == "(" }) else { break }
            let type = String(cursor[..<brace]).trimmed.lowercased()
            let fieldBlock = takeDelimited(&cursor, at: brace, closing: cursor[brace] == "{" ? "}" : ")")
            guard !["comment", "preamble", "string"].contains(type), let comma = fieldBlock.firstIndex(of: ",") else { continue }
            var fields = ["key": String(fieldBlock[..<comma]).trimmed, "type": type]
            var values = fieldBlock[fieldBlock.index(after: comma)...]
            while let equal = values.firstIndex(of: "=") {
                let key = String(values[..<equal]).trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ","))
                values = values[values.index(after: equal)...].drop(while: \.isWhitespace)
                guard let first = values.first else { break }
                let value: Substring
                if first == "{" || first == "\"" {
                    value = takeDelimited(&values, at: values.startIndex, closing: first == "{" ? "}" : "\"")
                } else {
                    value = values.prefix { $0 != "," }
                    values = values.dropFirst(value.count)
                }
                let clean = String(value).trimmed
                fields[key] = key == "author" ? clean.replacingOccurrences(of: " and ", with: "; ") : clean
                values = values.drop(while: { $0 == "," || $0.isWhitespace })
            }
            if let value = paper(fields) { result.append(value) }
        }
        return result
    }

    private static func takeDelimited(_ cursor: inout Substring, at start: String.Index, closing: Character) -> Substring {
        let opening = cursor[start]
        let first = cursor.index(after: start)
        var depth = 1
        var escaped = false
        for index in cursor[first...].indices {
            let character = cursor[index]
            if escaped { escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == closing {
                depth -= 1
                if depth == 0 {
                    let value = cursor[first..<index]
                    cursor = cursor[cursor.index(after: index)...]
                    return value
                }
            } else if character == opening { depth += 1 }
        }
        let value = cursor[first...]
        cursor = cursor[cursor.endIndex...]
        return value
    }

    private static func bib(_ item: ResearchItem) -> String {
        let value = item.academic?.paper ?? PaperData()
        let type = (value.referenceType ?? "").lowercased()
        let entry = ["article", "inproceedings", "book", "techreport", "misc"].contains(type) ? type : "misc"
        let key = value.citationKey.filter { $0.isLetter || $0.isNumber || "-_:.".contains($0) }
        let fields: [(String, String)] = [
            ("title", item.title), ("author", value.authors.replacingOccurrences(of: "; ", with: " and ")),
            ("year", value.year.map(String.init) ?? ""), (entry == "inproceedings" ? "booktitle" : "journal", value.venue),
            ("publisher", value.publisher), ("doi", value.doi), ("url", value.website), ("abstract", value.abstract),
            ("keywords", value.keywords), ("volume", value.volume ?? ""), ("number", value.issue ?? ""), ("pages", value.pages ?? "")
        ]
        let body = fields.filter { !$0.1.trimmed.isEmpty }.map { key, content in "  \(key) = {\(content)}" }.joined(separator: ",\n")
        return "@\(entry){\(key.isEmpty ? item.id.uuidString : key),\n\(body)\n}"
    }

    private static func ris(_ item: ResearchItem) -> String {
        let value = item.academic?.paper ?? PaperData()
        let kind = value.referenceType ?? ""
        let tag = kind.count == 4 && kind == kind.uppercased() ? kind : (kind == "article" ? "JOUR" : (kind == "inproceedings" ? "CONF" : "GEN"))
        var fields: [(String, String)] = [("TY", tag), ("TI", item.title)]
        fields += value.authorList.map { ("AU", $0) }
        fields += [("PY", value.year.map(String.init) ?? ""), ("T2", value.venue), ("PB", value.publisher), ("DO", value.doi),
                   ("UR", value.website), ("AB", value.abstract), ("ID", value.citationKey), ("VL", value.volume ?? ""),
                   ("IS", value.issue ?? ""), ("SP", value.pages ?? "")]
        fields += value.keywords.components(separatedBy: ";").map { ("KW", $0.trimmed) }
        return fields.filter { !$0.1.trimmed.isEmpty }.map { "\($0.0)  - \($0.1.replacingOccurrences(of: "\n", with: " "))" }
            .joined(separator: "\n") + "\nER  -"
    }
}

extension PaperData {
    var authorList: [String] { authors.components(separatedBy: ";").map(\.trimmed).filter { !$0.isEmpty } }
}

extension ResearchItem {
    func citation(_ style: PaperCitationStyle) -> String {
        let paper = academic?.paper ?? PaperData()
        let doi = PaperReferenceFormat.doi(paper.doi.isEmpty ? reference : paper.doi)
        let address = doi.hasPrefix("10.") ? "https://doi.org/" + doi : paper.website
        let year = paper.year.map(String.init) ?? ""
        let volume = paper.volume ?? ""
        let issue = paper.issue ?? ""
        let pages = paper.pages ?? ""
        let authors = paper.authorList
        switch style {
        case .apa:
            let names = authors.map { formattedAuthor($0, surnameFirst: true) }
            let byline = names.count > 1 ? names.dropLast().joined(separator: ", ") + ", & " + names[names.count - 1] : names.first ?? ""
            let date = year.isEmpty ? "(n.d.)" : "(\(year))"
            let journal = [paper.venue, volume + (issue.isEmpty ? "" : "(\(issue))"), pages].filter { !$0.isEmpty }.joined(separator: ", ")
            let prefix = byline.isEmpty ? [title, date] : [byline, date, title]
            let sentences = (prefix + [journal]).filter { !$0.isEmpty }.map { $0.hasSuffix(".") ? $0 : $0 + "." }
            return sentences.joined(separator: " ") + (address.isEmpty ? "" : " " + address)
        case .ieee:
            let formatted = authors.map { formattedAuthor($0, surnameFirst: false) }.joined(separator: ", ")
            return [formatted, "“\(title),”", paper.venue, volume.isEmpty ? "" : "vol. \(volume)",
                    issue.isEmpty ? "" : "no. \(issue)", pages.isEmpty ? "" : "pp. \(pages)", year,
                    doi.hasPrefix("10.") ? "doi: \(doi)" : address].filter { !$0.isEmpty }.joined(separator: ", ")
                .replacingOccurrences(of: ",”,", with: ",”") + "."
        case .acm:
            let names = authors.map { name in
                let parts = name.split(separator: ",", maxSplits: 1).map { String($0).trimmed }
                return parts.count == 2 ? parts[1] + " " + parts[0] : name
            }
            let authorText = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1] : names.first ?? ""
            return [authorText, year, title, paper.venue, volume, issue, pages, address]
                .filter { !$0.isEmpty }.joined(separator: ". ")
        }
    }

    private func formattedAuthor(_ name: String, surnameFirst: Bool) -> String {
        let parts = name.split(separator: ",", maxSplits: 1).map { String($0).trimmed }
        let words = name.split(whereSeparator: \.isWhitespace)
        guard words.count > 1 else { return name }
        let surname = parts.count == 2 ? parts[0] : String(words.last ?? "")
        let given = parts.count == 2 ? parts[1].split(whereSeparator: \.isWhitespace) : Array(words.dropLast())
        let initials = given.compactMap(\.first).map { "\($0)." }.joined(separator: " ")
        return surnameFirst ? "\(surname), \(initials)" : "\(initials) \(surname)"
    }
}
