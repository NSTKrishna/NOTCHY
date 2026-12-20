import Foundation

/// Splits code into coloured parts. One small scanner for every language an agent is likely to
/// write: comments, strings, numbers, keywords, types and calls, which is what makes code readable
/// at a glance. Not a parser; when it isn't sure, text stays plain.
public enum CodeHighlighter {
    public enum Kind: Equatable, Sendable {
        case plain, comment, string, number, keyword, type, call, property
    }

    public struct Token: Equatable, Sendable {
        public let kind: Kind
        public let text: String
    }

    /// Past this, colouring isn't worth the time.
    static let limit = 40_000

    /// The parts in order; joined, they are exactly `code`.
    public static func tokens(_ code: String, language: String?) -> [Token] {
        guard let grammar = Grammar(language), code.utf8.count <= limit else { return [Token(kind: .plain, text: code)] }
        let text = Array(code)
        var tokens: [Token] = [], plain = "", index = 0

        func flush() {
            if !plain.isEmpty { tokens.append(Token(kind: .plain, text: plain)) }
            plain = ""
        }
        func add(_ kind: Kind, to end: Int) {
            flush()
            tokens.append(Token(kind: kind, text: String(text[index..<end])))
            index = end
        }
        func starts(_ word: String, at position: Int) -> Bool {
            let word = Array(word)
            return position + word.count <= text.count && text[position..<position + word.count].elementsEqual(word)
        }
        func find(_ word: String, from position: Int) -> Int? {
            var position = position
            while position + word.count <= text.count {
                if starts(word, at: position) { return position + word.count }
                position += 1
            }
            return nil
        }

        while index < text.count {
            let character = text[index]

            if let (_, close) = grammar.blockComments.first(where: { starts($0.0, at: index) }) {
                add(.comment, to: find(close, from: index + 2) ?? text.count)
                continue
            }
            if grammar.lineComments.contains(where: { starts($0, at: index) }),
               // In a shell, # only starts a comment after a space: not in `$#` or a URL.
               character != "#" || index == 0 || text[index - 1].isWhitespace {
                var end = index
                while end < text.count, !text[end].isNewline { end += 1 }
                add(.comment, to: end)
                continue
            }
            if grammar.quotes.contains(character) {
                let triple = String(repeating: character, count: 3)
                if character != "`", starts(triple, at: index) {
                    add(.string, to: find(triple, from: index + 3) ?? text.count)
                    continue
                }
                var end = index + 1
                while end < text.count, text[end] != character, character == "`" || !text[end].isNewline {
                    end += text[end] == "\\" ? 2 : 1
                }
                // Never closed: an apostrophe, or a line still being written.
                if end >= text.count || text[end] != character {
                    if character == "'" { plain.append(character); index += 1; continue }
                    end = min(end, text.count) - 1
                }
                var next = end + 1
                while next < text.count, text[next] == " " { next += 1 }
                let isKey = grammar.hasKeys && next < text.count && text[next] == ":"
                add(isKey ? .property : .string, to: end + 1)
                continue
            }
            if character.isNumber, index == 0 || !isWord(text[index - 1]) {
                var end = index
                while end < text.count, isWord(text[end]) || (text[end] == "." && end + 1 < text.count && text[end + 1].isNumber) { end += 1 }
                add(.number, to: end)
                continue
            }
            if isWord(character) || ((character == "@" || character == "$") && index + 1 < text.count && isWord(text[index + 1])) {
                var end = index + 1
                while end < text.count, isWord(text[end]) { end += 1 }
                let word = String(text[index..<end])
                if character == "@" { add(.keyword, to: end); continue }
                if character == "$" { add(.property, to: end); continue }
                let key = grammar.ignoresCase ? word.lowercased() : word
                // `trimming(in: …)`: before a colon, Swift's words are only labels.
                let isLabel = grammar.hasLabels && word != "default" && end < text.count && text[end] == ":"
                if grammar.keywords.contains(key), !isLabel { add(.keyword, to: end); continue }
                if grammar.hasKeys, end < text.count, text[end] == ":" || (text[end] == " " && starts(" =", at: end)) {
                    add(.property, to: end)
                    continue
                }
                if grammar.marksNames, end < text.count, text[end] == "(", !word.first!.isUppercase { add(.call, to: end); continue }
                if grammar.marksNames, word.first!.isUppercase, word.count > 1, word.contains(where: \.isLowercase) {
                    add(.type, to: end)
                    continue
                }
                plain += word
                index = end
                continue
            }
            plain.append(character)
            index += 1
        }
        flush()
        return tokens
    }

