// Pure ArkTS syntax highlighter, language detector, delimited table parser, and inline HTML extractor.
// Zero HarmonyOS kit imports so unit tests can execute this module directly via stripTypeScriptTypes.

export interface CodeLanguageInfo {
  id: string;
  label: string;
  isCode: boolean;
}

export interface CodeToken {
  text: string;
  kind: string; // 'plain' | 'keyword' | 'string' | 'comment' | 'number' | 'type' | 'function' | 'decorator' | 'tag' | 'attr' | 'property' | 'flag' | 'diffAdd' | 'diffDel'
}

export interface CodeHighlightLine {
  lineNumber: number;
  tokens: Array<CodeToken>;
}

const LANG_LABELS: Record<string, string> = {
  'python': 'Python',
  'typescript': 'TypeScript',
  'arkts': 'ArkTS',
  'javascript': 'JavaScript',
  'bash': 'Shell',
  'json': 'JSON',
  'html': 'HTML',
  'xml': 'XML',
  'css': 'CSS',
  'yaml': 'YAML',
  'toml': 'TOML',
  'sql': 'SQL',
  'go': 'Go',
  'rust': 'Rust',
  'java': 'Java',
  'kotlin': 'Kotlin',
  'swift': 'Swift',
  'c': 'C',
  'cpp': 'C++',
  'csharp': 'C#',
  'objc': 'Objective-C',
  'ruby': 'Ruby',
  'php': 'PHP',
  'lua': 'Lua',
  'dart': 'Dart',
  'diff': 'Diff',
  'dockerfile': 'Dockerfile',
  'makefile': 'Makefile',
  'ini': 'Config',
  'markdown': 'Markdown',
  'plain': 'Text'
};

const EXT_TO_LANG: Record<string, string> = {
  'py': 'python', 'pyw': 'python', 'pyi': 'python',
  'ts': 'typescript', 'tsx': 'typescript', 'mts': 'typescript', 'cts': 'typescript',
  'ets': 'arkts',
  'js': 'javascript', 'jsx': 'javascript', 'mjs': 'javascript', 'cjs': 'javascript',
  'sh': 'bash', 'bash': 'bash', 'zsh': 'bash', 'fish': 'bash', 'ksh': 'bash', 'ps1': 'bash', 'bat': 'bash', 'cmd': 'bash',
  'json': 'json', 'jsonc': 'json', 'json5': 'json', 'ndjson': 'json', 'webmanifest': 'json',
  'html': 'html', 'htm': 'html', 'xhtml': 'html', 'vue': 'html', 'svelte': 'html',
  'xml': 'xml', 'svg': 'xml', 'plist': 'xml', 'xaml': 'xml', 'gradle': 'java',
  'css': 'css', 'scss': 'css', 'sass': 'css', 'less': 'css',
  'yaml': 'yaml', 'yml': 'yaml',
  'toml': 'toml',
  'sql': 'sql',
  'go': 'go',
  'rs': 'rust',
  'java': 'java',
  'kt': 'kotlin', 'kts': 'kotlin',
  'swift': 'swift',
  'c': 'c', 'h': 'c',
  'cc': 'cpp', 'cpp': 'cpp', 'cxx': 'cpp', 'hpp': 'cpp', 'hh': 'cpp', 'hxx': 'cpp',
  'cs': 'csharp',
  'm': 'objc', 'mm': 'objc',
  'rb': 'ruby', 'gemspec': 'ruby', 'rake': 'ruby',
  'php': 'php',
  'lua': 'lua',
  'dart': 'dart',
  'diff': 'diff', 'patch': 'diff',
  'dockerfile': 'dockerfile',
  'mk': 'makefile', 'cmake': 'makefile',
  'ini': 'ini', 'cfg': 'ini', 'conf': 'ini', 'env': 'ini', 'properties': 'ini', 'tf': 'ini', 'hcl': 'ini',
  'md': 'markdown', 'markdown': 'markdown', 'mdx': 'markdown'
};

const TAG_ALIASES: Record<string, string> = {
  'py': 'python', 'python': 'python', 'python3': 'python',
  'ts': 'typescript', 'tsx': 'typescript', 'typescript': 'typescript',
  'ets': 'arkts', 'arkts': 'arkts',
  'js': 'javascript', 'jsx': 'javascript', 'javascript': 'javascript', 'node': 'javascript', 'mjs': 'javascript',
  'sh': 'bash', 'bash': 'bash', 'zsh': 'bash', 'shell': 'bash', 'console': 'bash', 'terminal': 'bash', 'shellsession': 'bash',
  'json': 'json', 'jsonc': 'json', 'json5': 'json',
  'html': 'html', 'htm': 'html', 'xhtml': 'html',
  'xml': 'xml', 'svg': 'xml',
  'css': 'css', 'scss': 'css', 'less': 'css',
  'yaml': 'yaml', 'yml': 'yaml',
  'toml': 'toml',
  'sql': 'sql', 'sqlite': 'sql', 'postgres': 'sql', 'postgresql': 'sql', 'mysql': 'sql',
  'go': 'go', 'golang': 'go',
  'rs': 'rust', 'rust': 'rust',
  'java': 'java',
  'kt': 'kotlin', 'kotlin': 'kotlin',
  'swift': 'swift',
  'c': 'c',
  'cpp': 'cpp', 'c++': 'cpp', 'cxx': 'cpp',
  'cs': 'csharp', 'csharp': 'csharp', 'c#': 'csharp',
  'objc': 'objc', 'objective-c': 'objc', 'objectivec': 'objc',
  'rb': 'ruby', 'ruby': 'ruby',
  'php': 'php',
  'lua': 'lua',
  'dart': 'dart',
  'diff': 'diff', 'patch': 'diff',
  'docker': 'dockerfile', 'dockerfile': 'dockerfile',
  'make': 'makefile', 'makefile': 'makefile',
  'ini': 'ini', 'conf': 'ini', 'cfg': 'ini', 'env': 'ini', 'dotenv': 'ini',
  'md': 'markdown', 'markdown': 'markdown'
};

