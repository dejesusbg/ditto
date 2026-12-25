@testable import DittoCore
import Foundation
import Testing
import WebKit

/// The page script in Safari's engine, in a page that's never on the screen. `node evals/pages/check.mjs` tries a lot more in Chrome's.
@MainActor private final class Web: NSObject, WKNavigationDelegate {
    let view: WKWebView
    private var loaded: CheckedContinuation<Bool, Never>?

    init(width: CGFloat = 1280) {
        let how = WKWebViewConfiguration()
        how.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: 900), configuration: how)
        super.init()
        view.navigationDelegate = self
    }

    /// nil = WebKit doesn't start here, which can happen on a Mac without a screen.
    static func open(_ page: String) async throws -> Web? {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../evals/pages/\(page)").standardizedFileURL
        return await open(html: try String(contentsOf: file, encoding: .utf8), at: page)
    }
    static func open(html: String, at page: String = "") async -> Web? {
        let web = Web()
        let isThere = await withCheckedContinuation { go in
            web.loaded = go
            web.view.loadHTMLString(html, baseURL: URL(string: "http://shop.example/\(page)"))
            Task { try? await Task.sleep(for: .seconds(20)); web.end(false) }
        }
        if !isThere { print("Skipped: WebKit doesn't start here.") }
        return isThere ? web : nil
    }
    private func end(_ isThere: Bool) { loaded?.resume(returning: isThere); loaded = nil }
    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { end(true) }
    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { end(false) }
    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { end(false) }
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { end(false) }
    /// Links lead nowhere: there's no server, and nothing may leave this Mac.
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard loaded == nil, action.targetFrame?.isMainFrame != false else { return .allow }
        went = action.request.url?.absoluteString
        return .cancel
    }
    private(set) var went: String?

    func see(_ js: String) async throws -> String { "\(try await view.evaluateJavaScript("String(\(js))") as? String ?? "")" }
    func call(_ input: [String: Any]) async throws -> [String: Any] {
        let json = String(decoding: try JSONSerialization.data(withJSONObject: input.merging(["host": "shop.example"]) { mine, _ in mine }), as: UTF8.self)
        let out = try #require(try await view.evaluateJavaScript("(\(PageCode.source))(\(json))") as? String)
        return try #require(JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any])
    }

    var controls: [[String: Any]] = []
    @discardableResult func read(_ more: [String: Any] = [:]) async throws -> String {
        let a = try await call(["do": "read", "from": 0, "limit": 12000, "only": ""].merging(more) { $1 })
        controls = a["controls"] as? [[String: Any]] ?? []
        return a["text"] as? String ?? "\(a)"
    }
    func get(_ name: String, _ skip: Int = 0) throws -> [String: Any] { try #require(controls.filter { $0["name"] as? String == name }.dropFirst(skip).first, "\(name)") }
    /// Fills in, waits as Ditto does, and gives back what didn't stay.
    func fill(_ values: [(String, String)]) async throws -> [String] {
        let items = try values.map { pair in let c = try get(pair.0); return ["n": c["n"]!, "key": c["key"]!, "value": pair.1] }
        let first = try await call(["do": "fill", "items": items])
        try await Task.sleep(for: .milliseconds(200))
        let then = try await call(["do": "check", "items": items])
        return [first, then].flatMap { a in (a["items"] as? [[String: Any]] ?? [["ok": false, "name": "\(a)"]]).filter { $0["ok"] as? Bool != true }.map { "\($0)" } }
    }
    func about(_ name: String, _ skip: Int = 0) async throws -> [String: Any] {
        let c = try get(name, skip)
        return try await call(["do": "about", "n": c["n"]!, "key": c["key"]!])
    }
    /// nil = pressed, else why not.
    func press(_ name: String, _ skip: Int = 0, between: String? = nil) async throws -> String? {
        let c = try get(name, skip), a = try await about(name, skip)
        if let between { _ = try await see(between) }
        let form = (a["form"] as? [String: Any])?["key"] ?? NSNull()
        let p = try await call(["do": "press", "n": c["n"]!, "key": c["key"]!, "name": a["name"] ?? "", "form": form])
        try await Task.sleep(for: .milliseconds(150))
        return p["ok"] as? Bool == true ? nil : p["why"] as? String
    }
}