    private static func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }

    /// What to call a language above its code: "Swift", "Terminal".
    public static func displayName(_ language: String?) -> String? {
        guard let language = language?.split(separator: " ").first.map(String.init), !language.isEmpty else { return nil }
        switch language.lowercased() {
        case "bash", "sh", "zsh", "shell", "console", "shellsession", "shell-session": return "Terminal"
        case "js", "javascript", "mjs": return "JavaScript"
        case "ts", "typescript": return "TypeScript"
        case "jsx": return "JSX"
        case "tsx": return "TSX"
        case "py", "python": return "Python"
        case "rb", "ruby": return "Ruby"
        case "rs", "rust": return "Rust"
        case "go", "golang": return "Go"
        case "cpp", "c++", "cc": return "C++"
        case "c", "h": return "C"
        case "cs", "csharp", "c#": return "C#"
        case "objc", "objective-c": return "Objective-C"
        case "kt", "kotlin": return "Kotlin"
        case "php": return "PHP"
        case "yml", "yaml": return "YAML"
        case "md", "markdown": return "Markdown"
        case "json", "jsonc", "json5", "html", "css", "scss", "sql", "xml", "toml", "svg", "ini", "csv": return language.uppercased()
        case "text", "txt", "plaintext", "plain": return nil
        default: return language.prefix(1).uppercased() + language.dropFirst()
        }
    }

    private struct Grammar {
        var lineComments: [String] = ["//"]
        var blockComments: [(String, String)] = [("/*", "*/")]
        var quotes: Set<Character> = ["\"", "'"]
        var keywords: Set<String> = []
        var ignoresCase = false
        /// `key: value`, as in JSON and CSS.
        var hasKeys = false
        /// Arguments named with the language's own words, as in Swift.
        var hasLabels = false
        /// Colours calls and capitalised names.
        var marksNames = true

        init?(_ language: String?) {
            guard let language = language?.lowercased().split(separator: " ").first.map(String.init) else { return nil }
            switch language {
            case "swift":
                quotes = ["\""]; hasLabels = true
                keywords = Self.words("""
                    actor any as associatedtype async await break case catch class continue default defer deinit do else enum extension \
                    fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated lazy let \
                    mutating nil nonisolated open operator override private protocol public repeat required rethrows return self Self set \
                    some static struct subscript super switch throw throws true try typealias unowned var weak where while
                    """)
            case "js", "javascript", "mjs", "jsx", "ts", "typescript", "tsx", "vue", "svelte":
                quotes = ["\"", "'", "`"]
                keywords = Self.words("""
                    abstract any as async await boolean break case catch class const continue declare default delete do else enum export \
                    extends false finally for from function get if implements import in instanceof interface keyof let namespace never new \
                    null number of private protected public readonly return satisfies set static string super switch this throw true try type \
                    typeof undefined unknown var void while yield
                    """)
            case "py", "python":
                lineComments = ["#"]; blockComments = []
                keywords = Self.words("""
                    and as assert async await break case class continue def del elif else except False finally for from global if import in is \
                    lambda match None nonlocal not or pass raise return self True try while with yield
                    """)
            case "rb", "ruby":
                lineComments = ["#"]; blockComments = []
                keywords = Self.words("""
                    alias and begin break case class def do else elsif end ensure false for if in module next nil not or redo require rescue \
                    retry return self super then true unless until when while yield
                    """)
            case "go", "golang":
                quotes = ["\"", "'", "`"]
                keywords = Self.words("""
                    any bool break byte case chan const continue default defer else error fallthrough false for func go goto if import int \
                    interface map nil package range return rune select string struct switch true type var
                    """)
            case "rs", "rust":
                quotes = ["\""]
                keywords = Self.words("""
                    as async await bool break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut \
                    pub ref return self Self static str struct super trait true type unsafe use usize where while
                    """)
            case "c", "h", "cpp", "c++", "cc", "cs", "csharp", "c#", "java", "kt", "kotlin", "objc", "objective-c", "dart", "scala", "php":
                keywords = Self.words("""
                    abstract as auto bool boolean break byte case catch char class companion const constexpr continue data default delete do \
                    double echo else enum explicit export extends extern false final finally float for foreach fun function goto if implements \
                    import in include inline instanceof int interface internal is let long namespace new null nullptr object operator override \
                    package private protected public readonly return sealed short signed sizeof static string struct super switch template this \
                    throw throws true try typedef typename union unsigned use using val var virtual void volatile when while
                    """)
            case "bash", "sh", "zsh", "shell", "console", "shellsession", "shell-session", "fish", "dockerfile", "docker", "makefile", "make":
                lineComments = ["#"]; blockComments = []; marksNames = false
                keywords = Self.words("""
                    if then else elif fi for while until do done case esac in function return export local source sudo cd echo exit \
                    FROM RUN COPY ADD CMD ENTRYPOINT ENV WORKDIR EXPOSE ARG
                    """)
            case "json", "jsonc", "json5":
                hasKeys = true; marksNames = false; keywords = ["true", "false", "null"]
            case "yaml", "yml", "toml", "ini", "env":
                lineComments = ["#"]; blockComments = []; hasKeys = true; marksNames = false
                keywords = ["true", "false", "null", "yes", "no"]
            case "css", "scss", "less":
                hasKeys = true; marksNames = false
            case "sql":
                lineComments = ["--"]; ignoresCase = true; marksNames = false
                keywords = Self.words("""
                    add alter and as asc begin by case commit create default delete desc distinct drop else end exists foreign from group having \
                    in index inner insert into is join key left like limit not null offset on or order outer primary references right select \
                    set table then union unique update values view when where with
                    """)
            case "html", "xml", "svg":
                lineComments = []; blockComments = [("<!--", "-->")]; marksNames = false
            case "lua":
                lineComments = ["--"]; blockComments = []
                keywords = Self.words("and break do else elseif end false for function if in local nil not or repeat return then true until while")
            default:
                return nil
            }
        }

        private static func words(_ list: String) -> Set<String> { Set(list.split(whereSeparator: \.isWhitespace).map(String.init)) }
    }
}
