.pragma library

let cache = ({});
let order = [];
const maximumEntries = 64;

function clear() {
    cache = ({});
    order = [];
}

function escapeStyled(value) {
    return String(value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/\n/g, "<br>");
}

function span(value, colour) {
    return `<font color="${colour}">${escapeStyled(value)}</font>`;
}

function identifierStart(character) {
    if (!character)
        return false;
    const code = character.charCodeAt(0);
    return character === "_" || character === "$" || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function identifierPart(character) {
    if (identifierStart(character))
        return true;
    const code = character ? character.charCodeAt(0) : 0;
    return code >= 48 && code <= 57;
}

function keywords(language) {
    const common = "as async await break case catch class const continue defer do else enum export extends for from function if import in interface let package return static struct switch throw try type var while yield";
    const specific = ({
        rust: "crate dyn fn impl match mod move mut pub ref self Self trait unsafe use where",
        go: "chan defer fallthrough func go goto map range select",
        python: "and assert def del elif except finally global is lambda nonlocal not or pass raise with",
        shell: "case done elif esac export fi function in local readonly then",
        powershell: "begin class data do dynamicparam elseif end filter foreach function in param process return switch trap until using while workflow",
        javascript: "delete instanceof new super this typeof void with",
        typescript: "abstract any boolean declare keyof namespace never number private protected public readonly string unknown",
        sql: "alter create delete distinct drop from group having insert into join limit order select table union update values where",
        c: "auto char double extern float inline int long register restrict short signed sizeof typedef union unsigned void volatile",
        cpp: "alignas constexpr namespace noexcept nullptr operator private protected public template typename virtual",
        csharp: "base bool byte decimal delegate event explicit foreach get internal lock object out override params partial set string",
        java: "abstract boolean byte final instanceof native private protected public strictfp synchronized throws transient void volatile",
        kotlin: "actual companion data expect fun infix internal object open operator sealed suspend val when",
        swift: "associatedtype convenience deinit extension fileprivate func guard inout protocol subscript var",
        dart: "abstract covariant deferred extension external factory get library mixin operator part required set typedef",
        lua: "and do elseif end false function local nil not or repeat then true until",
        php: "echo elseif endforeach extends implements include namespace require use",
        solidity: "address contract event external indexed mapping memory modifier payable storage uint",
        zig: "align allowzero anyframe anytype comptime error defer enum fn noalias nosuspend opaque packed pub resume suspend test unreachable",
        json: "false null true",
        jsonl: "false null true"
    })[language] || "";
    const result = {};
    `${common} ${specific}`.split(/\s+/).forEach(word => { if (word) result[word] = 1; });
    return result;
}

function render(value, language, palette) {
    const code = String(value || "").slice(0, 1200);
    const languageKeywords = keywords(language);
    const constants = ({ "false": 1, "nil": 1, "None": 1, "null": 1, "true": 1, "undefined": 1 });
    const hashComments = ["python", "ruby", "shell", "powershell", "yaml", "toml"].includes(language);
    const dashComments = ["lua", "sql"].includes(language);
    const markup = ["html", "xml", "svg", "vue"].includes(language);
    const cComments = !hashComments && !dashComments && !markup;
    let output = "";
    let index = 0;
    while (index < code.length) {
        const character = code[index];
        const next = code[index + 1] || "";
        if (markup && code.slice(index, index + 4) === "<!--") {
            const end = code.indexOf("-->", index + 4);
            const stop = end < 0 ? code.length : end + 3;
            output += span(code.slice(index, stop), palette.muted);
            index = stop;
        } else if (markup && character === "<") {
            const end = code.indexOf(">", index + 1);
            const stop = end < 0 ? code.length : end + 1;
            output += span(code.slice(index, stop), palette.primary);
            index = stop;
        } else if (cComments && character === "/" && next === "/") {
            const end = code.indexOf("\n", index);
            const stop = end < 0 ? code.length : end;
            output += span(code.slice(index, stop), palette.muted);
            index = stop;
        } else if ((cComments || language === "css" || language === "scss") && character === "/" && next === "*") {
            const end = code.indexOf("*/", index + 2);
            const stop = end < 0 ? code.length : end + 2;
            output += span(code.slice(index, stop), palette.muted);
            index = stop;
        } else if (hashComments && character === "#" && next !== "[") {
            const end = code.indexOf("\n", index);
            const stop = end < 0 ? code.length : end;
            output += span(code.slice(index, stop), palette.muted);
            index = stop;
        } else if (dashComments && character === "-" && next === "-") {
            const end = code.indexOf("\n", index);
            const stop = end < 0 ? code.length : end;
            output += span(code.slice(index, stop), palette.muted);
            index = stop;
        } else if (character === "\"" || character === "'" || character === "`") {
            const quote = character;
            let stop = index + 1;
            while (stop < code.length) {
                if (code[stop] === "\\") {
                    stop += 2;
                    continue;
                }
                if (code[stop++] === quote)
                    break;
            }
            const after = code.slice(stop).match(/^\s*:/);
            const colour = ["json", "jsonl"].includes(language) && after ? palette.primary : palette.secondary;
            output += span(code.slice(index, stop), colour);
            index = stop;
        } else if (character >= "0" && character <= "9") {
            let stop = index + 1;
            while (stop < code.length && /[0-9A-Fa-f_xX.]/.test(code[stop]))
                stop++;
            output += span(code.slice(index, stop), palette.tertiary);
            index = stop;
        } else if (identifierStart(character)) {
            let stop = index + 1;
            while (stop < code.length && identifierPart(code[stop]))
                stop++;
            const token = code.slice(index, stop);
            const cssProperty = ["css", "scss"].includes(language) && /^\s*:/.test(code.slice(stop));
            if (languageKeywords[token] || (language === "sql" && languageKeywords[token.toLowerCase()]) || cssProperty)
                output += span(token, palette.primary);
            else if (constants[token])
                output += span(token, palette.tertiary);
            else
                output += escapeStyled(token);
            index = stop;
        } else {
            output += escapeStyled(character);
            index++;
        }
    }
    return output;
}

function highlight(id, value, language, palette) {
    const key = `${id}|${language}|${palette.primary}|${palette.secondary}|${palette.tertiary}|${palette.muted}`;
    if (cache[key] !== undefined)
        return cache[key];
    const output = render(value, language, palette);
    cache[key] = output;
    order.push(key);
    while (order.length > maximumEntries)
        delete cache[order.shift()];
    return output;
}