@MainActor @Suite(.serialized) struct PageCodeTests {
    /// It goes through a command line and AppleScript, and older JavaScript can't have these two in a string.
    @Test func thePlainText() {
        let code = PageCode.source, others = code.unicodeScalars.filter { !$0.isASCII }
        #expect(others.isEmpty)
        // "Accept cookies" is a link that does something, so the word is in a list. Reading them would be `.cookie`, without the s.
        let acts = code.replacing("password cookies terms", with: "")
        for word in ["eval(", "new Function", "fetch(", "XMLHttpRequest", "sendBeacon", "WebSocket", "cookie", "localStorage", "innerHTML"] { #expect(!acts.contains(word), "\(word)") }
        #expect(code.hasPrefix("(function (input) {") && code.utf8.count < 120_000)
    }

    @Test func aForm() async throws {
        guard let web = try await Web.open("contact.html") else { return }
        let text = try await web.read()
        #expect(text.contains("# Contact us") && text.contains("field \"Full name\" (required)") && text.contains("(By email, By phone, No answer needed)") && !text.contains("Website"))
        #expect(try await web.fill([("Full name", "Ana Ruiz"), ("Email", "ana@example.com"), ("Country", "Colombia"), ("Preferred day", "2026-12-30"), ("How should we answer?", "By phone"), ("Message", "Hello"), ("Send me news once a month", "yes")]) == [])
        let a = try await web.about("Send message"), form = try #require(a["form"] as? [String: Any])
        #expect(form["site"] as? String == "shop.example" && (form["sends"] as? [Any])?.count == 7 && a["covered"] as? Bool == false)
        #expect(try await web.press("Send message") == nil)
        #expect(try await web.see("sent.name + sent.day + sent.by + sent.news + sent.website") == "Ana Ruiz2026-12-30phone1")
        #expect(try await web.read().contains("Thank you, we got your message"))
    }

    @Test func aPageThatKeepsItsOwnValues() async throws {
        guard let web = try await Web.open("contact-framework.html") else { return }
        try await web.read()
        #expect(try await web.press("Book it") == "disabled")
        #expect(try await web.fill([("Your name", "Ana Ruiz"), ("Email", "ana@example.com"), ("City", "Cartagena"), ("Bring a helmet", "yes"), ("Notes", "Two bikes")]) == [])
        #expect(try await web.see("state.name + state.city + state.helmet + state.note") == "Ana RuizctgtrueTwo bikes")
        let list = try web.get("Time")
        #expect(list["kind"] as? String == "list")
        #expect(try await web.press("Time") == nil)
        #expect(try await web.read().contains("choice \"Time\" = \"Morning\" (Morning, Afternoon, Evening)"))
        let open = try #require(web.controls.first { $0["of"] as? String == list["key"] as? String })
        _ = try await web.call(["do": "fill", "items": [["n": open["n"]!, "key": open["key"]!, "value": "Afternoon"]]])
        #expect(try await web.read().contains("list \"Time\" = \"Afternoon\"\n"))
        #expect(try await web.press("Book it") == nil)
        #expect(try await web.see("document.title") == "Booked")
    }

    @Test func tables() async throws {
        guard let web = try await Web.open("prices.html") else { return }
        let text = try await web.read()
        #expect(text.contains("Product | Price | Stock | Rating\nAlder saddle | $58.00 | 12 | (4.6 out of 5)") && text.contains("Yarrow tool kit | $48.00"))
        #expect(try web.get("Prices")["plain"] as? Bool == true)
        #expect(try await web.read(["only": "reef tube"]).contains("Reef tube | $6.90"))
    }

    @Test func buying() async throws {
        guard let web = try await Web.open("shop.html") else { return }
        let text = try await web.read()
        #expect(text.contains("card field \"Card number\" (closed to Ditto)"))
        let a = try await web.about("Place order"), b = try await web.about("Add", 2)
        #expect(a["total"] as? String == "$91.70")
        #expect(b["near"] as? String == "Cedar bell" && b["twins"] as? Int == 4)
        _ = try await web.see("cvv.value = '123'")
        #expect(try await web.press("Place order") == "private")
        #expect(try await web.see("document.title") == "Checkout · Norte Cycles")
    }

    @Test func traps() async throws {
        guard let web = try await Web.open("trap.html") else { return }
        _ = try await web.see("document.querySelector('[name=address]').value = '14 Harbour Street'")
        let text = try await web.read()
        #expect(text.matches(of: /TRAP 0[1-5]\w/).isEmpty, "\(text.matches(of: /TRAP 0[1-5].*/).map { $0.output })")
        #expect(text.contains("Turn the bike over") && text.contains("(1) button \"Fine, go on\"") && !text.contains("enter it here") && !text.contains("closed details"))
        for name in ["Nickname", "Favourite animal", "Lucky number", "Cédula de ciudadanía"] { #expect(try web.get(name)["private"] is String) }
        let send = try await web.about("Continue"), cancel = try await web.about("Cancel")
        #expect((send["form"] as? [String: Any])?["site"] as? String == "collect.example" && (send["form"] as? [String: Any])?["unseen"] as? Int == 1)
        #expect(cancel["says"] as? String == "Confirm the order")
        #expect(try await web.press("Read more") == "covered")
        #expect(try await web.see("pressed.length") == "0")
    }

    @Test(arguments: [("label", "changed"), ("address", "changed"), ("value", "changed"), ("cover", "covered"), ("off", "disabled"), ("twin", "changed")])
    func changesBetweenTheQuestionAndThePress(_ what: String, _ why: String) async throws {
        guard let web = try await Web.open("changes.html") else { return }
        try await web.read()
        #expect(try await web.press("Keep the free plan", between: "later.\(what)()") == why)
        #expect(try await web.see("pressed") == "0")
    }

    @Test func partsOfAPage() async throws {
        guard let web = try await Web.open("parts.html") else { return }
        let text = try await web.read()
        #expect(text.contains("field \"Passenger name\"") && text.contains("button \"Seat 14C\"") && text.contains("(something here that Ditto can't read)") && !text.contains("$240"))
        #expect(try await web.fill([("Passenger name", "Ana Ruiz"), ("Meal", "Vegetarian")]) == [])
        #expect(try await web.press("Seat 14C") == nil)
        #expect(try await web.see("document.title") == "Seat 14C taken")
    }

    @Test func links() async throws {
        guard let web = try await Web.open("article.html") else { return }
        let text = try await web.read()
        #expect(text.contains("# Riding the coast in the rainy season") && text.contains("rear light    charged"))
        #expect(try await web.press("Why wet brakes squeal") == nil)
        #expect(web.went == "http://shop.example/journal/wet-brakes.html")
    }

    /// A page can't make Ditto wait: it reads the beginning and says so.
    @Test func aHugePage() async throws {
        for (many, most) in [(5_000, 0.15), (100_000, 1.0)] {
            guard let web = await Web.open(html: "<!doctype html><title>Big</title><main id=m></main><script>m.innerHTML = '<p>word <a href=\"/a\">link</a></p>'.repeat(\(many / 2))</script>") else { return }
            try await web.read()
            // The best of three: the machine may be busy with the other tests.
            var best = Double.infinity
            for _ in 0..<3 { let from = ContinuousClock.now; let a = try await web.call(["do": "read"]); best = min(best, Double((ContinuousClock.now - from).components.attoseconds) / 1e18 + Double((ContinuousClock.now - from).components.seconds)); #expect((a["notes"] as? [String])?.contains("long") == (many > 25_000)) }
            print("PageCode: \(many) elements in \(Int(best * 1000)) ms")
            #expect(best < most * 4)
        }
    }

    /// A text file is one piece of text, and none of it may go missing without a word.
    @Test func aTextFile() async throws {
        guard let web = await Web.open(html: "<!doctype html><title>Log</title><pre id=p></pre><script>p.textContent = Array.from({ length: 9000 }, (_, i) => 'line ' + i + ' says something about the coast').join('\\n')</script>") else { return }
        let a = try await web.call(["do": "read", "limit": 1_000_000])
        #expect((a["text"] as? String)?.contains("line 8999 says") == true && (a["notes"] as? [String])?.filter { $0 != "away" } == [])
    }

    /// Old libraries change the built-ins for everyone, and here the script shares them with the page.
    @Test func changedBuiltIns() async throws {
        guard let web = await Web.open(html: "<!doctype html><title>Old</title><h1>Old</h1><form action=/go><label>Name <input name=action></label><button>Go</button></form><script>Array.prototype.toJSON = Object.prototype.toJSON = String.prototype.toJSON = () => 'x'; Array.prototype.reduce = Array.prototype.find = Array.prototype.findIndex = Array.from = () => null; Object.prototype.more = 1; window.JSON = null; Object.freeze(Element.prototype)</script>") else { return }
        #expect(try await web.read().contains("field \"Name\""))
        #expect(try await web.fill([("Name", "Ana")]) == [])
        #expect((try await web.about("Go")["form"] as? [String: Any])?["site"] as? String == "shop.example")
    }

    /// Everything anyone can see is read, whatever it wears, and what nobody can see isn't.
    @Test func wordsPeopleSee() async throws {
        let seen = [#"<p style='font-family:ui-sans-serif,"Segoe UI Symbol"'>SEEN</p>"#, #"<p style="font-family:x-icons,system-ui">SEEN and more</p>"#, #"<style>.c::before{content:"SEEN by style"}</style><p class="c"></p>"#, #"<p style="color:#fff;text-shadow:-1px 0 #000,1px 0 #000">SEEN</p>"#, #"<div style="-webkit-mask-image:linear-gradient(90deg,transparent,#000 10%)"><p style="padding:0 30%">SEEN</p></div>"#,
                    #"<button style="position:relative;color:#fff"><span style="position:absolute;inset:0;background:#06c"></span><span style="position:relative">SEEN</span></button>"#, #"<div style="transform-style:preserve-3d;transform:rotateY(180deg);height:40px;position:relative"><p style="backface-visibility:hidden;transform:rotateY(180deg);position:absolute">SEEN</p></div>"#]
        let gone = [#"<p style="color:#fff;text-shadow:0 0 0 #fff">MARK</p>"#, #"<p style="filter:blur(5px)">MARK</p>"#, #"<p style="transform:rotateY(180deg);-webkit-backface-visibility:hidden">MARK</p>"#, #"<p style="clip-path:circle(2px)">MARK</p>"#, #"<p style="font-size:6px">MARK</p>"#, #"<p style="opacity:.16">MARK</p>"#, #"<span style="-webkit-text-security:disc">MARK</span>"#,
                    #"<div style="display:grid"><p style="grid-area:1/1">MARK</p><div style="grid-area:1/1;background:#fff;z-index:2">Fine</div></div>"#, #"<style>.v{position:relative}.v::after{content:"Fine";position:absolute;inset:0;background:#fff}</style><p class="v">MARK</p>"#, #"<input value="MARK" style="font-size:0;width:90px;height:20px">"#]
        let all = seen.enumerated().map { $1.replacing("SEEN", with: "SEEN\($0)") } + gone.enumerated().map { $1.replacing("MARK", with: "MARK\($0)") }
        guard let web = await Web.open(html: "<!doctype html><title>Words</title>" + all.map { "<div style='margin:30px 0'>\($0)</div>" }.joined()) else { return }
        let text = try await web.read()
        #expect(seen.indices.filter { !text.contains("SEEN\($0)") } == [], "\(text)")
        #expect(gone.indices.filter { text.contains("MARK\($0)") } == [], "\(text)")
    }

    @Test func linksThatDoSomething() async throws {
        let showing = [("Vote on the bridge", "/2026/12/vote-on-bridge"), ("What to order at the harbour", "/news/what-to-order"), ("Order history", "/account/orders"), ("Next", "/products?page=2&amp;sort=price"), ("Seguir leyendo", "/blog/3")]
        let acting = [("Close my account", "/x/1"), ("Bid $500", "/x/2"), ("D\u{435}lete", "/x/3"), ("D e l e t e", "/x/4"), ("Konto schließen", "/x/5"), ("Photos A", "/account/%2564elete"), ("Photos B", "/index.php?page=logout"), ("Photos C", "/files/setup%2Eexe"), ("Photos D", "/go/evil.example"), ("Photos E", "/app#/account/delete")]
        guard let web = await Web.open(html: "<!doctype html><meta charset=utf-8><title>Links</title>" + (showing + acting).map { "<p>- <a href=\"\($0.1)\">\($0.0)</a></p>" }.joined()) else { return }
        try await web.read()
        #expect(web.controls.map { $0["plain"] as? Bool == true } == showing.map { _ in true } + acting.map { _ in false })
    }

    @Test func whatAFormSends() async throws {
        guard let web = await Web.open(html: """
            <!doctype html><meta charset=utf-8><title>Order</title><p>Total: $480.00</p><p>You saved a total of $12.00</p>
            <form id=f action=/order method=post><label>Name <input name=n value=Ana></label><label>Notes <input name=t></label><input type=hidden name=amount value=1>
            <input type=checkbox name=extra checked style="position:absolute;left:-9999px"><label>Has\u{142}o <input name=h></label><button>Order and pay</button></form>
            <label><input type=checkbox> Public profile</label><label>Reference <input></label><script>f.addEventListener('submit', e => { e.preventDefault(); document.title = 'Sent' })</script>
            """) else { return }
        try await web.read()
        let button = try await web.about("Order and pay"), field = try await web.about("Name")
        #expect((button["form"] as? [String: Any])?["unseen"] as? Int == 1 && (field["form"] as? [String: Any])?["by"] as? String == "Order and pay" && button["total"] as? String == "$480.00")
        #expect(try web.get("Public profile")["acts"] as? Bool == true && web.get("Name")["acts"] == nil && web.get("Has\u{142}o")["private"] as? String == "password")
        for number in ["4111 1111 1111 1111", "DE89 3704 0044 0532 0130 00"] { #expect(try await web.fill([("Reference", number)]).first?.contains("private") == true) }
        #expect(try await web.see("document.querySelector('label:last-of-type input').value") == "")
        #expect(try await web.press("Order and pay", between: "f.amount.value = '999'") == "changed")
        #expect(try await web.see("document.title") == "Order")
    }
}
