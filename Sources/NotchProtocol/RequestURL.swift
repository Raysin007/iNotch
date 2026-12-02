import Foundation

/// The URL scheme form of a request, so `notch://push?title=Deploying&progress=40`
/// and the JSON line `{"command":"push","title":"Deploying","progress":40}`
/// mean the same thing. The app's URL handler and the tests share this parser.
extension Request {
    /// The scheme the bundled app registers in its Info.plist.
    public static let urlScheme = "notch"

    /// Parses `notch://<command>?<fields>`. Returns nil when the scheme is not
    /// `notch`, the command is unknown, or a field has a value that cannot be
    /// read (for example `progress=lots`). Unknown field names are ignored so
    /// newer clients can talk to older apps.
    ///
    /// Swift note: a failable initialiser (`init?`) returns nil instead of
    /// throwing, which fits a parser whose only answer is "valid or not".
    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Request.urlScheme
        else { return nil }

        // `notch://push?...` puts the command in the host. `notch:/push` or
        // `notch:///push` puts it in the path. Accept both.
        var name = components.host ?? ""
        if name.isEmpty {
            name = components.path.split(separator: "/").first.map(String.init) ?? ""
        }
        guard let command = Command(rawValue: name.lowercased()) else { return nil }

        var request = Request(command: command)
        for item in components.queryItems ?? [] {
            let value = item.value ?? ""
            switch item.name.lowercased() {
            case "id": request.id = value
            case "title": request.title = value
            case "subtitle": request.subtitle = value
            case "icon": request.icon = value
            case "source": request.source = value
            case "url": request.url = value
            case "duration":
                guard let number = Double(value) else { return nil }
                request.duration = number
            case "progress":
                guard let number = Double(value) else { return nil }
                request.progress = number
            case "timeout":
                guard let number = Double(value) else { return nil }
                request.timeout = number
            case "sound":
                guard let flag = Request.parseFlag(value) else { return nil }
                request.sound = flag
            default:
                continue
            }
        }
        self = request
    }

    /// Reads the usual spellings of a boolean in a query string. A bare
    /// `&sound` with no value counts as true.
    static func parseFlag(_ value: String) -> Bool? {
        switch value.lowercased() {
        case "", "1", "true", "yes", "on": return true
        case "0", "false", "no", "off": return false
        default: return nil
        }
    }

    /// The reverse direction, handy for docs and tests: the `notch://` link
    /// that would produce this request. (`url` itself is the link the
    /// activity opens when clicked.)
    public var schemeURL: URL? {
        var components = URLComponents()
        components.scheme = Request.urlScheme
        components.host = command.rawValue
        var items: [URLQueryItem] = []
        if let id { items.append(URLQueryItem(name: "id", value: id)) }
        if let title { items.append(URLQueryItem(name: "title", value: title)) }
        if let subtitle { items.append(URLQueryItem(name: "subtitle", value: subtitle)) }
        if let progress { items.append(URLQueryItem(name: "progress", value: Request.number(progress))) }
        if let icon { items.append(URLQueryItem(name: "icon", value: icon)) }
        if let source { items.append(URLQueryItem(name: "source", value: source)) }
        if let sound { items.append(URLQueryItem(name: "sound", value: sound ? "1" : "0")) }
        if let timeout { items.append(URLQueryItem(name: "timeout", value: Request.number(timeout))) }
        if let url { items.append(URLQueryItem(name: "url", value: url)) }
        if let duration { items.append(URLQueryItem(name: "duration", value: Request.number(duration))) }
        components.queryItems = items.isEmpty ? nil : items
        return components.url
    }

    /// "40" rather than "40.0" when the value is whole.
    private static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
