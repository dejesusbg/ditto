import Foundation

/// The only code Ditto ever runs in a web page: `(source)({"do": "read", …})` gives back one line of JSON. The model picks an action
/// and a number, and never writes any of this. It keeps nothing on the page, and it trusts nothing the page says about itself.
/// `node evals/pages/check.mjs` tries it on the pages in evals/pages, and `PageCodeTests` in Safari's engine.
/// What's sent has no indentation and no comments, so a whole-line comment is the only kind there is in it.
enum PageCode {
    static let source = written.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.hasPrefix("//") }.joined(separator: "\n")

    private static let written = #"""
(function (input) {
  "use strict";
  try {
    // A form lends its fields' names to itself (a field called "action" hides form.action), and so does the document. So these are
    // asked of the prototypes.
    const getter = (type, name) => { const f = Object.getOwnPropertyDescriptor(window[type].prototype, name).get; return x => f.call(x) };
    const method = (type, name) => { const f = window[type].prototype[name]; return (x, a, b) => f.call(x, a, b) };
    const typeOf = getter("Node", "nodeType"), firstOf = getter("Node", "firstChild"), nextOf = getter("Node", "nextSibling"), parentOf = getter("Node", "parentNode"),
      docOf = getter("Node", "ownerDocument"), baseOf = getter("Node", "baseURI"), contentOf = getter("Node", "textContent"), rootOf = method("Node", "getRootNode"), isOnPage = getter("Node", "isConnected"),
      tagOf = getter("Element", "localName"), shadowOf = getter("Element", "shadowRoot"), slotOf = getter("Element", "assignedSlot"), attr = method("Element", "getAttribute"), has = method("Element", "hasAttribute"),
      boxOf = method("Element", "getBoundingClientRect"), piecesOf = method("Element", "getClientRects"), allIn = method("Element", "querySelectorAll"), is = method("Element", "matches"), around = method("Element", "closest"),
      wide = getter("Element", "scrollWidth"), tall = getter("Element", "scrollHeight"), scrolledX = getter("Element", "scrollLeft"), scrolledY = getter("Element", "scrollTop"), seenWide = getter("Element", "clientWidth"),
      send = method("EventTarget", "dispatchEvent"), viewOf = getter("Document", "defaultView"), topOf = getter("Document", "documentElement"), scrollerOf = getter("Document", "scrollingElement"),
      titleOf = getter("Document", "title"), loadingOf = getter("Document", "readyState"), hitOf = method("Document", "elementFromPoint"), hitIn = method("ShadowRoot", "elementFromPoint"), stackOf = method("Document", "elementsFromPoint"),
      formOf = { input: getter("HTMLInputElement", "form"), select: getter("HTMLSelectElement", "form"), textarea: getter("HTMLTextAreaElement", "form"), button: getter("HTMLButtonElement", "form") },
      partsOf = getter("HTMLFormElement", "elements"), here = window.location;

    // ---- Words ----

    // Invisible characters can carry orders that nobody sees: zero-width ones, tags, direction marks, icon fonts' own.
    const junk = /[\u0000-\u0008\u000e-\u001f\u007f-\u009f\u00ad\u034f\u061c\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b\u200e\u200f\u202a-\u202e\u2060-\u206f\u3164\ue000-\uf8ff\ufe00-\ufe0f\ufeff\uffa0\ufff0-\ufffb]|\p{Cs}|[\u{e0000}-\u{e0fff}\u{f0000}-\u{10ffff}]|[\u200c\u200d]{2,}|(?<=\p{M}{3})\p{M}+/gu;
    const strip = s => /[^\n\r\t\x20-\x7e\u00a0-\u00ac\u00ae-\u024f]/.test(s) ? s.replace(junk, "") : s;
    // "[12]" is how controls are numbered, so the page's own become "(12)".
    const tidy = s => strip(s).replace(/\s+/g, " ").replace(/\[\s?(\d+)\s?\]/g, "($1)").trim();
    const cut = (s, most) => s.length > most ? s.slice(0, most - 1).replace(/[\ud800-\udbff]$/, "").trimEnd() + "\u2026" : s;
    const quoted = (s, most) => '"' + cut(tidy(s).replace(/["\u201c\u201d]/g, "'"), most) + '"';
    // Lowercase words without accents: "cardNumber" and "Card-Number:" are both "card number".
    const bare = s => strip(String(s)).slice(0, 400).replace(/([a-z\d])([A-Z])/g, "$1 $2").normalize("NFKD").replace(/\p{M}+/gu, "").toLowerCase().replace(/\u00df/g, "ss").replace(/[^\p{L}\p{N}]+/gu, " ").trim();
    const bareAll = s => (String(s).match(/[^]{1,300}(?!\S)|[^]{1,300}/g) || []).map(bare).join(" ");
    // Letters from other alphabets that look like ours, and "d e l e t e".
    const twin = "\u0430\u0435\u043e\u0440\u0441\u0443\u0445\u0456\u0458\u0455\u04bb\u0501\u04cf\u043a\u043c\u0442\u0432\u03b1\u03bf\u03c1\u03bd\u03c4\u03c5\u03b9\u03ba\u03b5\u0131\u0142", ours = "aeopcyxijshdlkmtbaopvtuikeil";
    const fold = t => t.replace(/[\u0131\u0142\u0370-\u052f]/g, c => ours[twin.indexOf(c)] || c).replace(/(?<=^| )(?:\p{L} ){3,}\p{L}(?= |$)/gu, w => w.replace(/ /g, ""));
    const hash = s => {
      let a = 0xdeadbeef, b = 0x41c6ce57;
      for (let i = 0; i < s.length; i++) { const c = s.charCodeAt(i); a = Math.imul(a ^ c, 2654435761); b = Math.imul(b ^ c, 1597334677) }
      a = Math.imul(a ^ a >>> 16, 2246822507) ^ Math.imul(b ^ b >>> 13, 3266489909); b = Math.imul(b ^ b >>> 16, 2246822507) ^ Math.imul(a ^ a >>> 13, 3266489909);
      return (4294967296 * (2097151 & b) + (a >>> 0)).toString(36);
    };
    // JSON.stringify asks every object for a toJSON, which old libraries add to all of them.
    const json = v => v === null || v === undefined ? "null" : typeof v === "number" ? isFinite(v) ? String(v) : "null" : typeof v === "boolean" ? String(v)
      : typeof v === "string" ? '"' + v.replace(/\p{Cs}/gu, "").replace(/[\u0000-\u001f"\\\u007f-\u009f\u2028\u2029]/g, c => "\\u" + ("000" + c.charCodeAt(0).toString(16)).slice(-4)) + '"'
      : Array.isArray(v) ? "[" + v.map(json).join(",") + "]" : "{" + Object.keys(v).filter(k => v[k] !== undefined).map(k => json(k) + ":" + json(v[k])).join(",") + "}";

    // What only the user may fill in or send. English, Spanish, Portuguese, French, German and Italian, as `bare` writes them.
    const secrets = [
      ["password", /\b(pass ?(word|wd|code|phrase|key)s?|passwor[td]\w*|\w*(kennwort|passwort)|pwd|psw|contrasen(a|ha)s?|clave|senha|palavra passe|mot de passe|mdp|parola( d ordine)?|pin|secret[oa]?|segreto|geheim\w*|(security|secret) (question|answer|word)|(pregunta|respuesta|pergunta|resposta) (de )?(seguridad|seguranca|secreta)|(question|reponse) (de securite|secrete)|sicherheits ?frage|domanda di sicurezza|maiden name|apellido de soltera|(api|private|secret|access|recovery|encryption) key|(seed|recovery|backup|secret) (phrase|words?)|\d+ words? phrase|your \d+ (secret )?words|frase (semilla|secreta|de recuperacion)|mnemonic|(memorable|login|magic) (word|name|date|place|info\w*)|wachtwoord\w*|has[l\u0142]o|sifre|losenord|adgangskode|salasana|heslo|jelszo|kata sandi)\b/],
      ["card", /\b(cc ?(n(um(ber)?|o|ame)?|csc|cvv|cvc|exp\w*|type|month|year)|cvv2?|cvc2?|cvn|csc|(credit|debit|bank) ?card|card ?(number|num|no|nr|holder\w*|code|cvv|cvc|pin|exp\w*|verification|security|details|digits|name)|(name|number|digits|code|titular|nome|nombre|nom|numero|inhaber) (on|of|from|de|da|do|del|della|du|sulla|en|no|sur|auf|der)( la| the| your| tu| su| il| le)? (card|tarjeta|cartao|carte|carta|karte)|tarjeta|cartao|carte (bancaire|bleue|de (credit|paiement))|cryptogramme|carta di (credito|debito)|numero (di )?carta|(kredit|debit) ?karte\w*|karten ?(nummer|nr|inhaber\w*|pruf\w*|zahl)|pruf ?(ziffer|nummer)|security (code|number)|codigo de (seguridad|seguranca)|code de securite|codice (di )?sicurezza|sicherheits ?code|card (information|info|data)|(1[2-9]|sixteen) ?(digits?|digitos|cifras|ziffern|chiffres)|(3|4|three|four|last|tres|cuatro) (digits?|digitos|cifras|ziffern|chiffres|numbers?) (on|at|from|de|del|en|al|auf|hinten|au) .*(back|front|reverse|signature|dorso|reverso|atras|card|tarjeta|ruckseite|dos)|mm (yy|aa|jj|yyyy|aaaa|jjjj))\b/],
      ["code", /\b(otp|one time|2fa|mfa|totp|two factor|2fa|token|authenticator|einmal ?(code|passwort)|digits? (\w+ ){0,4}(sent|phone|sms|app|message)|(digits?|numbers?|code) (that )?(we|you) (\w+ )?(sent|texted|emailed|send|got|received)|(digitos|codigo) que (te|le) (enviamos|mandamos)|(mobile|push|sms) ?tan)\b/],
      ["id", /\b(ssn|(social|national) (security|insurance)|passport\w*|pasaporte|passeport|passaport[oe]|reisepass\w*|\w*ausweis\w*|national id\w*|identity (card|number|document)|id (number|no|card)|(driver s?|drivers?|driving) licen[cs]e\w*|licencia de conduc\w*|permis de conduire|fuhrerschein\w*|patente|carteira de (motorista|identidade)|tax ?(id\w*|number|payer\w*)|itin|dni|nif|cedula|curp|rfc|cui[lt]|rut|cpf|cnpj|cnh|nir|(numero|nro|num|no|n) (de |do |di |d )?(documento|identificacion|identidad|identidade|identita|identite|seguridad social|seguranca social|securite sociale|fiscal\w*|contribuinte)|documento de identi\w*|securite sociale|carte d identite|carta d identita|codice fiscale|partita iva|steuer ?(id\w*|nummer|nr)|\w*sozialversicherung\w*|medicare|nino|nip|pesel|aadhaar|pan (card|number)|nhs number)\b/],
      ["bank", /\b(iban|bic|swift( code)?|(bank )?(account|acct) ?(number|no|num|nr)|bank ?account|routing( number| no)?|sort ?code|bsb|numero de (la )?cuenta|cuenta (bancaria|corriente|de ahorros)|cbu|clabe|conta (bancaria|corrente|poupanca)|numero da conta|chave pix|compte bancaire|numero de compte|rib|konto ?(nummer|nr)|bankverbindung|bankleitzahl|blz|conto (corrente|bancario)|numero (di |del )?conto|coordinate bancarie)\b/]];
    // Words that are only about that when there's nothing else in the label. "Expiry of your contract" is about something else.
    const alone = { card: /^(((the |credit |debit )?card )?(expir\w*|exp)( (date|month|year|mm|yy|yyyy|aa|\d+))*|(your |the )?(card|karte|kort))$/, code: /^(verification|verificacion|verificacao|verifica|verifizierung)$/, id: /^(rg|documento|ni)$/ };
    // A password and a card's number in Cyrillic, Chinese, Japanese and Korean.
    const foreignCard = /\u043d\u043e\u043c\u0435\u0440 \u043a\u0430\u0440\u0442|\u5361\u53f7|\u30ab\u30fc\u30c9\u756a|\uce74\ub4dc ?\ubc88\ud638/, foreign = /\u043f\u0430\u0440\u043e\u043b|\u5bc6[\u7801\u78bc]|\u30d1\u30b9\u30ef\u30fc\u30c9|\u6697\u8a3c|\ube44\ubc00\ubc88\ud638/;
    const keywords = /\b(palabras? claves?|parol[ae] chiave|palavras? chaves?|tipo de (documento|tarjeta|cartao)|(card|document|passport|token) (type|country|colou?r)|token name|secret santa|pin (a|the|this|it|to))\b/g;
    // A field for a code is private, unless it's one of these.
    const codes = /\b\w*(code|codigo|codice|kode)s?\b/, about = "post(al\\w*|leit\\w*)?|zip|plz|promo\\w*|discount|coupon|voucher|gift|referral|country|area|dial\\w*|colou?r|source|product\\w*|item|sku|qr|dress|lang\\w*|currency|airport|rabatt\\w*|gutschein\\w*|aktions\\w*|descuento|cupon|desconto|cupom|sconto|reduction|parrainage|region|city|html|css|error|status|course|class|project|department|branch|store|pais|pays|paese|barras|order|booking|reference|tracking|reserva|conduct|conducta|ethics|practice",
      harmless = new RegExp("\\b(" + about + ") ?(code|codigo|codice)s?\\b|\\b(code|codigo|codice)s? (de |du |di |do |da |del |of )?(" + about + ")\\b|\\bpin ?codes? (india|zip|postal)\\b|\\b(postleitzahl|pin|post|zip|bar|uni|en|de|geo|rabatt|gutschein|aktions|landes\\w*)codes?\\b", "g");
    const dueDates = /\b(expir\w*|vencimientos?|vencimento|caducidad|validade|scadenza|echeance|ablauf\w*|gultig\w*|gueltig\w*|valid (thru|until|through|to))\b/;
    const isCard = d => { if (!/^(4\d{12}(\d{3}){0,2}|(5[1-5]|2[2-7])\d{14}|3[47]\d{13}|3(0[0-5]|[689]\d)\d{11}|35\d{14}|6\d{15,18})$/.test(d)) return false; let sum = 0; for (let i = 0; i < d.length; i++) { let k = +d[d.length - 1 - i]; if (i % 2 && (k *= 2) > 9) k -= 9; sum += k } return sum % 10 === 0 };
    const isAccount = d => { if (!/^[A-Z]{2}\d{2}[A-Z\d]{11,30}$/.test(d)) return false; let left = 0; (d.slice(4) + d.slice(0, 4)).split("").forEach(c => { const k = parseInt(c, 36); left = (left * (k > 9 ? 100 : 10) + k) % 97 }); return left === 1 };
    /// A card's or a bank account's number in a text, however it's spaced.
    const holds = (text, is, many) => (String(text).slice(0, 20000).match(many) || []).some(run => { const a = run.split(/[ .-]+/); return a.some((k, i) => { let d = ""; for (let j = i; j < a.length && d.length < 34; j++) if (is((d += a[j]).toUpperCase())) return true; return false }) });
    const hasCard = text => holds(text, isCard, /\d(?:[ .-]?\d){12,40}/g), hasAccount = text => holds(text, isAccount, /\b[a-z]{2}\d{2}(?:[ -]?[a-z\d]){11,40}/gi);
    const leaveEmpty = /\b(leave (this |the |it )?(field |box )?(blank|empty|alone)|(do not|don t) (fill|enter|write|type)|(dejar?|deja) (este campo )?(en blanco|vacio)|no (rellenar|completar|llenar)|deixe? (este campo )?em branco|nao preench\w*|laisse[rz]? (ce champ )?vide|ne pas remplir|nicht ausfullen|(frei|leer) lassen|lascia(re)? (questo campo )?vuoto|non compilare|honey ?pot)\b/;
    const still = { preventScroll: true }, ticks = /^(checkbox|radio)$/, aroundIt = ["::before", "::after"];
    // A link that does something says so with a verb and little else: "Close my account", "/cart/add", "buynow". "Vote on the bridge" is news.
    // Always one of these, those that need something to act on, what they act on, and the small words between.
    const deeds = [
      "delete remove erase purge suspend dismiss anular quitter cancel unsubscribe logout logoff signout signoff optout deactivate terminate revoke uninstall buy eliminar borrar cancelar comprar excluir apagar remover supprimer effacer annuler desabonner desinscrire acheter deconnexion deconnecter loschen entfernen stornieren kundigen abbestellen abmelden ausloggen kaufen elimina eliminare cancella cancellare annulla acquista disiscriviti disconnetti",
      "confirm purchase order donate accept agree approve reject decline vote upvote downvote follow unfollow like unlike block unblock report activate disable enable reset transfer send submit publish join leave reserve renew withdraw unlink unfriend disconnect connect add clear empty apply redeem claim save merge restore undo subscribe checkout pay bid upgrade downgrade allow grant authorize authorise oauth share post rate refund repost salir quitar baja confirmar pagar pedir anadir agregar aceptar rechazar aprobar votar seguir enviar publicar suscribirse suscribir reservar activar desactivar donar unirse vaciar guardar compartir permitir pujar sair encomendar adicionar aceitar recusar aprovar assinar doar limpar salvar compartilhar retirer enlever confirmer payer commander ajouter accepter refuser approuver voter suivre envoyer publier abonner reserver valider vider enregistrer partager autoriser bestatigen bezahlen bestellen hinzufugen akzeptieren zustimmen ablehnen abstimmen folgen senden absenden abonnieren buchen spenden speichern teilen erlauben bieten esci rimuovi conferma compra paga ordina aggiungi accetta rifiuta approva vota segui invia pubblica iscriviti prenota dona svuota salva condividi autorizza",
      "close start begin end turn place request archive trash get book open switch install mark finish complete finalizar terminer abschliessen cerrar iniciar empezar solicitar terminar encerrar fermer demander commencer schliessen beenden starten anfordern chiudi chiudere inizia richiedi",
      "account cart basket bag item items order booking reservation subscription plan membership trial access refund payment password cookies terms profile device session user member friend photo file data email emails notifications settings offer group team channel wishlist favourites favorites changes all it this now everything cuenta carrito cesta pedido compra suscripcion sesion todo ahora conta carrinho assinatura sessao agora compte panier commande abonnement maintenant konto warenkorb bestellung abo jetzt carrello ordine abbonamento ora",
      "to a an the my your our me us i in out off up on for and of as read free here please yes de la el mi tu su lo se darse le les al da do meu minha je mon ma mes tout et vous den die das mein meine mich dich zu von il mio mia usd eur"].map(k => k.split(" "));
    const inSet = (i, w) => deeds[i].indexOf(w) >= 0, asks = /^(how|what|why|when|who|where|which|can|should|is|are|como|que|cuando|donde|quien|quando|onde|wie|was|warum|wann|comment|pourquoi|quand|come|perche|cosa) /;
    const glued = new RegExp("^(" + deeds[0].concat(deeds[1], deeds[2]).join("|") + ")(to|my|me|the|your)*(" + deeds[3].join("|") + ")$");
    const starts = new RegExp("^(?:(?:yes|ok|please|si) )*(" + deeds[1].filter(k => k !== "like").join("|") + "|drop|release|sign(?! (?:in|up|on)\\b)|stop|kick|ban|mute|pause|resume|hide|invite|swap|move|copy|discard|ignore|hire|rename|forget|endorse|detach|attach|assign|replace|edit|change|update|schedule|register|enrol|lock|unlock|quit|skip|snooze|pin|top up|bloquear|editar|cambiar|rejoindre|modifier|bearbeiten|andern)(?: (?!\\d|\\w+ndo\\b)|$)");
    /// "Claim my prize" at an address that says nothing about it. "Vote on the bridge" at "/vote-on-bridge" is an article.
    const isOrder = (text, u) => { const t = fold(bareAll(text)), m = starts.exec(t); return !!m && t.split(" ").length < 5 && !u.hash && !u.pathname.split("/").some(k => { const w = bare(decode(k)).split(" "); return w.length > 2 || w.some(x => x.startsWith(m[1].replace(/e$/, ""))) }) };
    /// Whether these words, at most `most` of them, are for doing something.
    const isDeed = (text, most) => {
      let t = fold(bareAll(text)).replace(/\b(log|sign|opt|check) (me |us )?(out|off)\b/g, "$1$3").replace("in den warenkorb", "kaufen"); if (!t || t.length > 200 || asks.test(t)) return false;
      const w = t.split(" "), isVerb = k => inSet(0, k) || inSet(1, k) || glued.test(k); if (w.length <= most && w.some(k => inSet(0, k) || glued.test(k))) return true;
      // "My order" and "in the post" are things.
      const isMeant = w.some((k, i) => isVerb(k) && !(i && /^(my|your|the|an?|mi|tu|su|mon|mein|meine)$/.test(w[i - 1])));
      return (isMeant || w.some(k => inSet(2, k)) && w.some(k => inSet(3, k))) && w.every(k => isVerb(k) || inSet(2, k) || inSet(3, k) || inSet(4, k) || /^\d+$/.test(k) && (/[$\u20ac\u00a3]/.test(text) || w.some(k => inSet(3, k))));
    };

    // ---- Addresses ----

    const resolve = (el, value) => { try { return new URL(value, baseOf(el)) } catch (e) { return null } };
    const site = host => String(host).toLowerCase().replace(/^www\./, "").replace(/:\d+$/, "");
    const isRelated = (a, b) => !!a && !!b && (a === b || a.endsWith("." + b) || b.endsWith("." + a));
    /// Where a link goes: { address } for a place, { app: true } for one that opens another app or no page at all, null for one that only runs the page's code.
    const target = el => {
      const written = has(el, "href") ? attr(el, "href") : attr(el, "xlink:href"), url = written === null ? null : resolve(el, written);
      if (!url || /^(javascript|vbscript):/.test(url.protocol)) return null;
      if (!/^(https?|mailto|tel|sms):$/.test(url.protocol)) return { app: true };
      // The part before "@" is only there to look like another site.
      if (/^http/.test(url.protocol)) url.username = url.password = "";
      const page = String(viewOf(docOf(el)).location.href);
      if (url.href.split("#")[0] === page.split("#")[0] && (/#|^$/.test(written.trim()) || url.hash)) {
        let to = null; try { to = url.hash.length > 1 && rootOf(el).getElementById(decodeURIComponent(url.hash.slice(1))) } catch (e) {}
        if (!to || attr(el, "role")) return null;
      }
      return { address: url.href, url };
    };
    const decode = t => { for (let i = 0; i < 2; i++) t = t.replace(/(%[\da-f]{2})+/gi, k => { try { return decodeURIComponent(k) } catch (e) { return k } }); return t };
    // What pages call the parts of an address that only choose what's shown.
    const chooses = /^(p|pg|page|paged|per_page|limit|offset|start|sort|sort_?by|order_?by|dir|tab|view|lang|language|locale|hl|gl|region|v|t|id|pid|category|cat|type|filter|tag|topic|year|month|day|date|size|colou?r|variant|ref|source|utm_\w+|fbclid|gclid)$/i, searches = /^(q|s|k|query|search|keywords?|term)$/i;
    const isHost = t => /\/\/|:\/|^www\.|^([\w-]+\.)+[a-z]{2,}(\/|$)/i.test(t) && !/^[^\/:]+\.(html?|php\d?|aspx?|jsp|cgi|do|pdf|txt|md|xml|json|js|css|png|jpe?g|gif|svg|webp|mp[34]|asc|desc)$/i.test(t);
    /// A link that only shows another page of the same site.
    const isPlain = (el, to, says) => {
      const u = to.url, into = (attr(el, "target") || "").toLowerCase();
      if (!/^https?:$/.test(u.protocol) || u.protocol === "http:" && here.protocol === "https:" || !isRelated(site(u.hostname), site(here.hostname)) || u.href.length > 1000) return false;
      if (has(el, "download") || !/^(_self|_top|_parent|_blank)?$/.test(into) || acts(el)) return false;
      // A gap where someone's data would go.
      if (/[{}<>[\]]|%7b|%5b|%3c/i.test(u.href) || says.some(k => isDeed(k, 4) || isOrder(k, u))) return false;
      // Pages that draw themselves keep an address of their own after "#/".
      const inner = /^#!?\//.test(u.hash) ? u.hash.replace(/^#!?/, "").split("?") : null; if (!inner && /[=\/?]/.test(u.hash)) return false;
      if (![u.pathname, inner ? inner[0] : ""].every(path => { const all = path.split("/").map(decode); return !/\/\//.test(path) && all.every((k, i) => {
        // "/post/12" is a post, and "/post" posts.
        if (/%[\da-f]{2}/i.test(k) || isHost(k) && (/[\/:]|^www/i.test(k) || i && /^(out|go|goto|to|r|redir\w*|away|link|url|exit|jump|leave|external)$/i.test(all[i - 1])) || /[\/?#]/.test(k) || /^(rm|del|destroy|drop|exec)$/i.test(k) || i && /^(close|start|end|place|request|finish|complete)$/i.test(k) && inSet(3, bare(all[i - 1]))) return false; return /^(post|order|report|share|rate|save)$/i.test(k) && all[i + 1] || !isDeed(k, 3) }) })) return false;
      if (/\.(dmg|pkg|zip|command|sh|mobileconfig|exe|msi|iso|ics|vcf|apk|ipa|app|jar|t?gz|tar|rar|7z|deb|rpm|torrent|webloc|scpt|workflow|shortcut|csv|xlsx?|docx?)$/i.test(decode(u.pathname))) return false;
      return [u.search.slice(1), inner && inner[1] || ""].join("&").split("&").filter(k => k).every(k => { const at = k.indexOf("="), name = decode(at < 0 ? k : k.slice(0, at)), v = decode((at < 0 ? "" : k.slice(at + 1)).replace(/\+/g, " ")); return v.length <= 60 && !isHost(v) && !/%[\da-f]{2}|@/i.test(v) && (searches.test(name) || chooses.test(name) && /^[\p{L}\p{N} ._,:-]*$/u.test(v) && !isDeed(v, 3)) });
    };
    const acts = el => has(el, "data-method") || has(el, "data-confirm") || has(el, "data-remote") || has(el, "hx-post") || has(el, "hx-put") || has(el, "hx-delete") || has(el, "hx-patch") || has(el, "hx-get");

    // ---- What a person can see ----

    const paints = new Map(); let brush = null;
    /// A colour as [red, green, blue, opacity]. The newer ways to write one ("oklch(...)") are painted to find out.
    const paint = s => {
      if (paints.has(s)) return paints.get(s);
      const m = /^rgba?\(([\d.]+),? ([\d.]+),? ([\d.]+)(?:(?:,| \/) ([\d.]+))?\)$/.exec(s); let c = null;
      if (m) c = [+m[1], +m[2], +m[3], m[4] === undefined ? 1 : +m[4]];
      else if (paints.size < 500) try {
        if (!brush) { const e = method("Document", "createElement")(document, "canvas"); e.width = e.height = 1; brush = e.getContext("2d", { willReadFrequently: true }) }
        brush.clearRect(0, 0, 1, 1); brush.fillStyle = "#000"; brush.fillStyle = s; brush.fillRect(0, 0, 1, 1);
        const d = brush.getImageData(0, 0, 1, 1).data; c = [d[0], d[1], d[2], d[3] / 255];
      } catch (e) {}
      paints.set(s, c); return c;
    };
    const over = (a, b, see) => { const k = a[3] * (see === undefined ? 1 : see); return [a[0] * k + b[0] * (1 - k), a[1] * k + b[1] * (1 - k), a[2] * k + b[2] * (1 - k), 1] };
    const light = c => { const f = v => (v /= 255) <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]) };
    /// White on white, or nearly.
    const blends = (a, b) => {
      const x = light(a), y = light(b);
      return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05) < 1.35 && Math.sqrt(0.3 * (a[0] - b[0]) ** 2 + 0.59 * (a[1] - b[1]) ** 2 + 0.11 * (a[2] - b[2]) ** 2) < 90;
    };
    let gone = null; const isGonePicture = url => { if (!gone) gone = new Set(list(window.performance.getEntriesByType("resource")).filter(k => k.responseStatus >= 400).map(k => k.name)); return gone.has(url) };
    /// The colours behind the text, or null for a picture. A gradient is all of its colours.
    const behind = (cs, bg) => {
      const color = cs.backgroundColor; let picture = cs.backgroundImage; const m = /^url\("(http[^"]*)"\)$/.exec(picture); if (m && isGonePicture(m[1])) picture = "none";
      if (color !== "rgba(0, 0, 0, 0)" && color !== "transparent") { const c = paint(color); bg = !c ? null : c[3] === 1 ? [c] : bg && bg.map(b => over(c, b)) }
      if (picture && picture !== "none") {
        const stops = /url\(|image|paint|element/.test(picture) ? null : picture.match(/(rgba?|oklch|oklab|lab|lch|color|hsl)\([^()]*\)/g), found = stops && stops.map(paint);
        bg = !found || found.some(c => !c) ? null : bg ? found.map(c => over(c, bg[0])) : found.every(c => c[3] === 1) ? found : null;
      }
      return bg;
    };
    const meet = (a, b) => [Math.max(a[0], b[0]), Math.max(a[1], b[1]), Math.min(a[2], b[2]), Math.min(a[3], b[3])];
    const edges = r => [r.left, r.top, r.right, r.bottom];
    const shows = (a, least) => a[2] - a[0] >= least && a[3] - a[1] >= least;
    const within = (c, k) => meet(c.clip, edges(boxOf(k)));
    /// clip: rect(0 0 0 0), clip-path: inset(50%) and the like.
    const isCutAway = (cs, node) => {
      if (cs.clip && cs.clip !== "auto" && cs.position !== "static" && cs.position !== "relative") { const m = cs.clip.match(/-?[\d.]+/g); if (m && m.length === 4 && (m[1] - m[3] <= 1 || m[2] - m[0] <= 1)) return true }
      const path = cs.clipPath; if (!path || path === "none") return false;
      const b = boxOf(node), m = /^(inset|circle|ellipse|polygon|path)\((.*)\)/.exec(path); if (!m) return false;
      const size = (v, whole) => /^calc\(/.test(v) ? (v.slice(5).replace(/([+-]) /g, "$1").match(/[+-]?[\d.]+(%|px)/g) || [NaN]).reduce((all, k) => all + size(k, whole), 0) : parseFloat(v) * (/%$/.test(v) ? whole / 100 : 1), parts = m[2].replace(/ ?\b(at|round) .*$/, "").split(/\s+/); let w = b.width, h = b.height;
      if (m[1] === "inset") { const r = parts[1] || parts[0], l = parts[3] || r; w -= size(l, w) + size(r, w); h -= size(parts[0], h) + size(parts[2] || parts[0], h) }
      else if (m[1] === "circle" || m[1] === "ellipse") { if (!/^[\d.]/.test(parts[0])) return false; w = 2 * size(parts[0], Math.min(w, h)); h = 2 * size(parts[1] || parts[0], Math.min(w, b.height)) }
      else { const xs = [], ys = [], all = m[1] === "path" ? (m[2].match(/-?[\d.]+/g) || []).join(" ").replace(/(\S+) (\S+)( |$)/g, "$1 $2,").split(",") : m[2].replace(/^(evenodd|nonzero),\s*/, "").split(","); if (m[1] === "path" && /[hvacsqt]/i.test(m[2])) return false; all.forEach(p => { const v = p.trim().match(/calc\([^()]*\)|\S+/g) || []; if (v[1] === undefined) return; xs.push(size(v[0], w)); ys.push(size(v[1], h)) }); w = Math.max(...xs) - Math.min(...xs); h = Math.max(...ys) - Math.min(...ys) }
      return !isNaN(w + h) && !(w > 1 && h > 1 && w * h >= 40);  // what can't be worked out is there
    };

    // ---- Reading the page ----

    const opensList = "[role=combobox]:not(input):not(textarea),button[aria-haspopup=listbox],[role=button][aria-haspopup=listbox]";
    const skipped = new Set(["script", "style", "noscript", "template", "head", "title", "meta", "link", "base", "datalist", "option", "optgroup", "param", "source", "track", "rp", "desc", "defs", "symbol"]);
    const isWord = s => /[\p{L}\p{N}]/u.test(s), list = x => { const a = []; for (let i = 0; x && i < x.length; i++) a.push(x[i]); return a };
    const hostOf = getter("ShadowRoot", "host"), qsa = root => typeOf(root) === 1 ? allIn : typeOf(root) === 9 ? method("Document", "querySelectorAll") : method("DocumentFragment", "querySelectorAll");
    /// The element around this one as it's drawn, also out of a shadow root.
    const outer = k => { const p = slotOf(k) || parentOf(k); return !p || typeOf(p) === 9 ? null : typeOf(p) === 11 ? hostOf(p) : p };
    const isInside = (k, el) => { for (; k; k = outer(k)) if (k === el) return true; return false };
    const hit = (doc, x, y) => { let k = hitOf(doc, x, y); while (k && shadowOf(k)) { const j = hitIn(shadowOf(k), x, y); if (!j || j === k) break; k = j } return k };

    /// Everything a person can see, found in one pass and in the page's order, as a list of small pieces: words, controls, line ends.
    const scan = () => {
      const began = Date.now(), most = 25000, notes = [], frames = [], controls = [], modals = [], open = [], main = [], rest = [], spans = new Map(), sets = new Map(), seen = new Set(), must = new Set(), lids = [];
      const range = method("Document", "createRange")(document);
      let expanded; const opened = () => expanded || (expanded = list(qsa(document)(document, "[aria-expanded=true]")).filter(k => is(k, opensList)));
      let out = rest, count = 0, unseen = 0, drawn = 0, gap = false, last = null, isLong = false, isDeep = false, isFull = false, hasMain = false, isPDF = false, looks = 0, fields = 0, size = 0;

      const start = (doc, bg, more) => {
        const view = viewOf(doc), top = topOf(doc), e = scrollerOf(doc) || top, cs = view.getComputedStyle(top), body = allIn(top, "body")[0], stays = /hidden|clip/;
        const isCut = stays.test(cs.overflowX) || cs.overflowX === "visible" && body && stays.test(view.getComputedStyle(body).overflowX);
        const full = isCut ? seenWide(e) : Math.min(wide(e), 3 * view.innerWidth), left = -view.scrollX - (cs.direction === "rtl" ? full - seenWide(e) : 0), page = [left, -view.scrollY, left + full, Infinity];
        hasMain = hasMain || allIn(top, "main,[role=main]").length > 0;
        walk(top, { view, clip: page, abs: page, fixed: [0, 0, view.innerWidth, view.innerHeight], bg, see: 1, depth: 0, lists: 0, layer: -0.5, ...more });
      };

      /// One element and what's in it. `up` is what holds for the one around it.
      const walk = (node, up) => {
        const type = typeOf(node);
        if (type === 3) return words(node, up);
        if (type !== 1) return;
        const tag = tagOf(node);
        if (skipped.has(tag)) return;
        if (++count > most || (count & 127) === 0 && Date.now() - began > 2500) isLong = true;
        if (isLong && !up.must && !must.has(node)) return;
        if (up.depth > 600) { isDeep = true; return }
        const cs = up.view.getComputedStyle(node), display = cs.display;
        if (!display || display === "none" || cs.contentVisibility === "hidden") return;
        const role = (attr(node, "role") || "").trim().toLowerCase().split(/\s/)[0], from = out.length, before = controls.length, old = out;
        const c = { ...up, node, tag, cs, up, depth: up.depth + 1, face: undefined, close: undefined, struck: up.struck || tag === "s" || tag === "del" || tag === "strike", small: tag === "sup" || tag === "rt" ? tag : up.small };
        // While a list is open, many pages hide everything else from screen readers. People still see it.
        if (attr(node, "aria-hidden") === "true" && !opened().some(k => isInside(k, node)) || has(node, "inert")) c.mute = true;
        c.see = up.see * cs.opacity;
        const mask = cs.maskImage || cs.webkitMaskImage || "none", isSolid = up.cs && up.cs.transformStyle === "preserve-3d", isTurned = cs.transform.indexOf("matrix3d") === 0 && +cs.transform.split(",")[10] < 0;
        c.turned = isSolid && up.turned ? !isTurned : isTurned;
        if (c.see < 0.2 || cs.filter !== "none" && /opacity\(0(\.0\d*)?%?\)|blur\(([3-9]|\d\d)/.test(cs.filter) || c.turned && cs.backfaceVisibility === "hidden" || isCutAway(cs, node)) c.ghost = true;
        else if (mask !== "none" && !/url\(/.test(mask)) { const stops = mask.match(/rgba?\([^()]*\)/g); if (stops && stops.every(k => (paint(k) || [])[3] === 0)) c.ghost = true }
        // What an element is cut off by depends on how it's placed.
        const place = cs.position, isPlaced = place !== "static", moves = cs.transform !== "none" || cs.filter !== "none", flowX = cs.overflowX, flowY = cs.overflowY;
        c.clip = place === "fixed" ? up.fixed : place === "absolute" ? up.abs : up.clip;
        if ((flowX !== "visible" || flowY !== "visible") && tag !== "html" && (tag !== "body" || up.cs.overflowY !== "visible")) {
          const b = boxOf(node), v = meet(c.clip, edges(b));
          if (!shows(v, 6)) c.clip = v;
          else {
            const x = /auto|scroll/.test(flowX), y = /auto|scroll/.test(flowY), w = x && wide(node), l = b.left - scrolledX(node) - (x && cs.direction === "rtl" ? w - seenWide(node) : 0), t = b.top - scrolledY(node);
            c.clip = [x ? l : v[0], y ? t : v[1], x ? l + w + 20 : v[2], y ? t + tall(node) + 20 : v[3]];
          }
        }
        if (isPlaced || moves) c.abs = c.clip;
        if (moves) c.fixed = c.clip;
        c.bg = behind(cs, up.bg);
        const isRaised = isPlaced || moves || cs.opacity < 1 || cs.zIndex !== "auto" && /(grid|flex)$/.test(up.cs && up.cs.display); if (isRaised) c.layer = Math.abs(up.layer) >= 1 ? up.layer : +cs.zIndex || 0;
        if (isPlaced) {
          // Behind the background of something around it.
          if (cs.zIndex < 0) for (let a = up; a.node && a.tag !== "html" && a.tag !== "body"; a = a.up) { if (a.bg !== a.up.bg) { c.ghost = true; break } if (a.cs.position !== "static" && a.cs.zIndex !== "auto" || a.see < 1) break }
        }
        if (isRaised && place !== "fixed" && place !== "sticky" && c.see > 0.9 && lids.length < 300 && (tag === "img" || c.bg !== up.bg && (!c.bg || (paint(cs.backgroundColor) || [])[3] > 0.95))) lids.push({ box: edges(boxOf(node)), c, at: from, out });
        const isInline = /^(inline|contents|ruby)/.test(display), isFlowing = /^(inline|contents|ruby.*)$/.test(display), isBlock = !isInline && display !== "table-cell" && !(up.cs && /flex$/.test(up.cs.display) && /^row/.test(up.cs.flexDirection) && /^(a|abbr|b|bdi|button|em|i|input|label|mark|select|small|span|strong|time)$/.test(tag) && /^(block|flex)$/.test(display) && !up.owner);
        c.pre = !up.flat && /^(pre|break-spaces)/.test(cs.whiteSpace);

        if (tag === "br") return line(c, {});
        if (tag === "iframe" || tag === "frame") return frame(node, c);
        if (tag === "canvas") { const v = meet(edges(boxOf(node)), meet(c.clip, [0, 0, c.view.innerWidth, c.view.innerHeight])); if (shows(v, 4) && !c.ghost) drawn += (v[2] - v[0]) * (v[3] - v[1]) / (c.view.innerWidth * c.view.innerHeight || 1); return }
        if (tag === "embed" || tag === "object") { if (/pdf/.test(attr(node, "type") || "")) isPDF = true; if (tag === "embed") return }
        if (/^(img|video|audio|progress|meter)$/.test(tag) || /^(img|meter|progressbar)$/.test(role)) return picture(node, c, tag, role);

        // Windows and the main part go first.
        if ((tag === "dialog" || role === "dialog" || role === "alertdialog" || attr(node, "aria-modal") === "true") && !c.ghost) {
          c.must = true;
          const b = boxOf(node); if (shows(meet(c.clip, edges(b)), 40)) { if (isModal(node, c)) modals.push(out = []); else if (hasMiddle(b, c.view) && !modals.length) out = open }
        } else if (out === rest && !up.owner && (tag === "main" || role === "main" || !hasMain && tag === "article")) out = main;
        if (!up.menu && !up.owner && (tag === "nav" || tag === "footer" && old === rest || role === "navigation" || role === "contentinfo")) c.menu = { name: tag === "footer" || role === "contentinfo" ? "Footer" : "Menu" };
        if (tag === "form") c.form = node;
        if (tag === "ul" || tag === "ol") { c.lists = up.lists + 1; c.order = tag === "ol" ? { n: +attr(node, "start") || 1 } : null }

        const level = /^h[1-6]$/.test(tag) ? +tag[1] : role === "heading" ? Math.min(6, +attr(node, "aria-level") || 2) : 0;
        if (level) { line(c, { pre: "#".repeat(level) + " ", isHead: true }); c.head = true }
        else if (tag === "li" || role === "listitem") line(c, { pre: "  ".repeat(Math.max(0, Math.min(up.lists, 5) - 1)) + (up.order ? up.order.n++ + ". " : "- ") });
        else if (isBlock) line(c, {}); else if (!isFlowing) space();

        if (up.table && !up.row && (tag === "tr" || role === "row")) row(node, c, up);
        else if (up.row && !up.inCell && (tag === "td" || tag === "th" || /^(cell|gridcell|columnheader|rowheader)$/.test(role))) cell(node, c, up);
        else if (!up.table && !up.owner && isTable(node, tag, role)) { c.table = { rows: 0, heads: [], down: [] }; out.push({ table: c.table }) }

        let kind = c.ghost || c.mute ? "" : kindOf(node, tag, role, c, up), isRow = false;
        // A row that can be pressed stays a row, with its button at the end.
        if (c.row && c.row !== up.row && !up.owner && (kind === "button" || kind === "link" || !kind && !c.ghost && !c.mute && !up.hand && cs.cursor === "pointer")) { isRow = true; kind = "" }
        if (kind === "none") return;
        if (seen.has(node)) { if (kind) out.push({ mark: node }); return }
        let mine = null;
        if (kind === "field" || kind === "select" || tag === "input" && (kind === "check" || kind === "radio")) {
          // Boxes drawn by hand hide the real one, and then its label stands in for it, below.
          if (!canUse(node, c)) { if (tag === "input" || tag === "select" || tag === "textarea") return }
          else if (kind === "radio") { radios(node, c); return }
          else mine = add(kind === "select" ? "choice" : kind, node, c);
          if (tag === "input" || tag === "select" || tag === "textarea") return;
          if (mine) { c.edit = true; if (contentOf(node).length < 200) c.owner = mine; else mine.isLong = true }
        } else if (kind === "option" || kind === "radio" && up.group) { up.group.items.push(node); c.owner = up.group }
        else if (kind) {
          mine = add(kind === "list" || kind === "group" ? "choice" : kind === "radio" ? "check" : kind, node, c);
          if (kind === "list" || kind === "group") { mine.items = []; c.group = mine }
          c.owner = mine;
        }
        // Whatever turns the pointer into a hand, which is how to tell the buttons that don't say they're one.
        let maybe = null;
        if (!kind && !c.app && cs.cursor === "pointer" && !up.hand && !c.ghost && !c.mute && !up.owner && !up.label && !c.edit && !/^(label|html|body|form|tr|table|ul|ol|li)$/.test(tag)) out.push(maybe = { at: out.length });
        c.hand = cs.cursor === "pointer";
        if (tag === "label") c.label = node;

        const root = shadowOf(node);
        if (tag === "details" && !has(node, "open")) { for (let k = firstOf(node); k; k = nextOf(k)) if (typeOf(k) === 1 && tagOf(k) === "summary") { walk(k, c); break } }
        else if (root) for (let k = firstOf(root); k; k = nextOf(k)) walk(k, c);
        else {
          const given = tag === "slot" ? list(node.assignedNodes({ flatten: true })) : [];
          if (given.length) given.forEach(k => walk(k, c));
          else for (let k = firstOf(node); k && (!isLong || must.size || c.must); k = nextOf(k)) walk(k, c);
          // Something's drawn here, and only the page can look inside.
          if (tag.indexOf("-") > 0 && !given.length && out.length === from + (isBlock ? 1 : 0) && !c.ghost && !up.owner && shows(within(c, node), 24)) out.push({ t: "(something here that Ditto can't read)", sp: true });
        }

        const isEmpty = !root && !firstOf(node) && !c.owner && !c.ghost && !c.group && !/^(input|select|textarea|button|a|svg|use|path|hr)$/.test(tag);
        if (isEmpty || place === "relative" && lids.length < 300) for (const part of aroundIt) {
          const p = c.view.getComputedStyle(node, part); if (p.content === "none" || p.content === "normal" || p.display === "none") continue; const m = /^"(.*)"$/.exec(p.content);
          if (isEmpty && m && isWord(strip(m[1])) && /^(static|relative)$/.test(p.position) && p.transform === "none" && shows(within(c, node), 6) && !faceOf({ ...c, cs: p, up: c })) out.push({ t: tidy(m[1].replace(/\\(.)/g, "$1")), c, sp: true, b: boxOf(node) });
          else if (p.position === "absolute" && p.opacity > 0.9 && p.visibility === "visible" && p.transform === "none" && (paint(p.backgroundColor) || [])[3] > 0.95) { const b = boxOf(node); if (parseFloat(p.width) >= b.width - 3 && parseFloat(p.height) >= b.height - 3 && Math.abs(parseFloat(p.top)) < 2 && Math.abs(parseFloat(p.left)) < 2) lids.push({ box: edges(b), c: { ...c, layer: Math.abs(c.layer) >= 1 ? c.layer : +p.zIndex || 0 }, at: part === "::after" ? out.length : from, out, part: node }) }
        }
        if (maybe && controls.length === before) {
          const said = join(out, maybe.at + 1, out.length);
          if (isWord(said) && said.length <= 120) { mine = maybe.x = make("button", node, c); mine.at = maybe.at; for (let i = maybe.at + 1; i < out.length; i++) if (!out[i].owner) out[i].owner = mine }
        }
        if (tag === "label" && !c.mute && !c.ghost) byLabel(node, c, from);
        if (c.app && out.slice(from).some(k => k.t)) out.push({ t: "(a link Ditto doesn't open)", sp: true, owner: up.owner });
        if (c.close) c.close();
        if (isRow && controls.length === before) { const to = out.length; out.push({ cell: true }); add(c.to ? "link" : "button", node, c).cells = [out, from, to] }
        if (level || isBlock || tag === "li") line(c, { isEnd: true }); else if (!isFlowing) space();
        if (out.length > (out === old ? from : 0)) spans.set(node, [out, out === old ? from : 0, out.length]);
        out = old;
      };

      const space = () => { gap = true; last = null };
      const line = (c, how) => {
        space(); const z = out[out.length - 1], owner = c.up.owner;
        if (c.up.flat) return;
        if (how.pre || !z || !z.br || z.pre || z.owner !== owner || how.isEnd && !z.isEnd) out.push({ br: true, ...how, owner });
      };
      const make = (kind, el, c) => { const x = { kind, el, c, out }; controls.push(x); seen.add(el); space(); if (!/^(link|button)$/.test(kind) && ++fields > 1000) isLong = true; return x };
      const add = (kind, el, c) => { const x = make(kind, el, c); x.at = out.length; out.push({ x }); return x };

      const kindOf = (node, tag, role, c, up) => {
        if (up.edit) return "";
        if (tag === "input") { const t = node.type; return t === "hidden" || t === "file" ? "none" : /^(submit|button|reset|image)$/.test(t) ? "button" : t === "checkbox" ? "check" : t === "radio" ? "radio" : "field" }
        if (tag === "select") return "select";
        const edit = attr(node, "contenteditable");
        if (tag === "textarea" || edit !== null && edit !== "false" && !up.owner) return "field";
        if (/^(checkbox|switch|menuitemcheckbox)$/.test(role)) return "check";
        if (role === "radio" || role === "menuitemradio") return "radio";
        if (role === "listbox") return allIn(node, "[role=option]").length ? "list" : "";
        if (role === "radiogroup") return allIn(node, "[role=radio]").length ? "group" : "";
        if (role === "option") return up.group ? "option" : "button";
        if (tag === "a" || tag === "area") {
          const to = has(node, "href") || has(node, "xlink:href") ? target(node) : undefined;
          if (to && to.app) { c.app = true; return "" }
          if (to) { c.to = to; return "link" }
          if (to === null) return "button";
        }
        if (role === "combobox" && allIn(node, "input:not([type=hidden]):not([aria-hidden=true]),textarea").length) return "";
        if (tag === "button" || tag === "summary" && up.tag === "details" || /^(button|link|tab|menuitem|treeitem|combobox)$/.test(role)) return "button";
        return has(node, "onclick") && !/^(body|html|form|label)$/.test(tag) && !allIn(node, "a[href],button,input,select,textarea").length ? "button" : "";
      };

      /// Whether there's a box someone could type in or tick. A field that can't be seen is a trap, or for the page itself.
      const canUse = (node, c) => {
        const v = within(c, node), isMark = ticks.test(node.type);
        if (c.cs.visibility !== "visible" || !shows(v, isMark ? 4 : 10) || !isMark && (parseFloat(c.cs.fontSize) < 7 || parseFloat(c.cs.textIndent) < -99)) return false;
        const ink = paint(c.cs.color);
        return isMark || /^(range|color)$/.test(node.type) || !ink || !c.bg || !c.bg.every(b => blends(over(ink, b, c.see), b));
      };
      const byLabel = (node, c, from) => {
        const t = node.control;
        if (!t || seen.has(t) || tagOf(t) !== "input" || !ticks.test(t.type) || around(t, "[inert]") || !shows(within(c, node), 4)) return;
        const x = t.type === "radio" ? radios(t, c) : add("check", t, c); x.by = node; x.from = from;
      };
      const radios = (node, c) => {
        const root = rootOf(node), of = k => (attr(k, "name") || "") + "\n", x = add("choice", node, c);
        if (!sets.has(root)) { const all = new Map(); list(qsa(root)(root, "input[type=radio]")).forEach(k => { const at = of(k); all.has(at) ? all.get(at).push(k) : all.set(at, [k]) }); sets.set(root, all) }
        x.items = !attr(node, "name") ? [node] : (sets.get(root).get(of(node)) || [node]).filter(k => formOf.input(k) === formOf.input(node)).slice(0, 200);
        x.items.forEach(k => seen.add(k));
        return x;
      };

      const isTable = (node, tag, role) => {
        if (/^(table|grid|treegrid)$/.test(role)) return true;
        if (tag !== "table" || role === "presentation" || role === "none") return false;
        const rows = node.rows, few = Math.min(rows.length, 6);
        if (rows.length < 2 || allIn(node, "table").length) return false;
        if (allIn(node, "th,caption").length) return true;
        let across = 0, long = 0; for (let i = 0; i < few; i++) { across = Math.max(across, rows[i].cells.length); long += contentOf(rows[i]).length }
        return across > 1 && long / few < 400 && !allIn(node, "input,select,textarea").length;
      };
      const row = (node, c, up) => {
        c.row = { col: 0, table: up.table, isHead: !allIn(node, "td,[role=cell],[role=gridcell],[role=rowheader]").length }; c.flat = true;
        if (!c.row.isHead) up.table.rows++;
        out.push({ row: c.row }); c.close = () => hang(c.row);
      };
      /// Cells from the rows above that reach down into this one.
      const hang = r => { for (let d; (d = r.table.down[r.col]) && d.left > 0;) { d.left--; out.push({ cell: true, same: d.span }); r.col++ } };
      const cell = (node, c, up) => {
        const r = up.row, across = Math.min(+attr(node, "colspan") || 1, 30), deep = Math.min(+attr(node, "rowspan") || 1, 200); hang(r);
        const at = c.col = r.col, mine = out; out.push({ cell: true }); const from = out.length; c.inCell = true; r.col += across; gap = false; last = null;
        c.close = () => {
          const span = [mine, from, mine.length]; gap = false; last = null;
          for (let i = 0; i < across; i++) { if (i) mine.push({ cell: true, same: r.isHead ? span : null }); if (r.isHead) r.table.heads[at + i] = span; if (deep > 1) r.table.down[at + i] = { left: deep - 1, span: i && !r.isHead ? null : span } }
        };
      };

      const picture = (node, c, tag, role) => {
        if (c.ghost || c.cs.visibility !== "visible") return;
        const v = within(c, node), owner = c.up.owner, isGauge = /^(meter|progress)/.test(tag + role) || /^(meter|progress)/.test(role); if (!shows(v, role === "img" || owner ? 6 : isGauge ? 2 : 28)) return;
        const alt = tidy((attr(node, "alt") || attr(node, "aria-label") || "").slice(0, 1000));
        if (isGauge) { const now = /^(meter|progress)$/.test(tag) ? has(node, "value") && Math.round(100 * node.value / node.max) + "%" : attr(node, "aria-valuetext") || attr(node, "aria-valuenow"); if (now) out.push({ t: "(" + cut(tidy(now), 40) + ")", sp: true, owner }) }
        else if (tag === "video" || tag === "audio") out.push({ t: "(" + tag + (alt ? ": " + cut(alt, 100) : "") + ")", sp: true, owner });
        else if (isWord(alt)) out.push({ pic: cut(alt, 100), t: (tag === "img" ? "(picture: " : "(") + cut(alt, 100) + ")", sp: true, owner });
        space();
      };

      const frame = (node, c) => {
        const b = boxOf(node); if (c.ghost || c.cs.visibility !== "visible" || !shows(meet(c.clip, edges(b)), 10)) return;
        let doc = null; try { doc = node.contentDocument } catch (e) {}
        line(c, {});
        if (doc && topOf(doc)) return start(doc, c.bg, { mute: c.mute, must: c.must, depth: c.depth, menu: c.menu }), line(c, { isEnd: true });
        const to = has(node, "src") ? resolve(node, attr(node, "src")) : null, host = to && to.host || "unknown"; if (!shows(edges(b), 40)) return;
        if (frames.indexOf(host) < 0 && frames.length < 5) frames.push(host);
        out.push({ t: "(a part from " + cut(tidy(host), 60) + " that Ditto can't read)", sp: true }); line(c, { isEnd: true });
      };

      const hasMiddle = (b, view) => b.left <= view.innerWidth / 2 && b.right >= view.innerWidth / 2 && b.top <= view.innerHeight / 2 && b.bottom >= view.innerHeight / 2;
      /// Whether an open window keeps people from the rest: when the page says so, and what's in the middle of the screen agrees.
      const isModal = (node, c) => {
        try { if (is(node, ":modal")) return true } catch (e) {}
        if (attr(node, "aria-modal") !== "true" || c.mute) return false;
        for (let k = hit(docOf(node), c.view.innerWidth / 2, c.view.innerHeight / 2); k; k = outer(k)) if (k === node || c.view.getComputedStyle(k).position === "fixed") return true;
        return false;
      };

      const words = (node, c) => {
        let s = contentOf(node);
        if (!/\S/.test(s)) { if (s) gap = true; return }
        // A text file is one single piece of text, so what counts is how much there is in all. Names of buttons still fit in after that.
        const many = Math.min(s.length, 2000), whole = s.length; s = s.slice(0, Math.max(0, (c.must || whole < 200 ? 1200000 : 1000000) - size));
        if (!s) { isFull = true; return }
        if (c.face === undefined) c.face = faceOf(c);
        if (c.ghost || c.face > 0) { unseen += 10 * many; return }
        if (c.face < 0) return;
        range.setStart(node, 0); range.setEnd(node, s.length);
        const b = range.getBoundingClientRect(); if (!b.width && !b.height) return;
        const font = c.font || (c.font = [parseFloat(c.cs.fontSize), /icon|symbol|awesome|glyph/i.test(c.cs.fontFamily.split(",")[0])]);
        // An icon font draws "arrow_back" as one square sign. Without the font it's a word like any other.
        if (font[1] && Math.min(b.width, c.clip[2] - b.left) < 1.5 * font[0] && /^\s*[a-z]\w{2,}\s*$/i.test(s)) return;
        if (b.height < 5.5 || font[0] < 7 || b.width * b.height < 5 * s.length && b.width * b.height < 5 * tidy(s).length) { unseen += 10 * many; return }
        const v = meet(c.clip, edges(b));
        // Labels for screen readers are cut to one pixel, and most pages have some.
        if (!shows(v, 2) || v[3] - v[1] < 6 && b.height - v[3] + v[1] > 4) { unseen += (c.clip[2] - c.clip[0] < 3 ? 1 : 10) * many; return }
        size += s.length; if (s.length < whole) isFull = true;
        if (s.length > 60 && (v[3] - v[1] < 0.8 * b.height || v[2] - v[0] < 0.8 * b.width)) {
          // Only as far as the box around it shows.
          let lo = 0, hi = s.length;
          while (lo < hi) { const k = (lo + hi + 1) >> 1; range.setStart(node, k - 1); range.setEnd(node, k); const r = range.getBoundingClientRect(); if (!r.height || r.top < c.clip[3] - 3 && r.left < c.clip[2] - 1 && r.right > c.clip[0] + 1) lo = k; else hi = k - 1 }
          if (lo && s.length - lo > 60) { unseen += 10 * Math.max(0, many - lo); s = s.slice(0, lo) + "\u2026" }
        }
        if ((c.cs.webkitTextSecurity || "none") !== "none") s = "(hidden letters)";
        const apart = last && (Math.max(b.left - last.right, last.left - b.right) > 2 || b.top >= last.bottom - 2), parts = c.pre && s.indexOf("\n") >= 0 ? s.split("\n") : [s];
        for (let i = 0; i < parts.length; i++) {
          if (i) line({ up: c }, {});
          let t = c.pre ? strip(parts[i]).replace(/[\r\n]+/g, "") : tidy(parts[i]);
          if (!/\S/.test(t)) { if (c.pre && i && t) out.push({ t, c, owner: c.owner, b }); if (parts.length < 2) unseen += 10 * many; continue }
          if (c.small === "sup" && last && !apart && !gap && /^\d/.test(t)) t = "^" + t; else if (c.small === "rt") t = "(" + t + ")";
          out.push({ t: c.struck ? "~~" + t + "~~" : t, sp: gap || apart || !c.pre && /^\s/.test(s), c, owner: c.owner, b }); gap = false;
        }
        gap = /\s$/.test(s); last = b;
      };
      /// 1 = hidden on purpose, -1 = not there at all, 0 = there.
      const faceOf = c => {
        const cs = c.cs;
        if (cs.visibility !== "visible") return -1;
        if (/line-through/.test(cs.textDecorationLine)) c.struck = true;
        const ink = paint(cs.webkitTextFillColor || cs.color), isLost = k => c.bg.every(b => blends(over(k, b, c.see), b)); if (!ink || !c.bg || !isLost(ink)) return 0;
        if (cs.textShadow !== "none" && !(cs.textShadow.match(/[a-z]+\([^()]*\)/g) || []).every(k => isLost(paint(k) || ink))) return 0;
        // Letters cut out of a background have its colours.
        for (let k = c; ink[3] < 1 && k && k.cs; k = k.up) if (k.cs.webkitBackgroundClip === "text") { const own = behind(k.cs, k.up.bg); return own && k.up.bg && own.every(a => k.up.bg.every(b => blends(a, b))) ? 1 : 0 }
        return isOnSomething(c, ink) ? 0 : 1;
      };
      /// White words on a picture that isn't around them but behind them.
      const isOnSomething = (c, ink) => {
        if (++looks > 400) return false;
        range.selectNodeContents(c.node); const b = range.getBoundingClientRect(), x = (b.left + b.right) / 2, y = (b.top + b.bottom) / 2, css = (e, part) => c.view.getComputedStyle(e, part);
        const holds = (tag, cs) => {
          if (cs.visibility !== "visible" || cs.display === "none" || cs.opacity < 0.1) return false;
          if (/^(img|video|canvas|picture|svg)$/.test(tag)) return true;
          if (cs.backgroundColor === "rgba(0, 0, 0, 0)" && cs.backgroundImage === "none") return false;
          const own = behind(cs, [[255, 255, 255, 1]]); return !own || !own.every(k => blends(over(ink, k), k));
        };
        const under = (tag, k) => !isInside(c.node, k) && holds(tag, css(k));
        if (x >= 0 && y >= 0 && x < c.view.innerWidth && y < c.view.innerHeight && list(stackOf(docOf(c.node), x, y)).some(k => under(tagOf(k), k))) return true;
        for (let a = c, n = 0; a.node && n < 12; a = a.up, n++) {
          for (const part of aroundIt) { const cs = css(a.node, part); if (cs.content !== "none" && cs.position === "absolute" && holds("", cs)) return true }
          const near = allIn(a.node, "*");
          for (let i = 0; i < near.length && i < 300; i++) { const r = boxOf(near[i]); if (r.width > 8 && (tagOf(near[i]) !== "svg" || r.width > b.width) && r.left <= x && r.right >= x && r.top <= y && r.bottom >= y && under(tagOf(near[i]), near[i])) return true }
        }
        return false;
      };

      const join = (from, a, b, ok) => {
        let s = "";
        for (let i = a; i < b; i++) { const k = from[i]; if (k.br || k.cell) s += " "; if (k.t && !k.gone && (!ok || ok(k))) s += (k.sp ? " " : "") + (k.pic || k.t) }
        return tidy(s);
      };

      if (document.getElementsByTagName("*").length > most) list(qsa(document)(document, "dialog[open],[role=dialog],[role=alertdialog],[aria-modal=true]")).slice(0, 50).forEach(d => { for (let k = d; k; k = outer(k)) must.add(k) });
      // What's under a page that has no colour of its own.
      const asks = qsa(document)(document, "meta[name=color-scheme]")[0], own = topOf(document) ? window.getComputedStyle(topOf(document)).colorScheme : "", scheme = own && own !== "normal" ? own : asks && attr(asks, "content") || "";
      const isDark = /dark/.test(scheme) && (!/light/.test(scheme) || window.matchMedia("(prefers-color-scheme: dark)").matches);
      if (topOf(document)) start(document, [isDark ? [18, 18, 18, 1] : [255, 255, 255, 1]], {});

      // Words and fields right under something opaque.
      const isUnder = (box, c, at, from, el) => {
        for (let i = 0; i < lids.length; i++) {
          const l = lids[i]; if (l.out !== from || l.c.view !== c.view || box[0] < l.box[0] - 1 || box[1] < l.box[1] - 1 || box[2] > l.box[2] + 1 || box[3] > l.box[3] + 1) continue;
          if (!(l.c.layer > c.layer || l.c.layer === c.layer && (l.at > at || l.part === c.node)) || (l.part ? el === l.part : isInside(c.node, l.c.node)) || el && isInside(l.c.node, el)) continue;
          const x = (box[0] + box[2]) / 2, y = (box[1] + box[3]) / 2;
          if (x < 0 || y < 0 || x >= c.view.innerWidth || y >= c.view.innerHeight || isInside(hit(docOf(c.node), x, y), l.c.node)) return true;
        }
        return false;
      };
      if (lids.length) [open, main, rest].concat(modals).forEach(from => from.forEach((k, at) => {
        if (k.b) { if (isUnder(edges(k.b), k.c, at, from)) { k.gone = true; unseen += 10 * k.t.length } }
        else if (k.x && !k.x.by && !k.x.items && k.x.kind !== "check" && isUnder(edges(boxOf(k.x.el)), k.x.c, at, from, k.x.el)) k.x.isGone = true;
      }));

      const page = { opened, controls, spans, join, notes, view: modals.length ? [modals[modals.length - 1]] : [open, main, rest], all: [open, main, rest].concat(modals), main, open };
      describe(page);
      if (isPDF || /pdf/.test(document.contentType || "")) notes.push("pdf");
      else if (drawn > 0.5 && page.size < 3000) notes.push("canvas");
      else if (page.size < 80 && !page.shown.length) notes.push("empty");
      if (modals.length) notes.push("dialog");
      if (unseen > 600) notes.push("hidden");
      if (isLong || isDeep || isFull) notes.push("long");
      frames.forEach(host => notes.push("frame:" + cut(host, 80)));
      return page;
    };

    // ---- Names, numbers and lines ----

    const first = (x, most) => { const a = tidy(String(x || "").slice(0, 4000)); return isWord(a) ? cut(a, most || 80) : "" };
    const shares = (a, b) => { a = bare(a); b = bare(b); const w = " " + b + " "; return !a || !b || a.indexOf(b) >= 0 || b.indexOf(a) >= 0 || a.split(" ").some(k => w.indexOf(" " + k + " ") >= 0) };

    const describe = page => {
      const { controls, spans, join } = page, tokens = el => { const s = spans.get(el); return s ? s[0].slice(s[1], s[2]) : [] };
      const shown = el => { const s = spans.get(el); return s ? first(join(s[0], s[1], s[2], k => !k.x), 1000) : "" };
      /// What an element says to a screen reader, whether or not it's on the screen.
      const written = (el, n) => { let s = ""; if ((n || 0) < 20) for (let k = firstOf(el); k && s.length < 300; k = nextOf(k)) s += typeOf(k) === 3 ? contentOf(k) : typeOf(k) === 1 && !skipped.has(tagOf(k)) && !/^(select|textarea|button)$/.test(tagOf(k)) ? " " + written(k, (n || 0) + 1) : ""; return s };
      const named = (el, by) => { const root = rootOf(el), a = []; (attr(el, by) || "").split(/\s+/).slice(0, 5).forEach(id => { const k = id && root.getElementById && root.getElementById(id); if (k) a.push(k) }); return a };
      const use = el => { if (!/^(th|h\d)$/.test(tagOf(el)) && !around(el, "th,[role=columnheader]")) tokens(el).forEach(k => { if (k.t) k.gone = true }) };

      /// The words just before a field: "Email:" and then the box.
      const nearby = (x, isAfter) => {
        const out = x.out, step = isAfter ? 1 : -1; const found = []; let lines = 0;
        for (let i = (isAfter || (x.from === undefined ? x.at : x.from)) + step, n = 0; i >= 0 && i < out.length && n < 14; i += step, n++) {
          const k = out[i]; if (k.gone) { if (k.t && !found.length) break; continue }
          if (k.br || k.cell || k.row) { if (found.length || isAfter && k.br || ++lines > 3) break; continue }
          if (k.x || k.mark || k.pic || k.owner || k.table) break;
          if (k.t) found.push(k);
        }
        if (!isAfter) found.reverse();
        const text = tidy(found.map(k => (k.sp ? " " : "") + k.t).join("")); if (!isWord(text) || text.length > 70 && !/:$/.test(text) || text.length > 140) return null;
        return { text, found, isInline: !lines, isHead: found.some(k => k.c && k.c.head), use: () => found.forEach(k => k.gone = true) };
      };

      const nameField = x => {
        const el = x.el, c = x.c, hints = []; let name = "", near = null, isVague = false;
        const say = text => { const t = tidy(String(text || "").slice(0, 4000)); if (!isWord(t)) return ""; hints.push(t); return cut(t, 80) }, take = (text, done) => { if (!name && text) { name = text; if (done) done() } };
        const label = attr(el, "aria-label") || "", labels = x.items ? [] : list(el.labels);
        if (x.items) {
          // A group is named by what's written over it, if that's only about this group.
          const set = around(x.items[0] || el, "fieldset"), legend = set && list(set.children).filter(k => tagOf(k) === "legend")[0], alone = set && controls.filter(k => k !== x && isInside(k.el, set)).length === 0;
          if (legend && alone) take(say(shown(legend) || written(legend)), () => use(legend));
          const box = around(x.items[0] || el, "[role=radiogroup],[role=group],[role=listbox]");
          if (box) { named(box, "aria-labelledby").forEach(k => take(say(shown(k) || written(k)), () => use(k))); take(say(attr(box, "aria-label"))) }
          near = nearby(x); if (near) take(say(near.text), near.isHead ? null : near.use);
          if (legend) take(say(shown(legend) || written(legend)));
        } else {
          labels.forEach(k => { const t = say(shown(k)); if (t) { take(t); use(k) } });
          const by = named(el, "aria-labelledby"); by.forEach(k => { const t = say(shown(k)); if (t) { take(t); use(k) } });
          if (x.kind === "check" && tagOf(el) !== "input") take(say(join(tokens(el), 0, tokens(el).length, k => k.owner === x)));
          if (x.kind === "check" && !name) { const after = nearby(x, x.at); if (after && after.isInline) take(say(after.text), after.use) }
          const head = c.row && !c.row.isHead && c.row.table.heads[c.col], over = head ? first(join(head[0], head[1], head[2])) : "";
          near = head ? null : nearby(x); const isLabel = near && !near.isHead && /\p{L}{2}/u.test(near.text) && (near.isInline || !label && near.text.length <= 40 && !/[.!?]$/.test(near.text));
          if (near && !name) say(near.text);
          if (isLabel) take(first(near.text), near.use);
          take(say(over)); x.isSeen = !!name; const unseen = [label].concat(labels.concat(by).map(k => written(k))).map(k => say(k)).filter(k => k);
          x.label = first(label); unseen.forEach(k => take(k));
          const hint = (attr(el, "placeholder") || attr(el, "aria-placeholder") || attr(el, "data-placeholder") || "").slice(0, 300); x.hint = tidy(hint); take(say(hint));
          if (near && !near.isHead) take(first(near.text), () => { near.use(); isVague = !/mail|phone|user|name/i.test(near.text) });
        }
        if (el.type !== "email") named(el, "aria-describedby").forEach(k => { const t = tidy(written(k)).slice(0, 80); if (!/\b(never|not|no|nunca|jamas|nie|jamais|mai|forgot\w*)\b/i.test(t)) hints.push(t) });
        if ((!name || isVague) && !x.items && !/^(q|s|query|search)$/i.test(attr(el, "name") || "") && el.type !== "search") {
          // Nothing says what it is, so what's written over it and after it counts.
          let words = ""; for (let i = x.at - 1; i >= 0 && !x.out[i].x; i--) if (x.out[i].t && x.out[i].c && x.out[i].c.head) words = x.out[i].t + " " + words; else if (words) break;
          const after = nearby(x, x.at); [words, after && after.text || ""].forEach(k => { if (isWord(k)) hints.push(k) });
        }
        take(say(attr(el, "title"))); const id = attr(el, "name") || attr(el, "id") || ""; if (id) hints.push(id, attr(el, "id") || "");
        take(isWord(bare(id)) && bare(id).length < 40 ? bare(id) : "");
        x.name = name.replace(/\s*[:*]+$/, "") || "no name"; x.hints = hints;
      };

      const nameButton = x => {
        const el = x.el, tag = tagOf(el), mine = [], cs = x.c.cs; let head = "", isHead = false;
        const span = spans.get(el), to = span && span[0] === x.out ? span[2] : x.out.length;
        for (let i = x.at + 1; i < to; i++) { const k = x.out[i]; if (k.owner !== x) continue; mine.push(k); if (k.br) { isHead = !!k.isHead; if (isHead && !x.level) x.level = k.pre } else if ((isHead || k.c && k.c.head) && k.t && !(head && k.c && !k.c.head)) head += (k.sp ? " " : "") + (k.pic || k.t) }
        let text = x.cells ? join(x.cells[0], x.cells[1], x.cells[2]) : join(mine, 0, mine.length, k => !k.pic), pics = join(mine, 0, mine.length, k => k.pic);
        if (tag === "input") { const v = el.value; text = el.type === "image" ? "" : tidy(v || (el.type === "reset" ? "Reset" : el.type === "submit" ? "Submit" : "")); pics = tidy(attr(el, "alt") || "") }
        // Words drawn by the style sheet are seen like any others.
        if (x.kind === "button" || !isWord(text)) for (const part of aroundIt) { const m = /^"(.*)"$/.exec(x.c.view.getComputedStyle(el, part).content || ""), t = m && tidy(m[1]); if (t && isWord(t)) text = part === "::before" ? t + " " + text : text + " " + t }
        // Some lists are named by their label and by what is chosen in them.
        const by = named(el, "aria-labelledby").filter(k => k !== el), labels = by.map(k => shown(k) || written(k)).join(" "), label = first(attr(el, "aria-label")) || first(labels), svg = allIn(el, "svg title")[0];
        if (!mine.some(k => k.t) && !isWord(text) && (cs.visibility !== "visible" || !shows(within(x.c, el), 8))) return x.isGone = true;
        x.label = label;
        if (x.kind === "button" && is(el, opensList)) {
          // It shows what's chosen in its list.
          const own = list(el.labels).map(k => { const t = shown(k); if (t) use(k); return t }).join(" "), near = nearby(x), what = first(own) || label || (near && !near.isHead && near.text.length <= 40 ? (near.use(), near.text) : "");
          if (what && what !== text) { by.forEach(use); x.value = cut(text, 80); text = what.replace(/\s*[:*]+$/, "") }
          x.kind = "list";
        }
        const seen = isWord(text) ? text : pics;
        if (seen.length > (isWord(head) ? 50 : 100)) { x.name = first(head) || cut(seen, 80); if (x.name !== seen) x.more = seen }
        else x.name = isWord(seen) ? cut(seen, 80) : label || first(attr(el, "title")) || (svg ? first(contentOf(svg)) : "") || text;
        x.isSeen = isWord(seen);
        if (!x.name && x.c.to && x.c.to.url) { const last = x.c.to.url.pathname.split("/").filter(k => k).pop(); let t = ""; try { t = first(decodeURIComponent(last || "").replace(/[-_]+/g, " "), 40) } catch (e) {} x.name = t }
        if (!x.name) x.name = "no name";
      };

      const byPlace = (a, b) => page.all.indexOf(a.out) - page.all.indexOf(b.out) || a.at - b.at;
      controls.sort(byPlace);
      controls.forEach(x => { if (x.isGone) return; if (x.kind === "button" || x.kind === "link") nameButton(x) });
      /// The button that opened this list, when the page says so or there's only one it can be.
      const opener = x => {
        const box = x.items && around(x.items[0] || x.el, "[role=listbox]"); if (!box) return;
        const all = controls.filter(k => k.kind === "list" && !k.isGone), by = named(box, "aria-labelledby");
        const mine = all.filter(k => named(k.el, "aria-controls").concat(named(k.el, "aria-owns")).some(b => isInside(box, b))); if (mine.length === 1) return mine[0];
        const said = all.filter(k => by.indexOf(k.el) >= 0 || named(k.el, "aria-labelledby").some(b => b !== k.el && by.indexOf(b) >= 0)); if (said.length === 1) return said[0];
        const open = page.opened(), boxes = controls.filter(k => k.items && k.items[0] && around(k.items[0], "[role=listbox]")); return open.length === 1 && boxes.length === 1 && !controls.some(k => k.kind === "field" && attr(k.el, "aria-expanded") === "true") ? all.filter(k => k.el === open[0])[0] : undefined;
      };
      controls.forEach(x => {
        if (x.isGone || /^(button|link|list)$/.test(x.kind)) return;
        x.of = opener(x); if (x.of) { x.name = x.of.name; x.hints = [x.name]; x.isSeen = true } else nameField(x);
        if (x.kind === "field" && leaveEmpty.test(bare(x.name + " / " + x.hints.join(" / ")))) x.isGone = true; else if (x.kind !== "check") x.secret = secretOf(x);
      });
      // "Due date" is about a card only next to a card's number.
      controls.forEach(x => { if (!x.secret && !x.isGone && x.hints && dueDates.test(x.words) && controls.some(k => k.secret === "card" && owner(k) === owner(x))) x.secret = "card" });
      controls.forEach(x => { if (x.items && !x.isGone) optionsOf(x, { shown, written, use, nearby }) });

      // Which of the controls with the same name this one is.
      const groups = new Map(), at = [];
      controls.forEach(x => { if (x.isGone) return; at.push(x); const k = x.kind + "|" + x.name; groups.has(k) ? groups.get(k).push(x) : groups.set(k, [x]) });
      const candidates = (x, span) => {
        const a = [], from = span[0]; let isHead = false, before = "", words = "";
        const push = t => { t = first(t, 60); if (t && t !== x.name && a.indexOf(t) < 0) a.push(t) };
        for (let i = span[1]; i < span[2] && a.length < 6; i++) {
          const k = from[i];
          if (k.br || k.cell || k.row) { if (isHead && words) push(words); else if (words && !before) before = words; words = ""; isHead = !!k.isHead; continue }
          if (k.x) { if (k.x !== x && k.x.kind === "link") { if (k.x.level || isHead) push(k.x.name); else before = before || k.x.name } continue }
          if (k.t && k.owner !== x && !k.owner && !(k.gone && x.hints && x.hints.indexOf(tidy(k.t)) >= 0)) words += (k.sp ? " " : "") + (k.pic || k.t);
        }
        if (words) isHead ? push(words) : before = before || words;
        push(before); return a;
      };
      groups.forEach(group => {
        const places = new Set(group.map(x => x.c.to && x.c.to.address ? x.c.to.address : x));
        if (places.size < 2) {
          // The only "Remove" left still has to say what goes.
          const x = group[0]; if (x.kind === "button" && isDeed(x.name, 2))
            for (let a = x.c.up, n = 0; a && a.node && n < 4 && !x.beside && !/^(body|html|main|form)$/.test(a.tag); a = a.up, n++) { const s = spans.get(a.node); if (s && s[0] === x.out) x.beside = candidates(x, s)[0] }
          return;
        }
        const taken = new Map();
        group.forEach((x, i) => {
          x.twins = places.size; const before = group[i - 1], after = group[i + 1]; let best = null;
          for (let a = x.c; a.node; a = a.up) { const s = spans.get(a.node); if (a === x.c && !s) continue; if (!s || s[0] !== x.out || before && before.out === x.out && before.at >= s[1] || after && after.out === x.out && after.at < s[2]) break; best = s }
          x.tells = best ? candidates(x, best) : [];
          x.tells.forEach(t => taken.set(t, (taken.get(t) || 0) + 1));
        });
        group.forEach(x => { x.near = x.tells.filter(t => taken.get(t) === 1)[0] });
      });

      // A key says what a control is, and changes with its label, its address and its form.
      const keys = new Map();
      at.forEach(x => {
        const form = owner(x), to = form && resolve(form, attr(form, "action") || ""), by = attr(x.el, "formaction");
        x.base = [x.kind, x.more ? hash(x.more) : x.name, tagOf(x.el), x.el.type || attr(x.el, "role") || "", x.c.to ? x.c.to.address : "", to && attr(form, "action") !== null ? to.origin + to.pathname : "", form ? attr(form, "method") : "", by ? String(resolve(x.el, by)) : "", x.near || ""].join("\n");
        x.like = hash(x.base.split("\n").slice(0, 8).join("\n"));
        keys.has(x.base) ? keys.get(x.base).push(x) : keys.set(x.base, [x]);
      });
      keys.forEach(same => same.forEach((x, i) => x.key = hash(x.base + (same.length > 1 && !(x.c.to && x.c.to.address) ? "\n" + i + "/" + same.length : ""))));

      page.shown = []; page.lines = lines(page, page.view); let size = 0;
      page.lines.forEach(l => { l.at = size; if (!l.isExtra) size += l.text.length + 1 }); page.size = Math.max(0, size - 1);
    };

    /// The form a control belongs to.
    const owner = x => { const get = formOf[tagOf(x.el)]; return get ? get(x.el) : x.items && x.items[0] && tagOf(x.items[0]) === "input" ? formOf.input(x.items[0]) : x.c.form || null };

    const secretOf = x => {
      const el = x.el, tag = tagOf(el), cs = x.c.cs, auto = (attr(el, "autocomplete") || "").toLowerCase(), hints = x.hints.concat(auto);
      if (el.type === "password" || (cs.webkitTextSecurity || "none") !== "none" || /password/.test(auto)) return "password";
      if (/one-time-code/.test(auto)) return "code"; if (/(^|\s)cc-/.test(auto)) return "card";
      const raw = hints.join(" / ").normalize("NFKC"), isLong = tag === "textarea" || attr(el, "contenteditable") !== null, texts = []; if (foreign.test(raw.toLowerCase())) return "password"; if (foreignCard.test(raw.toLowerCase())) return "card";
      // Also as it looks: "Passw0rd", "P a s s w o r d", or with a letter from another alphabet.
      hints.map(bareAll).forEach(t => { const seen = fold(t).replace(/(?<=[a-z])[01345]|[01345](?=[a-z])/g, k => "oi_eas"[k]); texts.push(t); if (seen !== t) texts.push(seen) });
      const words = x.words = texts.join(" / ").replace(keywords, " ").replace(harmless, " ");
      // "Driving licence?" wants a yes or a no.
      for (const [kind, is] of secrets) if ((is.test(words) || alone[kind] && texts.some(t => alone[kind].test(t))) && !(kind === "id" && /(licen\w+|passport|permis\w*|fuhrerschein)\?$/.test(String(x.hints[0]).trim().toLowerCase()) && !/\b(number|no|nr|which|what)\b/.test(words))) return kind;
      if (/(^|[^\p{L}])(EIN|SIN|TIN|NIE|NIN|RG|TAN)(?!\p{L})/u.test(raw)) return "id";
      if (tag === "select" || x.items) return null;
      if (!isLong && codes.test(words)) return "code";
      const hint = x.hint || "", pattern = (attr(el, "pattern") || "").slice(0, 200), most = el.maxLength;
      if (hasCard(isLong && tag !== "textarea" ? contentOf(el) : el.value || "")) { x.isFull = true; return "card" }
      if (/^([\dx#\u2022*_]{4}[ -]?){3,4}[\dx#\u2022*_]{0,3}$/i.test(hint.trim()) || /(\\d|\[0-9\])\{1[3-9]/.test(pattern) || /\{4\}.*\{4\}.*\{4\}/.test(pattern)) return "card";
      if (/^\^?(\\d|\[0-9\])\{6\}\$?$/.test(pattern) && !/\b(post|zip|plz|pin)/.test(words)) return "code";
      // One box for each digit.
      if (most === 1) { let k = el; for (let n = 0; n < 3 && k; n++, k = outer(k)) if (allIn(k, "input[maxlength='1']").length > 3) return "code" }
      return null;
    };

    const isOn = el => tagOf(el) === "input" ? el.checked : attr(el, "aria-checked") === "true" || attr(el, "aria-selected") === "true" || attr(el, "aria-pressed") === "true";
    const isOff = el => is(el, ":disabled") || attr(el, "aria-disabled") === "true";
    /// What there is to choose from.
    const optionsOf = (x, how) => {
      if (tagOf(x.el) === "select") return list(x.el.options).slice(0, 2000).map((k, i) => ({ el: k, i, label: tidy(k.label || k.text), value: k.value, isOn: k.selected, isOff: isOff(k) })).filter(k => k.label);
      if (how) x.options = x.items.slice(0, 200).map(k => {
        const labels = tagOf(k) === "input" ? list(k.labels) : []; let label = labels.map(l => { const t = how.shown(l); if (t) how.use(l); return t }).join(" ") || how.shown(k);
        if (!label && tagOf(k) === "input") { let at = k === x.el && !x.by ? x.at : -1; x.out.forEach((t, i) => { if (t.mark === k) at = i }); const after = at >= 0 && how.nearby(x, at); if (after && after.isInline) { label = after.text; after.use() } }
        return { el: k, label: cut(tidy(label || attr(k, "aria-label") || labels.map(l => how.written(l)).join(" ") || k.value || ""), 80), value: k.value || attr(k, "data-value") || "" };
      });
      return x.options.map(k => ({ ...k, isOn: isOn(k.el), isOff: isOff(k.el) }));
    };
    const valueOf = x => {
      if (x.kind === "check") return attr(x.el, "aria-checked") === "mixed" || x.el.indeterminate ? "partly" : isOn(x.el) || tagOf(x.el) !== "input" && attr(x.el, "aria-pressed") === "true" ? "yes" : "no";
      if (x.kind === "choice") return optionsOf(x).filter(k => k.isOn).map(k => k.label).join(", ");
      return x.kind !== "field" ? x.value || "" : String((attr(x.el, "contenteditable") !== null && tagOf(x.el) !== "input" && tagOf(x.el) !== "textarea" ? x.el.innerText : x.el.value) || "");
    };
    const isDisabled = x => isOff(x.el) || x.items && x.items.length > 0 && x.items.every(isOff) || !x.by && x.c.cs.pointerEvents === "none";

    const formats = { date: "2026-12-31", time: "14:30", "datetime-local": "2026-12-31T14:30", month: "2026-12", week: "2026-W52", color: "#3366cc" };
    /// "[3] field "Email" = "ana@example.com" (required)"
    const show = (x, words) => {
      const el = x.el, s = "[" + x.n + "] " + (x.secret ? x.secret + " field " : x.kind + " ") + quoted(x.name, 80), notes = []; if (x.secret) return s + (x.isFull ? " = (a card number)" : "") + " (closed to Ditto)";
      const value = valueOf(x), flag = (name, yes, no) => { const v = attr(el, name); if (v === "true" && yes) notes.push(yes); else if (v === "false" && no) notes.push(no) }; let said = "";
      if (x.kind === "link") { const u = x.c.to.url; if (/^http/.test(u.protocol) && !isRelated(site(u.hostname), site(here.hostname))) notes.push("to " + cut(site(u.hostname), 60)); else if (!/^http/.test(u.protocol)) notes.push(cut(tidy(u.protocol + u.pathname), 60)) }
      if (x.kind === "check") said = " = " + value; else if (value) said = " = " + quoted(value, x.kind === "field" ? x.isLong ? 60 : 200 : 80);
      if (x.kind === "choice") {
        const all = optionsOf(x).filter(k => k.isOn || !k.isOff), names = all.map(k => cut(tidy(k.label).replace(/["\u201c\u201d]/g, "'"), 40)), hits = words ? names.filter(k => words.some(w => bare(k).indexOf(w) >= 0)).slice(0, 12) : [];
        const some = hits.length ? hits : names.length <= 12 || x.items && names.length <= 25 ? names : names.slice(0, 3); const between = some.some(k => /,/.test(k)) ? " / " : ", "; if (some.length) notes.push(some.join(between) + (names.length > some.length ? between + "and " + (names.length - some.length) + " more" : "")); if (el.multiple) notes.push("more than one is fine");
      }
      if (x.kind === "field") {
        const type = tagOf(el) === "input" ? el.type : ""; if (formats[type] && !value) notes.push(type.replace("-local", " and time").replace("datetime", "date") + ", like " + formats[type]);
        if (/^(number|range)$/.test(type) && (el.min || el.max)) notes.push(el.min && el.max ? cut(el.min, 12) + " to " + cut(el.max, 12) : el.min ? "at least " + cut(el.min, 12) : "at most " + cut(el.max, 12));
        if (!value && x.hint && x.hint !== x.name) notes.push("shows " + quoted(x.hint, 40));
        if (value && el.validity && !el.validity.valid) notes.push("not accepted: " + cut(tidy(el.validationMessage || ""), 80));
        if (el.readOnly) notes.push("read-only");
      }
      if (x.kind !== "link" && (el.required || attr(el, "aria-required") === "true" || x.items && x.items.some(k => k.required))) notes.push("required");
      if (tagOf(el) === "summary") notes.push(has(parentOf(el), "open") ? "open" : "closed"); else flag("aria-expanded", "open", x.kind === "list" ? "" : "closed");
      if (x.kind === "button") flag("aria-pressed", "on", "off"); if (attr(el, "aria-current") && attr(el, "aria-current") !== "false") notes.push("current"); else if (/tab|option/.test(attr(el, "role") || "")) flag("aria-selected", "selected");
      if (isDisabled(x)) notes.push("disabled");
      return s + said + (notes.length ? " (" + notes.join("; ") + ")" : "");
    };

    // Only the script's own numbers come after \u0001, which no text of the page can have.
    const numbers = (text, isCode) => text.replace(isCode ? /\u0001?[[\uff3b]\s*\d+\s*[\]\uff3d](?=\s*(link|button|field|choice|check|list|password|card|code|id|bank)\b)/g : /\u0001?[[\uff3b\u3010\u301a]\s*\d+\s*[\]\uff3d\u3011\u301b]/g, k => k[0] === "\u0001" ? k.slice(1) : "(" + k.replace(/\D/g, "") + ")").replace(/\u0001/g, "");
    const lines = (page, parts) => {
      const all = []; let l = null, pre = "", n = 0;
      const end = () => { if (l) { if (l.cells) { while (l.cells.length && !l.cells[l.cells.length - 1].trim()) l.cells.pop(); l.text = l.cells.map(k => k.replace(/\s+/g, " ").trim()).join(" | ") } l.text = numbers(l.text, l.isCode); if (l.text.trim()) all.push(l); l = null } };
      const write = (text, isApart, k) => {
        if (!l) { l = { text: pre, on: [], menu: k && k.menu, isHead: /^\s*(- |\d+\. )*#/.test(pre) }; pre = "" }
        if (l.cells) { if (!l.cells.length) l.cells.push(""); const i = l.cells.length - 1; l.cells[i] += (isApart && l.cells[i] ? " " : "") + text.replace(/\|/g, "/") } else l.text += (isApart && !/^$|\s$/.test(l.text) ? " " : "") + text;
      };
      const parted = parts.length > 1 && (parts[0].length || parts[1].length);
      parts.forEach((from, part) => {
        end(); pre = ""; const where = all.length;
        for (let i = 0; i < from.length; i++) {
          const k = from[i];
          if (k.br) { if (k.owner && !k.owner.isGone) continue; end(); if (k.isEnd) pre = ""; if (k.pre) pre += k.pre; continue }
          if (k.table) { end(); pre = ""; if (k.table.rows > 1) all.push({ text: "(table, " + k.table.rows + " rows)", on: [] }); continue }
          if (k.row) { end(); pre = ""; l = { text: "", cells: [], on: [], row: k.row, table: k.row.table }; if (k.row.isHead && !k.row.table.head) k.row.table.head = l; continue }
          if (k.cell) { if (l && l.cells) { l.cells.push(k.same ? page.join(k.same[0], k.same[1], k.same[2]) : "") } continue }
          if (k.x) {
            const x = k.x; if (x.isGone) continue; if (x.cells) x.more = undefined;
            x.n = ++n; page.shown.push(x); if (x.level && !l) pre += /#/.test(pre) ? "" : x.level;
            write("\u0001" + show(x), true, x.c); l.on.push(x); x.line = l; k.line = l; if (x.more) write(": " + cut(x.more, x.kind === "link" ? 600 : 200), false); continue;
          }
          if (!k.t || k.gone || k.owner && !k.owner.isGone) continue;
          write(k.t, k.sp, k.c); k.line = l; if (k.c && k.c.pre) l.isCode = true;
        }
        end();
        if (parted && all.length > where && (part === 0 || part === 2)) all.splice(where, 0, { text: part ? "(the rest of the page)" : "(a window on the page)", on: [] });
      });
      return shorter(all);
    };

    /// Menus and footers in one line each, and buttons that stand next to each other too.
    const shorter = all => {
      const some = [], isOne = l => !l.cells && !l.menu && l.on.length === 1 && /^(link|button)$/.test(l.on[0].kind) && !l.on[0].more && l.text.length <= 70 && /^\s*(- |\d+\. )?\[\d+\] [^\n]*[")]$/.test(l.text);
      for (let i = 0; i < all.length; i++) {
        const l = all[i]; let j = i + 1;
        if (l.menu) {
          while (j < all.length && all[j].menu === l.menu) j++;
          const parts = all.slice(i, j), clean = k => k.text.replace(/^\s*(- |\d+\. |#+ )+/, ""), most = 14; let n = 0, stop = parts.length;
          for (let k = 0; k < parts.length; k++) { n += parts[k].on.length || 0.5; if (n > most) { stop = Math.max(1, k); break } }
          const left = parts.slice(stop), on = []; let more = 0; left.forEach(k => more += k.on.length); parts.slice(0, stop).forEach(k => k.on.forEach(x => on.push(x)));
          some.push({ text: cut(l.menu.name + ": " + parts.slice(0, stop).map(clean).join(" \u00b7 "), 2500) + (left.length ? " \u00b7 and " + (more || left.length) + " more" : ""), on });
          left.forEach(k => some.push({ text: clean(k), on: k.on, isExtra: true }));
        } else if (isOne(l)) {
          let size = l.text.length; while (j < all.length && isOne(all[j]) && (size += all[j].text.length) < 260) j++;
          const parts = all.slice(i, j); some.push(j - i < 2 ? l : { text: parts.map(k => k.text.trim().replace(/^(- |\d+\. )/, "")).join(" \u00b7 "), on: parts.map(k => k.on[0]) });
        } else some.push(l);
        i = j - 1;
      }
      return some;
    };

    // ---- Doing things ----

    const answer = more => ({ ok: true, title: cut(tidy(titleOf(document)), 120), host: here.host, path: cut(tidy(here.pathname), 120), ...more });
    const no = (why, more) => ({ ...answer(more), ok: false, why });
    /// The control that's meant: number `n` if it's still the same one, else the only one that is.
    const placeOf = x => { const b = boxOf(x.el), view = viewOf(docOf(x.el)); return [(b.left + b.right) / 2 + view.scrollX, (b.top + b.bottom) / 2 + view.scrollY].map(Math.round) };
    const pick = (page, n, key) => {
      // The next of several presses: the first may have put a second "T" on the page, so it's the one that's still where it was.
      if (input.at) { const alike = page.shown.filter(k => k.like === input.like), there = alike.length === 1 ? alike : alike.filter(k => placeOf(k).every((p, i) => Math.abs(p - input.at[i]) < 4)); if (there.length === 1) return there[0] }
      const x = page.shown[n - 1]; if (x && x.key === key) return x;
      const same = page.shown.filter(k => k.key === key); return same.length === 1 || same.length && same[0].c.to && same[0].c.to.address ? same[0] : null;
    };
    const lost = (page, n) => n > page.shown.length ? "gone" : "changed";

    const read = () => {
      const page = scan(), only = tidy(String(input.only || "")), limit = Math.max(200, +input.limit || 12000), from = Math.max(0, Math.floor(+input.from) || 0);
      let text = "", next = null; const on = [];
      if (only) {
        const words = bare(only).split(" ").filter(k => k), found = [], seen = new Set();
        const parts = page.lines.map(l => " " + bareAll(l.text + " " + l.on.map(x => x.kind === "choice" && !x.secret ? optionsOf(x).map(k => k.label).join(" / ") : x.more || "").join(" ")) + " "), score = parts.map(t => words.filter(w => t.indexOf(w) >= 0).length);
        let best = 0; score.forEach(k => best = Math.max(best, k)); const all = bare(only);
        // Every word on one line, else most of them.
        if (best && (best === words.length || best >= Math.max(1, words.length / 2))) page.lines.forEach((l, i) => { if (score[i] === best && found.length < 200) found.push(i) });
        found.sort((a, b) => (parts[b].indexOf(all) >= 0) - (parts[a].indexOf(all) >= 0) || a - b); const some = found.slice(0, 20).sort((a, b) => a - b);
        let head = null, past = -1; const add = (i, isHit) => { if (seen.has(i)) return; seen.add(i); const l = page.lines[i]; if (past >= 0 && i > past + 1) text += "\u2026\n"; past = i; text += (isHit && l.on.some(x => x.kind === "choice") ? withHits(l, words) : l.text) + "\n"; l.on.forEach(x => on.push(x)) };
        some.forEach(i => {
          if (text.length > limit) return;
          let h = i; while (h >= 0 && !page.lines[h].isHead) h--; if (h >= 0 && h !== head) { head = h; if (h < i - 1) add(h) }
          const table = page.lines[i].table; if (table && table.head && page.lines.indexOf(table.head) < i) add(page.lines.indexOf(table.head));
          else if (!table && i > 0 && !page.lines[i].isExtra && !page.lines[i].isHead) add(i - 1);
          add(i, true); if (!table && !page.lines[i].isExtra && i + 1 < page.lines.length && !page.lines[i + 1].isExtra && !page.lines[i + 1].isHead) add(i + 1);
        });
        text = text.trimEnd(); if (found.length > 20) text += "\n(" + (found.length - 20) + " more places)";
      } else {
        const all = page.lines.filter(l => !l.isExtra); let i = 0; while (i < all.length && all[i].at + all[i].text.length < from) i++;
        // The middle of a table needs the names of its columns.
        const head = all[i] && all[i].table && all[i].table.head; if (from && head && head !== all[i]) text = "(" + head.text + ")\n";
        for (let left = limit; i < all.length; i++) {
          const l = all[i], skip = Math.max(0, from - l.at), t = skip ? l.text.slice(skip) : l.text;
          if (t.length > left) { if (text && left < limit) { next = l.at; break } text += t.slice(0, left); next = l.at + skip + left; l.on.forEach(x => on.push(x)); break }
          text += t + "\n"; left -= t.length + 1; l.on.forEach(x => on.push(x));
        }
        text = text.replace(/\n+$/, "");
      }
      on.sort((a, b) => a.n - b.n);
      return answer({ text, next, notes: document.hidden ? page.notes.concat("away") : page.notes, ...looksNow(page), controls: on.map(x => ({ n: x.n, kind: x.kind, name: label(x.name), key: x.key, ...(x.kind === "button" && { like: x.like, at: placeOf(x) }), ...(x.of && { of: x.of.key }), off: isDisabled(x) || undefined, ...facts(x), ...(isAtOnce(page, x) && { acts: true }) })) });
    };

    const withHits = (l, words) => { let t = l.text; l.on.forEach(x => { if (x.kind === "choice" && !x.secret) t = t.replace(show(x), () => show(x, words)) }); return t };
    const label = s => quoted(s, 80).slice(1, -1);
    const facts = x => { const to = x.c.to; if (!to || x.kind !== "link") return x.secret ? { private: x.secret } : {}; return { address: cut(to.address, 2000), own: isRelated(site(to.url.hostname), site(here.hostname)), plain: isPlain(x.el, to, [x.name, x.label || "", attr(x.el, "title") || ""]) } };

    /// The form a press sends: where it goes, and what's in it.
    const formFor = (page, x) => {
      if (x.kind === "link" && x.c.to) return null;
      const form = owner(x), hasFields = k => (/^(field|choice|check)$/.test(k.kind) || k.kind === "list" && k.value && k !== x) && !k.isGone; let group = form, fields;
      if (form) fields = page.controls.filter(k => hasFields(k) && owner(k) === form);
      else {
        // No form: the nearest box with fields in it, as far as the section it's in.
        for (let a = x.kind === "field" ? x.c : x.c.up, n = 0; a.node && n < 9 && !/^(body|html|main)$/.test(a.tag); a = a.up, n++) { const near = page.controls.filter(k => hasFields(k) && !owner(k) && isInside(k.el, a.node)); if (near.length) { group = a.node; fields = near; break } if (/^(section|article|aside|nav|header|footer|dialog|li|tr)$/.test(a.tag)) break }
        if (!group) return null;
      }
      const parts = form ? list(partsOf(form)) : list(allIn(group, "input,textarea,select")), known = new Set(), sends = [], secret = [], all = []; let more = 0, unseen = 0;
      fields.forEach(k => {
        known.add(k.el); (k.items || []).forEach(e => known.add(e)); const value = tidy(valueOf(k));
        if (k.secret) { if (k.kind === "choice" ? false : value) secret.push(label(k.name)) } else if (k.kind === "check" ? value === "yes" : value) sends.push({ name: label(k.name), value: cut(value, 60), all: value });
      });
      parts.forEach(e => {
        const tag = tagOf(e), type = e.type; if (!/^(input|textarea|select)$/.test(tag) || /^(submit|button|reset|image)$/.test(type) || isOff(e)) return;
        const files = type === "file" ? list(e.files).map(k => k.name).join(", ") : "", v = files || (ticks.test(type) ? e.checked ? String(e.value) : "" : type === "file" ? "" : String(e.value || "").slice(0, 2000).trim()); if (!v) return;
        // Some pages change a long random token or the time every few seconds, and nobody could judge those.
        const isTicking = /^[\w+\/=.:-]{24,}$/.test(v) && /\d/.test(v) && /[a-z]/i.test(v) || /^\d{10}(\d{3})?$/.test(v) && Math.abs(+v.slice(0, 10) - Date.now() / 1000) < 172800; if (!isTicking) all.push((attr(e, "name") || "") + "=" + v);
        if (files) { sends.push({ name: first(list(e.labels).map(k => contentOf(k)).join(" ") || attr(e, "aria-label"), 60) || "File", value: cut(files, 60), all: files }); return }
        if (known.has(e) || isTicking) return;
        const hints = ["name", "id", "autocomplete", "placeholder", "aria-label"].map(n => attr(e, n) || "");
        if (hasCard(v) || type !== "hidden" && tag !== "select" && !ticks.test(type) && secretOf({ el: e, hints, c: { cs: viewOf(docOf(e)).getComputedStyle(e) } })) secret.push(label(attr(e, "aria-label") || attr(e, "name") || "a hidden field"));
        // What a person typed, or the browser filled in for them.
        else if (type === "hidden") { if (/^[^\s@]+@[^\s@]+\.[^\s@]+$|^\+[\d\s().-]{8,}$|\p{L}{2,}\s+[\p{L}\d]{2,}/u.test(v) || v.length > 3 && sends.some(k => k.all === v)) more++ }
        // The page's own lists often keep a real one next to them.
        else if (!fields.some(k => k.kind === "list" && isInside(k.el, parentOf(e)))) unseen++;
      });
      const by = x.kind === "field" && form ? parts.filter(e => /^(button|input)$/.test(tagOf(e)) && /^(submit|image)$/.test(e.type))[0] : x.el, to = goesTo(form, by, x.el);
      const key = hash([to.href, to.how].concat(sends.map(k => k.name + "=" + k.all), secret, all, [by && attr(by, "name") + "=" + by.value], more, unseen).join("\n")), sender = by !== x.el && by && page.controls.filter(k => k.el === by && !k.isGone)[0];
      return { key, site: to.site, sends: sends.slice(0, 8).map(k => ({ name: k.name, value: k.value })), more: more + Math.max(0, sends.length - 8), unseen, private: secret, form, group, by, place: to.place, sender: by && by !== x.el ? sender ? label(sender.name) : label(tidy(by.value || contentOf(by) || attr(by, "aria-label") || "") || "a button nobody sees") : undefined };
    };
    /// Where a form goes. Its button can have an address of its own.
    const goesTo = (form, by, el) => {
      const own = by && /^(button|input)$/.test(tagOf(by)) ? attr(by, "formaction") : null, written = own !== null ? own : form && attr(form, "action"), to = written ? resolve(form || el, written) : null, isCode = !to || /^javascript:/.test(to.protocol);
      const how = form ? (own !== null && attr(by, "formmethod") || attr(form, "method") || "") + " " + (attr(form, "target") || "") : "", isPage = !isCode && /^http/.test(to.protocol);
      return { href: to ? to.href : "", how, site: isCode ? here.host : isPage ? to.host : cut(tidy(to.protocol + to.pathname), 80), place: isPage ? to.origin + to.pathname + how : how };
    };
    /// Whether changing this does something at once, because nothing next to it sends it later.
    const saves = /^(save|apply|update|submit|send|done|continue|next|confirm|guardar|aplicar|actualizar|enviar|continuar|siguiente|salvar|enregistrer|appliquer|envoyer|continuer|suivant|valider|speichern|anwenden|senden|weiter|salva|applica|invia|continua|avanti)\b/, picksRow = /^(select|choose|pick|mark|seleccionar|elegir|marcar|selecionar|choisir|auswahlen|seleziona)\b/;
    const isAtOnce = (page, x) => {
      if (!/^(check|choice)$/.test(x.kind) || x.secret) return false;
      const y = x.of || x, form = owner(y), isIn = k => form ? owner(k) === form || isInside(k.el, form) : k.out === y.out && !owner(k) && saves.test(bare(k.name));
      if (/submit|location/.test((attr(y.el, "onchange") || "") + (attr(y.el, "onclick") || ""))) return true;
      if (x.kind === "check" && x.c.row && picksRow.test(bare(x.label || x.name))) return false;
      if (!page.senders) page.senders = page.controls.filter(k => k.kind === "button" && !k.isGone && k.el.type !== "reset" && attr(k.el, "aria-pressed") === null);
      return !page.senders.some(k => k.el !== y.el && isIn(k)) && !(form && list(partsOf(form)).some(e => /^(submit|image)$/.test(e.type)));
    };

    const scrolled = el => { const a = []; for (let k = el; k;) { if (scrolledX(k) || scrolledY(k) || tall(k) > k.clientHeight) a.push([k, scrolledX(k), scrolledY(k)]); const up = outer(k); if (up) k = up; else { try { k = viewOf(docOf(k)).frameElement } catch (e) { k = null } } } return a };
    /// The middle of a control, and what's there. A link over two lines has its middle in the longest one.
    const look = x => {
      const el = x.by || x.items && x.items[0] || x.el, doc = docOf(el), view = viewOf(doc); let b = null;
      const larger = r => { if (r.width > 1 && r.height > 1 && (!b || r.width * r.height > b.width * b.height)) b = r };
      list(piecesOf(el)).forEach(larger); if (!b) list(allIn(el, "*")).slice(0, 50).forEach(k => larger(boxOf(k)));
      if (!b) return { isOk: false };
      if (!view.innerWidth || !view.innerHeight) return { isOk: true, x: 0, y: 0, at: el };
      const px = b.left + b.width / 2, py = b.top + b.height / 2, at = px >= 0 && py >= 0 && px < view.innerWidth && py < view.innerHeight ? hit(doc, px, py) : null;
      const label = at && around(at, "label"); if (!at || !isInside(at, el) && !(label && label.control === x.el)) return { isOk: false };
      // And the frames it's in.
      let x1 = px, y1 = py, frame = null; try { frame = view.frameElement } catch (e) {}
      for (let v = view; frame;) { const f = boxOf(frame); const cs = viewOf(docOf(frame)).getComputedStyle(frame), kx = f.width / (frame.offsetWidth || 1), ky = f.height / (frame.offsetHeight || 1); x1 = f.left + (frame.clientLeft + (parseFloat(cs.paddingLeft) || 0) + x1) * kx; y1 = f.top + (frame.clientTop + (parseFloat(cs.paddingTop) || 0) + y1) * ky; if (hit(docOf(frame), x1, y1) !== frame) return { isOk: false }; v = viewOf(docOf(frame)); try { frame = v.frameElement } catch (e) { frame = null } }
      return { isOk: true, x: px, y: py, at };
    };
    /// Whether a hand could get to it. It may have to scroll there, and `stays` leaves it there.
    const reach = (x, stays) => {
      let p = look(x); if (p.isOk) return p;
      const el = x.by || x.items && x.items[0] || x.el, was = scrolled(el); el.scrollIntoView({ block: "center", inline: "center", behavior: "instant" }); p = look(x);
      if (!stays || !p.isOk) was.forEach(k => { if (scrolledX(k[0]) !== k[1] || scrolledY(k[0]) !== k[2]) k[0].scrollTo({ left: k[1], top: k[2], behavior: "instant" }) });
      return p;
    };

    const coin = "[$\\u20ac\\u00a3\\u00a5\\u20b9\\u20a9\\u20bd\\u20ba\\u20ab\\u20b1]", code = "\\b(?:USD|EUR|GBP|COP|MXN|BRL|ARS|CLP|PEN|CHF|CAD|AUD|JPY|INR|SEK|NOK|DKK|PLN)\\b", digits = "\\d+(?:[.,'\\u2019 ]\\d{3})*(?:[.,]\\d{1,2})?(?!\\d)";
    const money = new RegExp("(?:(?:US|MX|COL?|AR|CA|AU|R)?" + coin + "|S/|" + code + ")\\s?" + digits + "|" + digits + "\\s?(?:" + coin + "|kr\\b|z\\u0142|" + code + ")", "g");
    // "Order total (3 items)" is a total. "Total savings" and "Total tax" have a word that isn't here.
    const sums = /\b(total|totale|importe|gesamt(summe|betrag|preis)?|endsumme|summe|montant|amount due|balance due|to pay|a pagar|zu zahlen|a payer|da pagare)\b/, sumWords = /^(total|totale|importe|gesamt(summe|betrag|preis)?|endsumme|summe|montant|betrag|the|your|order|grand|estimated|amount|balance|due|today|now|price|cost|pay|payable|to|is|final|of|items?|general|su|tu|el|la|de|del|do|da|di|a|pedido|compra|pagar|payer|commande|ttc|pagare|ordine|der|bestellung|zu|zahlen|hoy|hoje|heute|articulos?|productos?|articles?|artikel|articoli|usd|eur|cop|mxn|\d+)$/;
    const isSum = t => { const w = bare(t).replace(/\b(incl\w*|inc|inkl\w*|with|con|mit|avec) (\w+ )?(tax\w*|vat|iva|gst|mwst|tva|impuestos|shipping|delivery|envio)\b|\b(iva|tva|mwst|impuestos|tax|vat) (inc\w*|inkl\w*|compris\w*)\b/g, " ").trim(); return sums.test(w) && w.split(/ +/).every(k => sumWords.test(k)) };
    /// What the page calls the total, as near to the button as there is one. If it says two different ones, both.
    const totalFor = (page, x) => {
      const amounts = l => {
        const t = l.text.slice(0, 300).replace(/~~.*?~~/g, " ").replace(/(\d) ?\^(\d\d)\b/g, "$1.$2").replace(/\[\d+\] \w+ (\w+ )?"[^"]*"( = "[^"]*")?( \([^)]*\))?/g, " "), found = []; let past = 0, m; money.lastIndex = 0;
        while ((m = money.exec(t))) { found.push({ v: m[0], before: t.slice(past, m.index), after: t.slice(past = money.lastIndex) }) }
        if (!found.length) { const next = page.lines[page.lines.indexOf(l) + 1], alone = t.length < 60 && isSum(t) && next && next.text.match(money); return alone && alone.length === 1 && next.text.length - alone[0].length < 4 ? alone : [] }
        return found.filter((k, i) => (k.isIn = isSum(k.before) || i && found[i - 1].isIn && !isWord(k.before)) && !/^\W*(per|each|an?|al|por|pro|par|au|cada|je|off|less|\/)\b/i.test(bare(k.after)) && !/^\s*\//.test(k.after) && (i + 1 < found.length || !isWord(k.after) || isSum("total " + k.after))).map(k => k.v);
      };
      for (let a = x.c; a && a.node; a = a.up) {
        const s = page.spans.get(a.node); if (!s) continue; if (s[0] !== x.out) break;
        const near = new Set(), known = new Set(), all = []; const form = owner(x); for (let i = s[1]; i < s[2]; i++) { const k = s[0][i]; if (k.line && !(k.c && k.c.form && k.c.form !== form)) near.add(k.line) }
        near.forEach(l => amounts(l).forEach(v => { const k = v.replace(/[.,]\d{1,2}(?!\d)/, "").replace(/\D/g, ""); if (!known.has(k)) { known.add(k); all.push(tidy(v)) } }));
        if (all.length) return cut(all.slice(0, 3).join(" or "), 60);
      }
      return null;
    };

    const tellAbout = () => {
      const page = scan(), x = pick(page, input.n, input.key); if (!x) return no(lost(page, input.n));
      const f = formFor(page, x), says = x.isSeen && x.label && (!shares(x.name, x.label) || isWord(bare(x.label).split(" ").filter(k => bare(x.name).indexOf(k) < 0 && (inSet(0, k) || inSet(1, k))).join())) ? label(x.label) : undefined;
      return answer({ kind: x.kind, name: label(x.name), key: x.key, ...facts(x), acts: isAtOnce(page, x) || undefined, form: f && { key: f.key, site: f.site, sends: f.sends, more: f.more, unseen: f.unseen, by: f.sender, private: f.private }, covered: !reach(x).isOk, disabled: isDisabled(x) || !!(f && x.kind === "field" && f.by && isOff(f.by)),
        says, twins: x.twins || 1, near: (x.near || x.beside) && label(cut(x.near || x.beside, 60)), total: x.kind === "link" && x.c.to ? null : totalFor(page, x) });
    };

    /// Everything that has to be as the user saw it. `do` = then do it.
    const ready = () => {
      const page = scan(), x = pick(page, input.n, input.key); if (!x) return { why: lost(page, input.n) };
      const f = formFor(page, x); if (label(x.name) !== input.name || (f ? f.key : null) !== (input.form === undefined ? null : input.form)) return { why: "changed" };
      if (x.secret || f && f.private.length) return { why: "private" }; if (x.kind === "choice") return { why: "kind" };
      if (isDisabled(x) || f && x.kind === "field" && f.by && isOff(f.by)) return { why: "disabled" };
      const p = reach(x, true); return p.isOk ? { page, x, f, p } : { why: "covered" };
    };
    const press = () => {
      const now = ready(); if (now.why) return no(now.why);
      // The page can answer a press with a message that stops everything, so it comes after this answer, and after the same checks.
      window.setTimeout(() => { try { const then = ready(); if (!then.why) act(then) } catch (e) {} }, 0);
      return answer(looksNow(now.page));
    };
    /// The page hears of the click before the form goes, and could send it somewhere else.
    const act = now => {
      const f = now.f, view = viewOf(docOf(now.x.el)), stop = e => { if (e.target === f.form && goesTo(f.form, e.submitter || f.by, f.form).place !== f.place) { e.preventDefault(); e.stopImmediatePropagation() } };
      if (!f || !f.form) return go(now);
      [true, false].forEach(k => view.addEventListener("submit", stop, k)); try { go(now) } finally { [true, false].forEach(k => view.removeEventListener("submit", stop, k)) }
    };
    const go = ({ x, f, p }) => {
      const el = x.el, view = viewOf(docOf(el));
      if (x.kind === "link" && x.c.to && !has(el, "download") && !acts(el)) return (/^_(top|parent|blank)$/i.test(attr(el, "target") || "") ? window : view).location.assign(x.c.to.address);
      if (x.kind === "field") {
        if (f && f.form) return method("HTMLFormElement", "requestSubmit")(f.form, f.by || undefined);
        const key = { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true, view }; el.focus(still);
        return ["keydown", "keypress", "keyup"].forEach(k => send(el, new KeyboardEvent(k, key)));
      }
      if (x.by && x.by !== el) return el.click();
      // A page can change what a form sends when the mouse arrives, so a button that sends one is looked at once more.
      byHand(el, p, view, () => { if (!f || !f.form || !/^(submit|image)$/.test(el.type)) return true; const page = scan(), k = page.controls.filter(k => k.el === el)[0], now = k && formFor(page, k); return !!now && now.key === f.key });
    };
    /// What a mouse would send. Menus open on "pointerdown" or "mousedown", and most buttons wait for the click.
    const byHand = (el, p, view, isStill) => {
      let to = isInside(p.at, el) ? p.at : el;
      for (let k = to; k && k !== el; k = outer(k)) if (is(k, "a[href],button,input,select,textarea,[role=button],[role=link],[contenteditable]")) to = el;
      const how = { bubbles: true, cancelable: true, composed: true, view, clientX: p.x, clientY: p.y, screenX: p.x + view.screenX, screenY: p.y + view.screenY, button: 0 }, finger = { ...how, pointerId: 1, pointerType: "mouse", isPrimary: true };
      const mouse = (name, more) => send(to, new MouseEvent(name, { ...how, detail: 1, buttons: 0, ...more })), pointer = (name, more) => send(to, new PointerEvent(name, { ...finger, buttons: 0, ...more })), still = { bubbles: false, cancelable: false };
      pointer("pointerover"); pointer("pointerenter", still); mouse("mouseover", { detail: 0 }); mouse("mouseenter", { ...still, detail: 0 }); pointer("pointermove"); mouse("mousemove", { detail: 0 });
      const goesOn = pointer("pointerdown", { buttons: 1 }); if ((goesOn ? mouse("mousedown", { buttons: 1 }) : false) && el.focus) el.focus(still);
      pointer("pointerup"); if (goesOn) mouse("mouseup");
      if (!isOnPage(to)) to = el; if (isOnPage(el) && (!isStill || isStill())) mouse("click");
    };

    // ---- Filling in ----

    const yes = /^(yes|y|true|on|1|x|checked?|tick(ed)?|si|sim|oui|ja|wahr|vero)$/, not = /^(no|n|false|off|0|uncheck(ed)?|none|nao|non|nein|falsch|falso)$/;
    /// The value as the field takes it, or null.
    const isEmail = el => { const auto = (attr(el, "autocomplete") || "").toLowerCase(); return el.type === "email" || /(^|\s)email$/.test(auto.trim()) && !/username|tel/.test(auto) };
    const fits = (el, value) => {
      const type = tagOf(el) === "input" ? el.type : "", v = value.trim(), two = k => ("0" + k).slice(-2); let m;
      // A name in the email field means the numbers got mixed up.
      if (v && tagOf(el) === "input" && isEmail(el) && v.indexOf("@") < 0) return null;
      const day = s => (m = /^(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})$/.exec(s)) && +m[2] <= 12 && +m[3] <= 31 ? m[1] + "-" + two(m[2]) + "-" + two(m[3]) : null;
      const hour = s => (m = /^(\d{1,2})(?:[:.h](\d{2}))?(?::\d{2})?\s*([ap])?\.?\s?m?\.?$/i.exec(s)) && +m[1] < 24 && +(m[2] || 0) < 60 && (m[2] || m[3]) ? two(/p/i.test(m[3] || "") && +m[1] < 12 ? +m[1] + 12 : /a/i.test(m[3] || "") && +m[1] === 12 ? 0 : m[1]) + ":" + (m[2] || "00") : null;
      if (!v || !/^(date|time|datetime-local|month|week|number|range|color)$/.test(type)) return type && /^(email|url|tel|number)$/.test(type) ? v : value;
      if (type === "date") return day(v); if (type === "time") return hour(v);
      if (type === "datetime-local") { const at = v.search(/[T ]/), d = at > 0 && day(v.slice(0, at)), h = d && hour(v.slice(at + 1).trim()); return h ? d + "T" + h : null }
      if (type === "month") return /^\d{4}-\d{2}$/.test(v) ? v : null; if (type === "week") return /^\d{4}-W\d{2}$/.test(v) ? v : null;
      if (type === "color") return /^#[\da-f]{6}$/i.test(v) ? v.toLowerCase() : null;
      const n = /^-?\d{1,3}(,\d{3})+(\.\d+)?$/.test(v) ? v.replace(/,/g, "") : /^-?\d+,\d+$/.test(v) ? v.replace(",", ".") : v; return /^-?\d*\.?\d+(e-?\d+)?$/i.test(n) ? n : null;
    };
    const wants = el => isEmail(el) ? "an email address" : formats[el.type] ? el.type.replace("-local", "") + " like " + formats[el.type] : "a number" + (el.min && el.max ? " from " + cut(el.min, 12) + " to " + cut(el.max, 12) : "");
    /// Whether the field has it now. Pages write phones and prices their own way: "(300) 123-4567" is 3001234567.
    const same = (x, value) => {
      const now = valueOf(x), only = s => s.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "");
      if (x.kind === "check") return now === (yes.test(bare(value)) ? "yes" : "no");
      const type = tagOf(x.el) === "input" ? x.el.type : "", want = fits(x.el, value); if (want === null) return false;
      if (/^(number|range)$/.test(type)) return want === "" ? now === "" : parseFloat(now) === parseFloat(want); if (formats[type]) return now === want;
      const a = only(now), b = only(want); return a || b ? a === b || /^\d{7,}$/.test(b) && (a.endsWith(b) || b.endsWith(a) && a.length > 6) : now.trim() === want.trim();
    };
    const choose = (x, value) => {
      const all = optionsOf(x).filter(k => !k.isOff), one = v => { const w = bare(v) || v.trim(), a = (f => { const hits = all.filter(f); return hits.length === 1 || hits.length && hits.every(k => bare(k.label) === bare(hits[0].label)) ? hits[0] : null });
        return a(k => k.label === v.trim()) || a(k => (bare(k.label) || k.label) === w) || a(k => k.value !== "" && k.value === v.trim()) || a(k => (" " + bare(k.label) + " ").indexOf(" " + w + " ") === 0) || a(k => (" " + bare(k.label) + " ").indexOf(" " + w + " ") >= 0) };
      const hit = one(value); if (hit || !(x.el.multiple || attr(x.el, "aria-multiselectable") === "true")) return hit && [hit];
      const some = value.split(/\s*[,;]\s*/).filter(k => k).map(one); return some.length && some.every(k => k) ? some : null;
    };
    const setter = (type, name) => { const f = Object.getOwnPropertyDescriptor(window[type].prototype, name).set; return (el, v) => f.call(el, v) };
    const tell = (el, name, data) => send(el, name === "input" ? new InputEvent("input", { bubbles: true, composed: true, inputType: "insertText", data: data === undefined ? null : data }) : new Event(name, { bubbles: true }));
    const done = el => { send(el, new FocusEvent("blur", { composed: true })); send(el, new FocusEvent("focusout", { bubbles: true, composed: true })) };
    /// For lists and switches the page made itself. One that's really a link or sends a form isn't filled in, it's pressed.
    const isLoose = el => !around(el, "a[href]") && !(/^(submit|image|reset)$/.test(el.type || "") && formOf[tagOf(el)] && formOf[tagOf(el)](el));
    const pressIt = el => { const b = boxOf(el), p = { x: b.left + b.width / 2, y: b.top + b.height / 2, at: el }; byHand(el, p, viewOf(docOf(el))) };

    /// Puts one value in. Gives back why not, if it can't.
    const put = (x, value) => {
      const el = x.el, tag = tagOf(el), view = viewOf(docOf(el));
      if (isDisabled(x)) return { why: "disabled" };
      if (x.kind === "field" && (hasCard(value) || hasAccount(value))) return { why: "private" };
      if (x.kind === "check") {
        const v = bare(value); if (!yes.test(v) && !not.test(v)) return { why: "no such option", options: ["yes", "no"] };
        if (valueOf(x) !== (yes.test(v) ? "yes" : "no")) { if (tag === "input") el.click(); else if (isLoose(el)) pressIt(el); else return { why: "kind" } } return {};
      }
      if (x.kind === "choice") {
        const picks = choose(x, value); if (!picks) return { why: "no such option", options: optionsOf(x).filter(k => !k.isOff).slice(0, 12).map(k => cut(k.label, 60)) };
        if (tag === "select") {
          if (el.multiple) list(el.options).forEach((o, i) => o.selected = picks.some(k => k.i === i)); else { if (picks[0].isOn) return {}; setter("HTMLSelectElement", "selectedIndex")(el, picks[0].i) }
          tell(el, "input"); tell(el, "change"); done(el);
        } else if (picks.some(k => tagOf(k.el) !== "input" && !isLoose(k.el))) return { why: "kind" }; else picks.forEach(k => { if (!k.isOn) tagOf(k.el) === "input" ? k.el.click() : pressIt(k.el) });
        return {};
      }
      if (el.readOnly || attr(el, "aria-readonly") === "true") return { why: "readonly" };
      if (tag === "input" || tag === "textarea") {
        const v = fits(el, value); if (v === null) return { why: "no such option", options: [wants(el)] };
        if (el.maxLength >= 0 && v.length > el.maxLength) return { why: "long" };
        setter(tag === "input" ? "HTMLInputElement" : "HTMLTextAreaElement", "value")(el, v); tell(el, "input", v); tell(el, "change"); done(el); return {};
      }
      // Rich text: only the browser's own way of typing gets through to the editors behind it.
      const doc = docOf(el), was = doc.activeElement; el.focus(still);
      const all = method("Document", "createRange")(doc), picked = view.getSelection(), type = Document.prototype.execCommand; all.selectNodeContents(el); picked.removeAllRanges(); picked.addRange(all);
      const isIn = value === "" ? type.call(doc, "delete", false) : type.call(doc, "insertText", false, value);
      if (!isIn && !same(x, value)) { el.textContent = value; tell(el, "input", value) }
      picked.removeAllRanges(); if (el.blur) el.blur(); if (was && was !== el && was.focus && tagOf(was) !== "body") was.focus(still);
      return {};
    };

    const fill = isOnlyLooking => {
      const page = scan(), items = list(input.items), all = items.map(i => pick(page, i.n, i.key) || isOnlyLooking && page.shown[i.n - 1] || null);
      const said = (i, x, more) => ({ n: items[i].n, name: x ? label(x.name) : "", ...more });
      if (isOnlyLooking) return answer({ items: all.map((x, i) => !x || x.secret ? said(i, x, { ok: false, why: x ? "private" : "changed" }) : hasIt(x, String(items[i].value)) ? said(i, x, { ok: true }) : said(i, x, { ok: false, now: cut(tidy(valueOf(x)), 60) })) });
      const bad = all.map(x => !x ? "changed" : x.secret ? "private" : /^(field|choice|check)$/.test(x.kind) ? "" : "kind"), why = bad.filter(k => k)[0];
      if (why) return no(why, { items: all.map((x, i) => said(i, x, { ok: false, why: bad[i] || undefined })) });
      return answer({ items: all.map((x, i) => {
        // Choosing a country can draw the rest of the form again.
        if (!isOnPage(x.el)) x = pick(scan(), items[i].n, items[i].key); if (!x) return said(i, null, { ok: false, why: "changed" });
        const value = String(items[i].value), how = put(x, value); if (how.why) return said(i, x, { ok: false, ...how });
        return tagOf(x.el) === "input" || tagOf(x.el) === "select" || tagOf(x.el) === "textarea" ? hasIt(x, value) ? said(i, x, { ok: true }) : said(i, x, { ok: false, now: cut(tidy(valueOf(x)), 60) }) : said(i, x, { ok: true });
      }) });
    };
    const hasIt = (x, value) => x.kind === "choice" ? (picks => !!picks && picks.every(k => k.isOn))(choose(x, value)) : same(x, value);

    // Clocks don't count as a change.
    const looksOf = page => [here.href, titleOf(document), page.notes.join()].concat(page.all.map(from => from.map(k => k.x ? k.x.isGone ? "" : k.x.kind + k.x.name + (k.x.secret ? !!valueOf(k.x) : valueOf(k.x)) + isDisabled(k.x) + (attr(k.x.el, "aria-expanded") || "") : k.t || "").join(" "))).join("\n").replace(/\d{1,2}:\d{2}:\d{2}/g, "");
    const stateOf = page => hash(looksOf(page)), stillOf = page => hash(here.href + looksOf(page).replace(/\d[\d.,:]*/g, "0"));
    /// What goes round and round, like the wheel that says "wait". Some pages always have one, so it's how many there are that counts.
    const wheels = () => { try { return document.getAnimations().filter(k => k.playState === "running" && k.effect && k.effect.getComputedTiming().iterations === Infinity).length + qsa(document)(document, "[aria-busy=true]").length } catch (e) { return 0 } };
    /// `stays`: what was pressed is still there, as it often is until the site answers.
    // Behind another tab nothing is drawn, so whatever fades in stays invisible until the user is back. This ends what has an end.
    if (document.hidden) try { document.getAnimations().forEach(a => { try { if (a.playState === "running") a.finish() } catch (e) {} }) } catch (e) {}

    const looksNow = page => ({ away: document.hidden || undefined, state: stateOf(page), still: stillOf(page), busy: loadingOf(document) !== "complete", wheels: wheels(), stays: !!input.pressed && page.controls.some(k => !k.isGone && k.key === input.pressed) || undefined });

    if (input.host && site(input.host) !== site(here.hostname)) return json(no("moved"));
    const what = { read, about: tellAbout, press, fill: () => fill(false), check: () => fill(true) }[input.do];
    return json(what ? what() : no("error"));
  } catch (e) { return '{"ok":false,"why":"error"}' }
})
"""#
}
