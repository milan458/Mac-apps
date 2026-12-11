import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A parsed XML element from a document package (Word's document.xml, an EPUB's OPF). Names keep
/// their prefix ("w:p"); lookups go by local name ("p") so a different prefix still matches.
public struct PackageXMLElement: Sendable, Equatable {
    public var name: String
    public var attributes: [String: String]
    public var children: [PackageXMLNode]

    public var localName: String { Self.local(name) }

    /// An attribute by its full name ("r:id"), else by local name ("id").
    public func attribute(_ key: String) -> String? {
        if let v = attributes[key] { return v }
        let want = Self.local(key)
        return attributes.first { Self.local($0.key) == want }?.value
    }

    public var elements: [PackageXMLElement] {
        children.compactMap { if case .element(let e) = $0 { return e } else { return nil } }
    }

    public func first(_ local: String) -> PackageXMLElement? { elements.first { $0.localName == local } }
    public func all(_ local: String) -> [PackageXMLElement] { elements.filter { $0.localName == local } }

    /// Every element below this one (depth first) with this local name.
    public func descendants(_ local: String) -> [PackageXMLElement] {
        var out: [PackageXMLElement] = []
        func walk(_ e: PackageXMLElement) {
            for c in e.elements {
                if c.localName == local { out.append(c) }
                walk(c)
            }
        }
        walk(self)
        return out
    }

    /// All the text inside, in order.
    public var text: String {
        children.map { node -> String in
            switch node {
            case .text(let t): return t
            case .element(let e): return e.text
            }
        }.joined()
    }

    static func local(_ name: String) -> String {
        guard let colon = name.lastIndex(of: ":") else { return name }
        return String(name[name.index(after: colon)...])
    }
}

public indirect enum PackageXMLNode: Sendable, Equatable {
    case element(PackageXMLElement)
    case text(String)
}

public enum PackageXML {
    /// The root element, or nil when the data isn't well-formed XML.
    public static func parse(_ data: Data) -> PackageXMLElement? {
        let builder = TreeBuilder()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else { return nil }
        return root
    }

    public static func parse(_ string: String) -> PackageXMLElement? { parse(Data(string.utf8)) }

    /// Escapes text for use inside XML or HTML.
    public static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(ch)
            }
        }
        return out
    }

    private final class TreeBuilder: NSObject, XMLParserDelegate {
        var stack: [PackageXMLElement] = []
        var root: PackageXMLElement?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            stack.append(PackageXMLElement(name: elementName, attributes: attributeDict, children: []))
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            guard let done = stack.popLast() else { return }
            if stack.isEmpty { root = done } else { stack[stack.count - 1].children.append(.element(done)) }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { appendText(string) }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            appendText(String(decoding: CDATABlock, as: UTF8.self))
        }

        private func appendText(_ string: String) {
            guard !stack.isEmpty else { return }
            if case .text(let previous)? = stack[stack.count - 1].children.last {
                stack[stack.count - 1].children[stack[stack.count - 1].children.count - 1] = .text(previous + string)
            } else {
                stack[stack.count - 1].children.append(.text(string))
            }
        }
    }
}