const NON_CODE_BINARY_EXTS: Set<string> = new Set<string>([
  'doc', 'docx', 'docm', 'dot', 'dotx',
  'xls', 'xlsx', 'xlsm', 'xlsb', 'xlt', 'xltx',
  'ppt', 'pptx', 'pptm', 'pps', 'ppsx', 'pot', 'potx',
  'odt', 'ods', 'odp', 'rtf', 'wps', 'et', 'dps',
  'pdf', 'epub', 'zip', 'rar', '7z', 'tar', 'gz', 'tgz', 'bz2', 'xz',
  'apk', 'hap', 'app', 'hsp', 'har',
  'png', 'jpg', 'jpeg', 'jfif', 'gif', 'webp', 'bmp', 'heic', 'heif', 'avif', 'ico', 'tif', 'tiff',
  'mp4', 'm4v', 'mov', 'webm', 'mkv', 'avi',
  'mp3', 'wav', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'flac',
  'wasm', 'so', 'dylib', 'dll', 'exe', 'bin'
]);

export function detectCodeLanguage(fileNameOrLang: string, mimeType: string = ''): CodeLanguageInfo {
  const clean = (fileNameOrLang || '').trim().split(/[?#]/)[0];
  const lower = clean.toLowerCase();
  const slashIdx = Math.max(lower.lastIndexOf('/'), lower.lastIndexOf('\\'));
  const base = slashIdx >= 0 ? lower.substring(slashIdx + 1) : lower;

  // Direct language tag match (e.g. from Markdown code fence ```python or ```bash)
  if (!base.includes('.') && TAG_ALIASES[base] !== undefined) {
    const id = TAG_ALIASES[base];
    return { id: id, label: LANG_LABELS[id] ?? id, isCode: id !== 'plain' && id !== 'markdown' };
  }

  // Special extensionless build/config filenames
  if (base === 'dockerfile' || base.startsWith('dockerfile.')) {
    return { id: 'dockerfile', label: 'Dockerfile', isCode: true };
  }
  if (base === 'makefile' || base === 'gnumakefile' || base === 'cmakelists.txt') {
    return { id: 'makefile', label: 'Makefile', isCode: true };
  }
  if (base === '.gitignore' || base === '.dockerignore' || base === '.env' || base.startsWith('.env.') || base === '.npmrc') {
    return { id: 'ini', label: 'Config', isCode: true };
  }
  if (base === 'gemfile' || base === 'rakefile' || base === 'podfile') {
    return { id: 'ruby', label: 'Ruby', isCode: true };
  }

  const dot = base.lastIndexOf('.');
  if (dot >= 0 && dot < base.length - 1) {
    const ext = base.substring(dot + 1);
    if (NON_CODE_BINARY_EXTS.has(ext)) {
      return { id: 'plain', label: 'Text', isCode: false };
    }
    const mapped = EXT_TO_LANG[ext];
    if (mapped !== undefined) {
      return { id: mapped, label: LANG_LABELS[mapped] ?? mapped, isCode: mapped !== 'plain' && mapped !== 'markdown' };
    }
  }

  const lowMime = (mimeType || '').toLowerCase();
  if (lowMime.includes('openxmlformats') || lowMime.includes('opendocument') ||
    lowMime.includes('msword') || lowMime.includes('ms-excel') || lowMime.includes('ms-powerpoint')) {
    return { id: 'plain', label: 'Text', isCode: false };
  }
  if (lowMime.includes('python')) return { id: 'python', label: 'Python', isCode: true };
  if (lowMime.includes('typescript')) return { id: 'typescript', label: 'TypeScript', isCode: true };
  if (lowMime.includes('javascript')) return { id: 'javascript', label: 'JavaScript', isCode: true };
  if (lowMime.includes('json')) return { id: 'json', label: 'JSON', isCode: true };
  if (lowMime.includes('html')) return { id: 'html', label: 'HTML', isCode: true };
  if (lowMime === 'application/xml' || lowMime === 'text/xml' || /\+xml(?:;|$)/.test(lowMime)) {
    return { id: 'xml', label: 'XML', isCode: true };
  }
  if (lowMime.includes('css')) return { id: 'css', label: 'CSS', isCode: true };
  if (lowMime.includes('yaml')) return { id: 'yaml', label: 'YAML', isCode: true };
  if (lowMime.includes('shell') || lowMime.includes('x-sh')) return { id: 'bash', label: 'Shell', isCode: true };
  if (lowMime.includes('sql')) return { id: 'sql', label: 'SQL', isCode: true };

  return { id: 'plain', label: 'Text', isCode: false };
}

const KEYWORDS_BY_LANG: Record<string, Set<string>> = {
  'python': new Set<string>([
    'False', 'None', 'True', 'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue',
    'def', 'del', 'elif', 'else', 'except', 'finally', 'for', 'from', 'global', 'if', 'import',
    'in', 'is', 'lambda', 'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'try', 'while', 'with', 'yield'
  ]),
  'javascript': new Set<string>([
    'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', 'default',
    'delete', 'do', 'else', 'export', 'extends', 'false', 'finally', 'for', 'from', 'function', 'if',
    'import', 'in', 'instanceof', 'let', 'new', 'null', 'of', 'return', 'static', 'super', 'switch',
    'this', 'throw', 'true', 'try', 'typeof', 'undefined', 'var', 'void', 'while', 'yield'
  ]),
  'typescript': new Set<string>([
    'abstract', 'as', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
    'declare', 'default', 'delete', 'do', 'else', 'enum', 'export', 'extends', 'false', 'finally',
    'for', 'from', 'function', 'get', 'if', 'implements', 'import', 'in', 'instanceof', 'interface',
    'is', 'keyof', 'let', 'namespace', 'new', 'null', 'of', 'override', 'private', 'protected',
    'public', 'readonly', 'return', 'set', 'static', 'struct', 'super', 'switch', 'this', 'throw',
    'true', 'try', 'type', 'typeof', 'undefined', 'var', 'void', 'while', 'yield'
  ]),
  'arkts': new Set<string>([
    'abstract', 'as', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
    'declare', 'default', 'delete', 'do', 'else', 'enum', 'export', 'extends', 'false', 'finally',
    'for', 'from', 'function', 'get', 'if', 'implements', 'import', 'in', 'instanceof', 'interface',
    'let', 'namespace', 'new', 'null', 'of', 'override', 'private', 'protected', 'public', 'readonly',
    'return', 'set', 'static', 'struct', 'super', 'switch', 'this', 'throw', 'true', 'try', 'type',
    'typeof', 'undefined', 'void', 'while'
  ]),
  'bash': new Set<string>([
    'if', 'then', 'else', 'elif', 'fi', 'for', 'while', 'until', 'do', 'done', 'case', 'esac', 'in',
    'function', 'return', 'local', 'export', 'unset', 'readonly', 'shift', 'exit', 'true', 'false',
    'echo', 'printf', 'cd', 'pwd', 'ls', 'cp', 'mv', 'rm', 'mkdir', 'cat', 'grep', 'sed', 'awk',
    'curl', 'wget', 'git', 'npm', 'npx', 'node', 'python', 'python3', 'pip', 'pip3', 'sudo', 'docker',
    'chmod', 'chown', 'tar', 'ssh', 'scp', 'systemctl', 'journalctl', 'hvigorw', 'hdc'
  ]),
  'go': new Set<string>([
    'break', 'case', 'chan', 'const', 'continue', 'default', 'defer', 'else', 'fallthrough', 'for',
    'func', 'go', 'goto', 'if', 'import', 'interface', 'map', 'package', 'range', 'return', 'select',
    'struct', 'switch', 'type', 'var', 'true', 'false', 'nil', 'iota'
  ]),
  'rust': new Set<string>([
    'as', 'async', 'await', 'break', 'const', 'continue', 'crate', 'dyn', 'else', 'enum', 'extern',
    'false', 'fn', 'for', 'if', 'impl', 'in', 'let', 'loop', 'match', 'mod', 'move', 'mut', 'pub',
    'ref', 'return', 'self', 'Self', 'static', 'struct', 'super', 'trait', 'true', 'type', 'unsafe',
    'use', 'where', 'while'
  ]),
  'java': new Set<string>([
    'abstract', 'assert', 'boolean', 'break', 'byte', 'case', 'catch', 'char', 'class', 'const',
    'continue', 'default', 'do', 'double', 'else', 'enum', 'extends', 'false', 'final', 'finally',
    'float', 'for', 'if', 'implements', 'import', 'instanceof', 'int', 'interface', 'long', 'native',
    'new', 'null', 'package', 'private', 'protected', 'public', 'return', 'short', 'static', 'super',
    'switch', 'synchronized', 'this', 'throw', 'throws', 'transient', 'true', 'try', 'void', 'volatile', 'while'
  ]),
  'kotlin': new Set<string>([
    'as', 'break', 'class', 'companion', 'const', 'continue', 'data', 'do', 'else', 'enum', 'false',
    'for', 'fun', 'if', 'import', 'in', 'init', 'interface', 'internal', 'is', 'lateinit', 'null',
    'object', 'open', 'override', 'package', 'private', 'protected', 'public', 'return', 'sealed',
    'super', 'suspend', 'this', 'throw', 'true', 'try', 'typealias', 'val', 'var', 'when', 'while'
  ]),
  'swift': new Set<string>([
    'actor', 'as', 'associatedtype', 'async', 'await', 'break', 'case', 'catch', 'class', 'continue',
    'default', 'defer', 'do', 'else', 'enum', 'extension', 'fallthrough', 'false', 'fileprivate', 'for',
    'func', 'guard', 'if', 'import', 'in', 'init', 'inout', 'internal', 'is', 'let', 'nil', 'open',
    'override', 'private', 'protocol', 'public', 'repeat', 'return', 'self', 'Self', 'static', 'struct',
    'subscript', 'super', 'switch', 'throw', 'throws', 'true', 'try', 'typealias', 'var', 'where', 'while'
  ]),
  'c': new Set<string>([
    'auto', 'break', 'case', 'char', 'const', 'continue', 'default', 'do', 'double', 'else', 'enum',
    'extern', 'float', 'for', 'goto', 'if', 'inline', 'int', 'long', 'register', 'return', 'short',
    'signed', 'sizeof', 'static', 'struct', 'switch', 'typedef', 'union', 'unsigned', 'void', 'volatile', 'while', 'NULL'
  ]),
  'cpp': new Set<string>([
    'alignas', 'auto', 'bool', 'break', 'case', 'catch', 'char', 'class', 'const', 'constexpr',
    'continue', 'default', 'delete', 'do', 'double', 'else', 'enum', 'explicit', 'export', 'extern',
    'false', 'float', 'for', 'friend', 'if', 'inline', 'int', 'long', 'mutable', 'namespace', 'new',
    'noexcept', 'nullptr', 'operator', 'override', 'private', 'protected', 'public', 'return', 'short',
    'signed', 'sizeof', 'static', 'struct', 'switch', 'template', 'this', 'throw', 'true', 'try',
    'typedef', 'typename', 'union', 'unsigned', 'using', 'virtual', 'void', 'volatile', 'while'
  ]),
  'csharp': new Set<string>([
    'abstract', 'as', 'async', 'await', 'base', 'bool', 'break', 'byte', 'case', 'catch', 'char',
    'class', 'const', 'continue', 'decimal', 'default', 'delegate', 'do', 'double', 'else', 'enum',
    'event', 'false', 'finally', 'float', 'for', 'foreach', 'if', 'in', 'int', 'interface', 'internal',
    'is', 'lock', 'long', 'namespace', 'new', 'null', 'object', 'out', 'override', 'params', 'private',
    'protected', 'public', 'readonly', 'record', 'ref', 'return', 'sealed', 'short', 'static', 'string',
    'struct', 'switch', 'this', 'throw', 'true', 'try', 'typeof', 'using', 'var', 'virtual', 'void', 'while'
  ]),
  'objc': new Set<string>([
    'BOOL', 'YES', 'NO', 'nil', 'Nil', 'id', 'Class', 'SEL', 'IMP', 'instancetype', 'strong', 'weak',
    'nonatomic', 'atomic', 'readonly', 'readwrite', 'copy', 'assign', 'return', 'if', 'else', 'for',
    'while', 'switch', 'case', 'default', 'break', 'continue', 'const', 'static', 'void', 'int', 'char', 'struct', 'typedef'
  ]),
  'sql': new Set<string>([
    'SELECT', 'FROM', 'WHERE', 'INSERT', 'INTO', 'VALUES', 'UPDATE', 'SET', 'DELETE', 'CREATE', 'TABLE',
    'ALTER', 'DROP', 'INDEX', 'VIEW', 'JOIN', 'LEFT', 'RIGHT', 'INNER', 'OUTER', 'ON', 'AS', 'AND', 'OR',
    'NOT', 'NULL', 'IS', 'IN', 'LIKE', 'BETWEEN', 'ORDER', 'BY', 'GROUP', 'HAVING', 'LIMIT', 'OFFSET',
    'DISTINCT', 'UNION', 'ALL', 'CASE', 'WHEN', 'THEN', 'ELSE', 'END', 'PRIMARY', 'KEY', 'FOREIGN',
    'REFERENCES', 'DEFAULT', 'CONSTRAINT', 'TRUE', 'FALSE', 'ASC', 'DESC', 'COUNT', 'SUM', 'AVG', 'MIN', 'MAX'
  ]),
  'ruby': new Set<string>([
    'alias', 'and', 'begin', 'break', 'case', 'class', 'def', 'do', 'else', 'elsif', 'end', 'ensure',
    'false', 'for', 'if', 'in', 'module', 'next', 'nil', 'not', 'or', 'redo', 'rescue', 'require',
    'require_relative', 'return', 'self', 'super', 'then', 'true', 'undef', 'unless', 'until', 'when', 'while', 'yield'
  ]),
  'php': new Set<string>([
    'abstract', 'array', 'as', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default',
    'do', 'echo', 'else', 'elseif', 'extends', 'false', 'final', 'finally', 'fn', 'for', 'foreach',
    'function', 'if', 'implements', 'include', 'interface', 'match', 'namespace', 'new', 'null',
    'private', 'protected', 'public', 'readonly', 'require', 'return', 'static', 'switch', 'throw',
    'trait', 'true', 'try', 'use', 'var', 'while', 'yield'
  ]),
  'lua': new Set<string>([
    'and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', 'function', 'goto', 'if', 'in',
    'local', 'nil', 'not', 'or', 'repeat', 'return', 'then', 'true', 'until', 'while'
  ]),
  'dart': new Set<string>([
    'abstract', 'as', 'assert', 'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
    'default', 'do', 'else', 'enum', 'extends', 'extension', 'false', 'final', 'finally', 'for', 'if',
    'implements', 'import', 'in', 'is', 'late', 'mixin', 'new', 'null', 'on', 'override', 'part',
    'required', 'return', 'sealed', 'static', 'super', 'switch', 'this', 'throw', 'true', 'try',
    'typedef', 'var', 'void', 'while', 'with', 'yield'
  ]),
  'dockerfile': new Set<string>([
    'FROM', 'RUN', 'CMD', 'LABEL', 'EXPOSE', 'ENV', 'ADD', 'COPY', 'ENTRYPOINT', 'VOLUME', 'USER',
    'WORKDIR', 'ARG', 'ONBUILD', 'STOPSIGNAL', 'HEALTHCHECK', 'SHELL', 'AS'
  ])
};

const BUILTIN_TYPES: Set<string> = new Set<string>([
  'str', 'int', 'float', 'bool', 'bytes', 'dict', 'list', 'set', 'tuple', 'object', 'Exception',
  'string', 'number', 'boolean', 'any', 'unknown', 'never', 'Array', 'Map', 'Set', 'Record', 'Promise',
  'Uint8Array', 'ArrayBuffer', 'Error', 'Object', 'Date', 'RegExp', 'String', 'Integer', 'Long',
  'Double', 'Boolean', 'List', 'Option', 'Result', 'Vec', 'Box', 'Arc', 'Rc', 'size_t', 'uint8_t',
  'int32_t', 'int64_t', 'uint32_t', 'uint64_t', 'NSString', 'NSArray', 'NSDictionary', 'NSData'
]);

interface LexerState {
  inBlockComment: boolean;
  inHtmlComment: boolean;
  tripleQuote: string; // '' | '"""' | "'''"
}

function pushToken(out: Array<CodeToken>, kind: string, text: string): void {
  if (text.length === 0) {
    return;
  }
  if (out.length > 0 && out[out.length - 1].kind === kind) {
    out[out.length - 1].text += text;
  } else {
    out.push({ kind: kind, text: text });
  }
}

function isIdentStart(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c === 95 || c === 36;
}

function isIdentChar(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c === 95 || c === 36;
}

function isDigit(ch: string): boolean {
  const c = ch.charCodeAt(0);
  return c >= 48 && c <= 57;
}

function usesHashComment(langId: string): boolean {
  return langId === 'python' || langId === 'bash' || langId === 'yaml' || langId === 'toml' ||
    langId === 'ruby' || langId === 'ini' || langId === 'dockerfile' || langId === 'makefile';
}

function usesSlashComment(langId: string): boolean {
  return langId === 'javascript' || langId === 'typescript' || langId === 'arkts' || langId === 'go' ||
    langId === 'rust' || langId === 'java' || langId === 'kotlin' || langId === 'swift' ||
    langId === 'c' || langId === 'cpp' || langId === 'csharp' || langId === 'objc' ||
    langId === 'php' || langId === 'dart' || langId === 'css' || langId === 'json';
}

function lexJsonLine(line: string): Array<CodeToken> {
  const tokens: Array<CodeToken> = [];
  let i = 0;
  const n = line.length;
  while (i < n) {
    const ch = line.charAt(i);
    if (ch === '/' && i + 1 < n && line.charAt(i + 1) === '/') {
      pushToken(tokens, 'comment', line.substring(i));
      break;
    }
    if (ch === '"') {
      let j = i + 1;
      while (j < n) {
        if (line.charAt(j) === '\\' && j + 1 < n) {
          j += 2;
          continue;
        }
        if (line.charAt(j) === '"') {
          j++;
          break;
        }
        j++;
      }
      let k = j;
      while (k < n && (line.charAt(k) === ' ' || line.charAt(k) === '\t')) {
        k++;
      }
      const isKey = k < n && line.charAt(k) === ':';
      pushToken(tokens, isKey ? 'property' : 'string', line.substring(i, j));
      i = j;
      continue;
    }
    if ((ch === '-' && i + 1 < n && isDigit(line.charAt(i + 1))) || isDigit(ch)) {
      let j = i + 1;
      while (j < n && /[0-9.eE+-]/.test(line.charAt(j))) {
        j++;
      }
      pushToken(tokens, 'number', line.substring(i, j));
      i = j;
      continue;
    }
    if (isIdentStart(ch)) {
      let j = i + 1;
      while (j < n && isIdentChar(line.charAt(j))) {
        j++;
      }
      const word = line.substring(i, j);
      if (word === 'true' || word === 'false' || word === 'null') {
        pushToken(tokens, 'keyword', word);
      } else {
        pushToken(tokens, 'plain', word);
      }
      i = j;
      continue;
    }
    pushToken(tokens, 'plain', ch);
    i++;
  }
  return tokens;
}

function lexHtmlOrXmlLine(line: string, state: LexerState): Array<CodeToken> {
  const tokens: Array<CodeToken> = [];
  let i = 0;
  const n = line.length;
  while (i < n) {
    if (state.inHtmlComment) {
      const end = line.indexOf('-->', i);
      if (end < 0) {
        pushToken(tokens, 'comment', line.substring(i));
        return tokens;
      }
      pushToken(tokens, 'comment', line.substring(i, end + 3));
      state.inHtmlComment = false;
      i = end + 3;
      continue;
    }
    if (line.startsWith('<!--', i)) {
      state.inHtmlComment = true;
      continue;
    }
    if (line.charAt(i) === '<') {
      let j = i + 1;
      if (j < n && (line.charAt(j) === '/' || line.charAt(j) === '!' || line.charAt(j) === '?')) {
        j++;
      }
      const nameStart = j;
      while (j < n && /[A-Za-z0-9:_-]/.test(line.charAt(j))) {
        j++;
      }
      if (j > nameStart) {
        pushToken(tokens, 'tag', line.substring(i, j));
        i = j;
        // Scan attributes inside tag until '>'
        while (i < n && line.charAt(i) !== '>') {
          const c = line.charAt(i);
          if (c === '"' || c === "'") {
            let sEnd = i + 1;
            while (sEnd < n && line.charAt(sEnd) !== c) {
              sEnd++;
            }
            if (sEnd < n) sEnd++;
            pushToken(tokens, 'string', line.substring(i, sEnd));
            i = sEnd;
          } else if (/[A-Za-z_:@-]/.test(c)) {
            let aEnd = i + 1;
            while (aEnd < n && /[A-Za-z0-9_.:@-]/.test(line.charAt(aEnd))) {
              aEnd++;
            }
            pushToken(tokens, 'attr', line.substring(i, aEnd));
            i = aEnd;
          } else {
            pushToken(tokens, 'plain', c);
            i++;
          }
        }
        if (i < n && line.charAt(i) === '>') {
          pushToken(tokens, 'tag', '>');
          i++;
        }
        continue;
      }
    }
    pushToken(tokens, 'plain', line.charAt(i));
    i++;
  }
  return tokens;
}

function lexYamlOrIniLine(line: string, langId: string): Array<CodeToken> {
  const tokens: Array<CodeToken> = [];
  const trimmed = line.trimStart();
  if (trimmed.startsWith('#') || (langId === 'ini' && trimmed.startsWith(';'))) {
    pushToken(tokens, 'comment', line);
    return tokens;
  }
  if (langId === 'ini' && trimmed.startsWith('[') && trimmed.endsWith(']')) {
    pushToken(tokens, 'tag', line);
    return tokens;
  }
  const sep = langId === 'yaml' ? ':' : '=';
  const idx = line.indexOf(sep);
  if (idx > 0 && !trimmed.startsWith('- ')) {
    const keyPart = line.substring(0, idx);
    const valPart = line.substring(idx + 1);
    pushToken(tokens, 'property', keyPart);
    pushToken(tokens, 'plain', sep);
    const vTrim = valPart.trim();
    if (vTrim === 'true' || vTrim === 'false' || vTrim === 'null' || vTrim === 'yes' || vTrim === 'no') {
      pushToken(tokens, 'keyword', valPart);
    } else if (/^-?\d+(?:\.\d+)?$/.test(vTrim)) {
      pushToken(tokens, 'number', valPart);
    } else if ((vTrim.startsWith('"') && vTrim.endsWith('"')) || (vTrim.startsWith("'") && vTrim.endsWith("'"))) {
      pushToken(tokens, 'string', valPart);
    } else {
      pushToken(tokens, 'plain', valPart);
    }
    return tokens;
  }
  pushToken(tokens, 'plain', line);
  return tokens;
}

function lexGenericCodeLine(line: string, langId: string, state: LexerState): Array<CodeToken> {
  const tokens: Array<CodeToken> = [];
  const kwSet = KEYWORDS_BY_LANG[langId];
  const hashComment = usesHashComment(langId);
  const slashComment = usesSlashComment(langId);
  const isSql = langId === 'sql';
  const isPython = langId === 'python';
  const isBash = langId === 'bash';
  const isCss = langId === 'css';

  let i = 0;
  const n = line.length;

  // Python / Shell shebang
  if (line.startsWith('#!')) {
    pushToken(tokens, 'comment', line);
    return tokens;
  }

  while (i < n) {
    if (state.inBlockComment) {
      const end = line.indexOf('*/', i);
      if (end < 0) {
        pushToken(tokens, 'comment', line.substring(i));
        return tokens;
      }
      pushToken(tokens, 'comment', line.substring(i, end + 2));
      state.inBlockComment = false;
      i = end + 2;
      continue;
    }

    if (state.tripleQuote.length > 0) {
      const end = line.indexOf(state.tripleQuote, i);
      if (end < 0) {
        pushToken(tokens, 'string', line.substring(i));
        return tokens;
      }
      pushToken(tokens, 'string', line.substring(i, end + 3));
      state.tripleQuote = '';
      i = end + 3;
      continue;
    }

    const ch = line.charAt(i);

    // Line & block comments
    if (hashComment && ch === '#') {
      pushToken(tokens, 'comment', line.substring(i));
      break;
    }
    if (slashComment && ch === '/' && i + 1 < n) {
      const next = line.charAt(i + 1);
      if (next === '/') {
        pushToken(tokens, 'comment', line.substring(i));
        break;
      }
      if (next === '*') {
        state.inBlockComment = true;
        const end = line.indexOf('*/', i + 2);
        if (end < 0) {
          pushToken(tokens, 'comment', line.substring(i));
          return tokens;
        }
        pushToken(tokens, 'comment', line.substring(i, end + 2));
        state.inBlockComment = false;
        i = end + 2;
        continue;
      }
    }
    if (isSql && ch === '-' && i + 1 < n && line.charAt(i + 1) === '-') {
      pushToken(tokens, 'comment', line.substring(i));
      break;
    }
    if (langId === 'lua' && ch === '-' && i + 1 < n && line.charAt(i + 1) === '-') {
      pushToken(tokens, 'comment', line.substring(i));
      break;
    }

    // Python triple-quoted strings / docstrings
    if (isPython && (line.startsWith('"""', i) || line.startsWith("'''", i))) {
      const q = line.substring(i, i + 3);
      const end = line.indexOf(q, i + 3);
      if (end < 0) {
        state.tripleQuote = q;
        pushToken(tokens, 'string', line.substring(i));
        return tokens;
      }
      pushToken(tokens, 'string', line.substring(i, end + 3));
      i = end + 3;
      continue;
    }

    // Python prefixed strings f"...", r"...", b"..."
    if (isPython && (ch === 'f' || ch === 'r' || ch === 'b' || ch === 'u' || ch === 'F' || ch === 'R' || ch === 'B') &&
      i + 1 < n && (line.charAt(i + 1) === '"' || line.charAt(i + 1) === "'")) {
      const q = line.charAt(i + 1);
      if (line.startsWith(q + q + q, i + 1)) {
        const tq = q + q + q;
        const end = line.indexOf(tq, i + 4);
        if (end < 0) {
          state.tripleQuote = tq;
          pushToken(tokens, 'string', line.substring(i));
          return tokens;
        }
        pushToken(tokens, 'string', line.substring(i, end + 3));
        i = end + 3;
        continue;
      }
      let j = i + 2;
      while (j < n) {
        if (line.charAt(j) === '\\' && j + 1 < n) {
          j += 2;
          continue;
        }
        if (line.charAt(j) === q) {
          j++;
          break;
        }
        j++;
      }
      pushToken(tokens, 'string', line.substring(i, j));
      i = j;
      continue;
    }

    // Regular strings
    if (ch === '"' || ch === "'" || (ch === '`' && (langId === 'javascript' || langId === 'typescript' || langId === 'arkts' || langId === 'go' || langId === 'bash'))) {
      let j = i + 1;
      while (j < n) {
        if (line.charAt(j) === '\\' && j + 1 < n) {
          j += 2;
          continue;
        }
        if (line.charAt(j) === ch) {
          j++;
          break;
        }
        j++;
      }
      pushToken(tokens, 'string', line.substring(i, j));
      i = j;
      continue;
    }

    // Decorators / Annotations / ObjC directives / CSS @rules
    if (ch === '@' && i + 1 < n && isIdentStart(line.charAt(i + 1))) {
      let j = i + 2;
      while (j < n && (isIdentChar(line.charAt(j)) || line.charAt(j) === '.')) {
        j++;
      }
      pushToken(tokens, 'decorator', line.substring(i, j));
      i = j;
      continue;
    }

    // Shell CLI flags (--key, --check, -rf)
    if (isBash && ch === '-' && (i === 0 || line.charAt(i - 1) === ' ' || line.charAt(i - 1) === '\t') &&
      i + 1 < n && /[A-Za-z0-9-]/.test(line.charAt(i + 1))) {
      let j = i + 1;
      while (j < n && /[A-Za-z0-9_-]/.test(line.charAt(j))) {
        j++;
      }
      pushToken(tokens, 'flag', line.substring(i, j));
      i = j;
      continue;
    }

    // Shell variables ($VAR / ${VAR})
    if (isBash && ch === '$' && i + 1 < n) {
      let j = i + 1;
      if (line.charAt(j) === '{') {
        const close = line.indexOf('}', j + 1);
        j = close >= 0 ? close + 1 : n;
      } else {
        while (j < n && isIdentChar(line.charAt(j))) {
          j++;
        }
      }
      pushToken(tokens, 'property', line.substring(i, j));
      i = j;
      continue;
    }

    // C/C++ preprocessor directives (#include, #define)
    if ((langId === 'c' || langId === 'cpp' || langId === 'objc') && ch === '#' && line.substring(0, i).trim().length === 0) {
      let j = i + 1;
      while (j < n && /[A-Za-z_]/.test(line.charAt(j))) {
        j++;
      }
      pushToken(tokens, 'decorator', line.substring(i, j));
      i = j;
      continue;
    }

    // Numbers
    if (isDigit(ch) && (i === 0 || !isIdentChar(line.charAt(i - 1)))) {
      let j = i + 1;
      if (ch === '0' && j < n && (line.charAt(j) === 'x' || line.charAt(j) === 'X' || line.charAt(j) === 'b' || line.charAt(j) === 'B')) {
        j++;
        while (j < n && /[0-9a-fA-F_]/.test(line.charAt(j))) {
          j++;
        }
      } else {
        while (j < n && /[0-9._eE]/.test(line.charAt(j))) {
          j++;
        }
      }
      pushToken(tokens, 'number', line.substring(i, j));
      i = j;
      continue;
    }

    // Identifiers, keywords, types, functions, CSS properties
    if (isIdentStart(ch)) {
      let j = i + 1;
      while (j < n && (isIdentChar(line.charAt(j)) || (isCss && line.charAt(j) === '-'))) {
        j++;
      }
      const word = line.substring(i, j);
      const upperWord = isSql ? word.toUpperCase() : word;
      if (kwSet !== undefined && kwSet.has(upperWord)) {
        pushToken(tokens, 'keyword', word);
      } else if (isCss && j < n && line.charAt(j) === ':') {
        pushToken(tokens, 'property', word);
      } else if (BUILTIN_TYPES.has(word)) {
        pushToken(tokens, 'type', word);
      } else if (j < n && line.charAt(j) === '(') {
        pushToken(tokens, 'function', word);
      } else if (/^[A-Z][A-Za-z0-9_]*$/.test(word) && word !== word.toUpperCase()) {
        pushToken(tokens, 'type', word);
      } else {
        pushToken(tokens, 'plain', word);
      }
      i = j;
      continue;
    }

    pushToken(tokens, 'plain', ch);
    i++;
  }

  return tokens;
}

export function tokenizeCodeLines(code: string, langHint: string, maxHighlightLines: number = 1500): Array<CodeHighlightLine> {
  const info = detectCodeLanguage(langHint);
  const langId = info.id;
  const rawLines = (code || '').replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
  const out: Array<CodeHighlightLine> = [];
  const state: LexerState = { inBlockComment: false, inHtmlComment: false, tripleQuote: '' };

  for (let idx = 0; idx < rawLines.length; idx++) {
    const line = rawLines[idx];
    let tokens: Array<CodeToken>;
    if (idx >= maxHighlightLines || langId === 'plain' || langId === 'markdown') {
      tokens = [{ kind: 'plain', text: line.length > 0 ? line : ' ' }];
    } else if (langId === 'diff') {
      if (line.startsWith('+') && !line.startsWith('+++')) {
        tokens = [{ kind: 'diffAdd', text: line }];
      } else if (line.startsWith('-') && !line.startsWith('---')) {
        tokens = [{ kind: 'diffDel', text: line }];
      } else if (line.startsWith('@@')) {
        tokens = [{ kind: 'decorator', text: line }];
      } else {
        tokens = [{ kind: 'plain', text: line.length > 0 ? line : ' ' }];
      }
    } else if (langId === 'json') {
      tokens = lexJsonLine(line);
    } else if (langId === 'html' || langId === 'xml') {
      tokens = lexHtmlOrXmlLine(line, state);
    } else if (langId === 'yaml' || langId === 'ini' || langId === 'toml') {
      tokens = lexYamlOrIniLine(line, langId);
    } else {
      tokens = lexGenericCodeLine(line, langId, state);
    }
    if (tokens.length === 0) {
      tokens = [{ kind: 'plain', text: ' ' }];
    }
    out.push({ lineNumber: idx + 1, tokens: tokens });
  }
  return out;
}

export function codeTokenColor(kind: string, isDark: boolean): string {
  if (isDark) {
    switch (kind) {
      case 'keyword': return '#C678DD';
      case 'string': return '#98C379';
      case 'comment': return '#7F848E';
      case 'number': return '#D19A66';
      case 'type': return '#E5C07B';
      case 'function': return '#61AFEF';
      case 'decorator': return '#56B6C2';
      case 'tag': return '#E06C75';
      case 'attr': return '#D19A66';
      case 'property': return '#7DD3FC';
      case 'flag': return '#60A5FA';
      case 'diffAdd': return '#4ADE80';
      case 'diffDel': return '#F87171';
      default: return '#E5E7EB';
    }
  }
  switch (kind) {
    case 'keyword': return '#CF222E';
    case 'string': return '#0A3069';
    case 'comment': return '#6E7781';
    case 'number': return '#0550AE';
    case 'type': return '#953800';
    case 'function': return '#8250DF';
    case 'decorator': return '#0550AE';
    case 'tag': return '#116329';
    case 'attr': return '#953800';
    case 'property': return '#0550AE';
    case 'flag': return '#0969DA';
    case 'diffAdd': return '#116329';
    case 'diffDel': return '#CF222E';
    default: return '#1F2328';
  }
}

export function parseDelimitedTable(rawText: string, isTsv: boolean, maxRows: number = 300): Array<Array<string>> {
  const delimiter = isTsv ? '\t' : ',';
  const rows: Array<Array<string>> = [];
  const text = (rawText || '').replace(/^\uFEFF/, '');
  if (text.trim().length === 0) {
    return rows;
  }
  let row: Array<string> = [];
  let cell = '';
  let inQuotes = false;
  let i = 0;
  const n = text.length;

  while (i < n && rows.length < maxRows) {
    const ch = text.charAt(i);
    if (inQuotes) {
      if (ch === '"') {
        if (i + 1 < n && text.charAt(i + 1) === '"') {
          cell += '"';
          i += 2;
        } else {
          inQuotes = false;
          i++;
        }
      } else {
        cell += ch;
        i++;
      }
      continue;
    }
    if (ch === '"' && cell.length === 0) {
      inQuotes = true;
      i++;
    } else if (ch === delimiter) {
      row.push(cell);
      cell = '';
      i++;
    } else if (ch === '\r' || ch === '\n') {
      row.push(cell);
      cell = '';
      if (row.some((c: string): boolean => c.trim().length > 0)) {
        rows.push(row);
      }
      row = [];
      if (ch === '\r' && i + 1 < n && text.charAt(i + 1) === '\n') {
        i += 2;
      } else {
        i++;
      }
    } else {
      cell += ch;
      i++;
    }
  }
  if (rows.length < maxRows && (cell.length > 0 || row.length > 0)) {
    row.push(cell);
    if (row.some((c: string): boolean => c.trim().length > 0)) {
      rows.push(row);
    }
  }
  return rows;
}

export function extractInlineHtmlBlock(markdownText: string): string {
  if (!markdownText || markdownText.length === 0) {
    return '';
  }
  const fenceRe = /```(?:html|htm|xhtml)\s*\n([\s\S]*?)```/i;
  const fenceMatch = fenceRe.exec(markdownText);
  if (fenceMatch && fenceMatch[1] && fenceMatch[1].trim().length > 0) {
    return fenceMatch[1].trim();
  }
  const docRe = /(<!doctype\s+html[\s\S]*?<\/html>|<html[\s>][\s\S]*?<\/html>)/i;
  const docMatch = docRe.exec(markdownText);
  if (docMatch && docMatch[1] && docMatch[1].trim().length > 0) {
    return docMatch[1].trim();
  }
  return '';
}
