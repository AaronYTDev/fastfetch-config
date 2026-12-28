import html, os, re, sys

out_path = sys.argv[1]
ver = sys.argv[2]
raw_text = os.environ.get("FF_SNAP_RAW", "")

# Strip non-SGR escape sequences (OSC, cursor moves, etc.)
raw_text = re.sub(r'\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '', raw_text)
raw_text = re.sub(r'\x1b\[[0-9;?]*[A-LN-Za-ln-z]', '', raw_text)
lines = raw_text.splitlines() or ["(empty)"]

PAL16 = {
    30: "#1e222a", 31: "#e06c75", 32: "#98c379", 33: "#e5c07b",
    34: "#61afef", 35: "#c678dd", 36: "#56b6c2", 37: "#dcdfe4",
    90: "#5c6370", 91: "#ff7a85", 92: "#a6e3a1", 93: "#f9e2af",
    94: "#89b4fa", 95: "#cba6f7", 96: "#94e2d5", 97: "#ffffff",
}

def idx256_hex(n):
    if n < 16:
        base = [
            "#1e222a","#e06c75","#98c379","#e5c07b","#61afef","#c678dd","#56b6c2","#dcdfe4",
            "#5c6370","#ff7a85","#a6e3a1","#f9e2af","#89b4fa","#cba6f7","#94e2d5","#ffffff"
        ]
        return base[n]
    if n < 232:
        n -= 16
        r, g, b = n // 36, (n % 36) // 6, n % 6
        vals = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (vals[r], vals[g], vals[b])
    v = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (v, v, v)

sgr_re = re.compile(r'\x1b\[([0-9;]*)m')
default_fg = "#d8dee9"
parsed_lines = []
max_cols = 40

for ln in lines:
    fg = default_fg
    bold = False
    dim = False
    spans = []
    pos = 0
    vis_len = 0
    for m in sgr_re.finditer(ln):
        chunk = ln[pos:m.start()]
        if chunk:
            spans.append((chunk, fg, bold, dim))
            vis_len += len(chunk)
        codes = [int(x) for x in m.group(1).split(";") if x.isdigit()] if m.group(1) else [0]
        i = 0
        while i < len(codes):
            c = codes[i]
            if c == 0:
                fg = default_fg; bold = False; dim = False
            elif c == 1:
                bold = True
            elif c == 2:
                dim = True
            elif c == 22:
                bold = False; dim = False
            elif c in PAL16:
                fg = PAL16[c]
            elif c == 39:
                fg = default_fg
            elif c == 38 and i + 1 < len(codes):
                if codes[i + 1] == 5 and i + 2 < len(codes):
                    fg = idx256_hex(codes[i + 2] % 256)
                    i += 2
                elif codes[i + 1] == 2 and i + 4 < len(codes):
                    fg = "#%02x%02x%02x" % (codes[i + 2] & 255, codes[i + 3] & 255, codes[i + 4] & 255)
                    i += 4
            i += 1
        pos = m.end()
    tail = ln[pos:]
    if tail:
        spans.append((tail, fg, bold, dim))
        vis_len += len(tail)
    max_cols = max(max_cols, vis_len)
    parsed_lines.append(spans)

char_w = 8.4
line_h = 19
pad_x = 24
header_h = 38
pad_y = 20
width = int(max(520, min(1400, max_cols * char_w + pad_x * 2)))
height = int(header_h + pad_y * 2 + len(parsed_lines) * line_h)

svg = [
    f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
    '  <defs>',
    '    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">',
    '      <stop offset="0%" stop-color="#141821"/>',
    '      <stop offset="100%" stop-color="#1b2230"/>',
    '    </linearGradient>',
    '  </defs>',
    f'  <rect width="{width}" height="{height}" rx="12" fill="url(#bg)" stroke="#2e384d" stroke-width="1.2"/>',
    f'  <rect x="0" y="0" width="{width}" height="{header_h}" rx="12" fill="#10141c"/>',
    f'  <rect x="0" y="{header_h - 10}" width="{width}" height="10" fill="#10141c"/>',
    f'  <line x1="0" y1="{header_h}" x2="{width}" y2="{header_h}" stroke="#252e40" stroke-width="1"/>',
    '  <circle cx="22" cy="19" r="5.5" fill="#ff5f56"/>',
    '  <circle cx="40" cy="19" r="5.5" fill="#ffbd2e"/>',
    '  <circle cx="58" cy="19" r="5.5" fill="#27c93f"/>',
    f'  <text x="{width // 2}" y="23" text-anchor="middle" fill="#7c8aa5" font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,monospace" font-size="12">fastfetch-config {html.escape(ver)}</text>',
    '  <g font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,Liberation Mono,monospace" font-size="13.5" xml:space="preserve">',
]

y = header_h + pad_y + 12
for spans in parsed_lines:
    if not spans:
        y += line_h
        continue
    parts = [f'    <text x="{pad_x}" y="{y}">']
    for txt, fg, bold, dim in spans:
        esc = html.escape(txt)
        attrs = [f'fill="{fg}"']
        if bold:
            attrs.append('font-weight="700"')
        if dim:
            attrs.append('opacity="0.65"')
        parts.append(f'<tspan {" ".join(attrs)}>{esc}</tspan>')
    parts.append('</text>')
    svg.append("".join(parts))
    y += line_h

svg.append('  </g>')
svg.append('</svg>')
with open(out_path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(svg) + "\n")
