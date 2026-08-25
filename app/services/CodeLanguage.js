.pragma library

function detect(value) {
    const code = String(value || "");
    if (/^\s*package\s+\w+/m.test(code) && /\bimport\s*(?:\(|")/.test(code))
        return "go";
    if (/\b(?:fn|impl|trait|enum|struct)\s+\w+/.test(code) || /\buse\s+(?:crate|std)::/.test(code))
        return "rust";
    if (/^\s*(?:def|class|from\s+\S+\s+import)\b/m.test(code))
        return "python";
    if (/^\s*#!/.test(code) || /\b(?:fi|esac|then)\b/.test(code))
        return "shell";
    if (/\b(?:interface|type)\s+\w+\s*[={]/.test(code) || /:\s*(?:string|number|boolean)\b/.test(code))
        return "typescript";
    if (/\b(?:const|let|var|function)\s+[$A-Za-z_]/.test(code) || /=>/.test(code))
        return "javascript";
    if (/^\s*(?:SELECT|INSERT|UPDATE|DELETE|CREATE)\b/im.test(code))
        return "sql";
    if (/^\s*[\[{]/.test(code) && /[}\]]\s*$/.test(code))
        return "json";
    return "code";
}

function display(language) {
    const names = ({
        asm: "Assembly", cpp: "C++", csharp: "C#", css: "CSS",
        dockerfile: "Dockerfile", go: "Go", html: "HTML",
        javascript: "JavaScript", json: "JSON", jsonl: "JSON Lines",
        "objective-c": "Objective-C", php: "PHP", powershell: "PowerShell",
        shell: "Shell", sql: "SQL", typescript: "TypeScript", xml: "XML"
    });
    const id = String(language || "code");
    if (names[id])
        return names[id];
    if (id === "code")
        return "Code";
    return id.charAt(0).toUpperCase() + id.slice(1);
}

function icon(language) {
    const icons = ({
        rust: "rust", python: "python", javascript: "javascript", jsx: "javascript",
        typescript: "typescript", tsx: "typescript", go: "go", java: "java",
        c: "c", h: "c", cpp: "cpp", hpp: "cpp", csharp: "csharp",
        shell: "shell", bash: "shell", powershell: "powershell", sql: "sql",
        json: "json", jsonl: "json", html: "html", css: "css", scss: "css",
        ruby: "ruby", erb: "ruby", gemfile: "ruby", gemspec: "ruby", php: "php",
        swift: "swift", kotlin: "kotlin", dart: "dart", lua: "lua", zig: "zig",
        dockerfile: "docker", vue: "vue", solidity: "solidity"
    });
    return icons[String(language || "")] || "code";
}
