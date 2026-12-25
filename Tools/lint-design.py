#!/usr/bin/env python3
"""Design-system lint for Centavo («Noche ticket»).

Fails (exit 1) when a view writes a value that must come from the design system:
numbers in layout modifiers, fixed font sizes, literal or system colors, hand-made
prominent buttons, aggressive minimumScaleFactor, a menu `Picker` in the system's typeface
(use `TicketMenuPicker`), the system's keyboard toolbar (use `.keyboardBar`)… See
docs/DESIGN_SYSTEM.md.

Since the 2026-11-20 audit (CT-7) also: a bare «Aceptar», «OK», «Omitir», «Siguiente» or
«Continuar» (here and in CentavoCore's sources), «Cancelar» in a question, capitals on a button,
a touch area under 44 pt, «+» for anything but adding and the ambiguous ↓; and, in Centavo/Theme,
a spacing of 12 or a step off the scale 4·8·16·24·32·48·64, and a letter under 12 pt.

Usage: Tools/lint-design.sh [--quiet] [--summary] [files…]
(no files = every .swift under Centavo/Screens, Centavo/Components, Centavo/App and CentavoWidgets)

Per-line exception: end the line with `// ds-allow: <why>`. The reason is required; every
exception is counted and listed at the end, so they stay visible in review.
Standard library only (runs on macOS and Linux, no dependencies).
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "Centavo"

# The code that draws views. Model/, Intents/ and the rest hold no layout.
UI_DIRS = [APP / "Screens", APP / "Components", APP / "App", ROOT / "CentavoWidgets"]

CORE_SOURCES = ROOT / "Packages" / "CentavoCore" / "Sources"

# Where the tokens are defined: the only place allowed to write the raw values.
TOKEN_DIRS = [APP / "Theme"]

# Files that draw Apple's Shortcuts app on purpose (the setup guide). They copy another
# app's measurements and type, so layout and font rules don't apply; colors still do
# (they must use Theme.Shortcuts).
DRAWINGS = {
    APP / "Screens" / "ShortcutsDrawing.swift",
    APP / "Screens" / "GuideFrames.swift",
    APP / "Components" / "ArtKit.swift",
    APP / "Screens" / "Tutorial" / "StageArt.swift",
}

NUM = r"(?<![\w.])-?\d+(?:\.\d+)?(?![\w])"

# Modifiers / labels whose argument must be a token, never a number.
NUMERIC_ARGS = [
    "padding", "spacing", "cornerRadius", "presentationCornerRadius", "lineWidth", "frame",
    "opacity", "offset", "tracking", "kerning", "minimumScaleFactor", "lineSpacing",
    "scaleEffect", "blur", "shadow", "dash", "duration", "delay", "bounce", "minimum",
    "maximum", "width", "height", "minWidth", "maxWidth", "minHeight", "maxHeight",
    "idealWidth", "idealHeight", "radius",
]
ARG_RE = re.compile(r"(?<![\w])(?:\.)?(" + "|".join(NUMERIC_ARGS) + r")\s*([(:])")

COLOR_NAMES = ("red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|"
               "white|black|gray|grey|primary|secondary|accentColor")

RULES = [
    # (id, regex, message, applies to drawings)
    ("font-system-size", re.compile(r"\.font\(\s*\.system\("),
     "tamaño de fuente fijo: usa .font(.ticket(.rol)) (TicketStyle)", False),
    ("font-ticket-size", re.compile(r"\.ticket\(\s*-?\d"),
     "tamaño de letra con número: usa un rol de TicketStyle, p. ej. .ticket(.body)",
     # Also in the drawings (2026-12-09): they copy Atajos' type with .system; the ticket's
     # letter in them is Al día's own words (a step's caption, its number), so it takes a role.
     True),
    ("font-system-style", re.compile(
        r"\.font\(\s*\.(largeTitle|title|title2|title3|headline|subheadline|body|callout|"
        r"footnote|caption|caption2)\b"),
     "estilo de texto del sistema: el texto usa .ticket(.rol); los símbolos, Theme.Symbol", False),
    ("color-literal", re.compile(
        r"\b(Color|UIColor)\(\s*(red|hex|white|\.sRGB|\.displayP3|hue|uiColor|cgColor)\b|"
        r"#colorLiteral|0x[0-9A-Fa-f]{6}\b"),
     "color literal: usa un color de Theme", True),
    ("color-system", re.compile(
        r"(?:\bColor\.|(?:foregroundStyle|foregroundColor|tint|fill|stroke|background|"
        r"strokeBorder)\(\s*\.)(" + COLOR_NAMES + r")\b"),
     "color del sistema: usa un color de Theme (el modo oscuro es forzado)", True),
    ("hand-made-prominent", re.compile(r"\.buttonStyle\(\s*\.(borderedProminent|glassProminent)"),
     "botón prominente a mano: usa .ticketProminent()", False),
    ("system-bordered", re.compile(r"\.buttonStyle\(\s*\.(bordered|glass)\s*\)"),
     "botón gris del sistema: usa TicketChip (sugerencias) o SecondaryButton", False),
    ("color-scheme", re.compile(r"\.preferredColorScheme\("),
     "esquema de color a mano: la app ya fuerza el oscuro; en #Preview usa .ticketPreview()",
     False),
    ("system-keyboard-bar", re.compile(r"placement:\s*\.keyboard\b"),
     "barra de teclado del sistema (en iOS 26 flota sobre lo que se llena): usa .keyboardBar { … }",
     False),
    ("hand-made-bottom-bar", re.compile(r"\.safeArea(?:Bar|Inset)\(\s*edge:\s*\.bottom\b"),
     "barra de abajo a mano: usa .saveBar(…) o .bottomBar { … } (una sola altura en toda la app)", False),
    ("scaled-metric-number", re.compile(r"@ScaledMetric[^=]*=\s*-?\d"),
     "@ScaledMetric con número: usa un valor de Theme.Size como base", False),
    # One way to draw each shared piece (2026-11-16, design-system sweep): before, each was
    # copied by hand in two to eight screens and the copies drifted.
    ("hero-figure", re.compile(r"\.ticket\(\s*\.hero\s*\)"),
     "cifra grande a mano: usa .heroFigure() (tamaño, aire del «$», recorte y encogido)", False),
    ("ticket-outline", re.compile(r"dash:\s*Theme\.Dash\.ticket\b"),
     "borde punteado de ticket a mano: usa .ticketOutline()", False),
    ("ticket-panel", re.compile(r"background\(\s*Theme\.surface\s*,\s*in:"),
     "panel a mano: usa .ticketPanel() (o .selectableCard si se elige)", False),
    ("problem-alert", re.compile(r"\.alert\(.*isPresented:\s*Binding\(get:"),
     "aviso de error a mano: usa .problemAlert(problem:) («No se guardó» y un «Aceptar»)", False),
]

# Files outside Theme/ allowed to use a rule, and why.
RULE_EXEMPT = {
    "color-scheme": {APP / "App" / "CentavoApp.swift", APP / "Components" / "Preview.swift"},
    "hand-made-prominent": {APP / "Components" / "Buttons.swift"},
    "system-bordered": {APP / "Components" / "Buttons.swift"},
    "ticket-outline": {APP / "Components" / "TicketShapes.swift"},
    "ticket-panel": {APP / "Components" / "TicketShapes.swift"},
    "hand-made-bottom-bar": {APP / "Components" / "SaveBar.swift", APP / "Components" / "KeyboardBar.swift"},
    "problem-alert": {APP / "Components" / "ProblemAlert.swift"},
}

ALLOW_RE = re.compile(r"//\s*ds-allow\b:?\s*(.*)$")

# Words a button never says alone (owner, X1-B, 2026-11-20; audit CT-2/CT-7): «Continuar» and
# «Siguiente» only with their object («Ver el siguiente paso»), «Omitir» is «Ahora no», «Aceptar»
# says nothing (in a problem alert, «Intentar otra vez»; in a notice, «Entendido, cerrar»).
BARE_WORDS = ("Aceptar", "OK", "Ok", "Siguiente", "Continuar", "Omitir")
BARE_RE = re.compile(r'"(' + "|".join(BARE_WORDS) + r')"')
CANCEL_ROLE_RE = re.compile(r'Button\(\s*"Cancelar"\s*,\s*role:\s*\.cancel')
FIELD_RE = re.compile(r"(?<![\w.])(?:SecureField|TextField)\(")
DENY_RE = re.compile(r'denyLabel:\s*"Cancelar"')
MENU_WORD_RE = re.compile(r'"[^"]*\bMás ›')


# One icon, one idea (audit CT-5, 2026-11-20): «+» only adds, and the down arrow said both
# «Importar» and «Guardar una copia». A `TicketChip` with «+» names what it adds («Renta»).
PLUS_RE = re.compile(r'(?:Label|LinkActionLabel|PrimaryButtonLabel|IconRow|Button)\(\s*"([^"]+)"[^)]*systemImage:\s*"plus"')
PLUS_WORDS = ("Agregar", "Anotar", "Nueva", "Nuevo")
AMBIGUOUS_SYMBOLS = ("square.and.arrow.down",)

# No real brand in an example (owner, 2026-12-22): «Tienda», «Taxi», «Banco azul».
BRAND_RE = re.compile(r'"[^"]*\b(Oxxo|OXXO|Uber|Netflix|Spotify|BBVA|Nu|Liverpool|Cinépolis|Steam|Starbucks|Walmart|Soriana|Rappi|Amazon|Amex|Banamex|Santander|Totalplay|Telmex)\b[^"]*"')


def copy_problems_raw(raw: str, brands: bool = True):
    code = strip_comment(raw)
    out = []
    brand = BRAND_RE.search(code) if brands else None
    if brand:
        out.append(("brand-in-example",
                    f"«{brand.group(1)}» es una marca: los ejemplos usan genéricos («Tienda», «Taxi», «Banco azul»)"))
    plus = PLUS_RE.search(code)
    if plus and not plus.group(1).startswith(PLUS_WORDS):
        out.append(("icon-one-idea",
                    f"«+» en «{plus.group(1)}»: el «+» solo agrega; usa otro símbolo (un ícono, una idea)"))
    if any(f'"{symbol}"' in code for symbol in AMBIGUOUS_SYMBOLS):
        out.append(("icon-one-idea",
                    "flecha ↓ de dos ideas: «Importar» es tray.and.arrow.down y «Guardar una copia», "
                    "externaldrive"))
    if BARE_RE.search(code):
        word = BARE_RE.search(code).group(1)
        out.append(("bare-button-word",
                    f"«{word}» solo: un botón dice qué hace con su objeto («Ver el siguiente paso», "
                    "«Ahora no», «Entendido, cerrar», «Intentar otra vez»)"))
    # One name for the menu on screen (2026-12-09): «··· › Ajustes», as its button shows; one
    # text said «Más › Ajustes», a name that only VoiceOver uses (`spokenMenuPath` says it).
    if MENU_WORD_RE.search(code):
        out.append(("menu-path",
                    "«Más ›» en un texto: en pantalla el menú es «··· ›»; VoiceOver lo dice con "
                    ".spokenMenuPath(…)"))
    if DENY_RE.search(code):
        out.append(("cancel-in-question",
                    "«Cancelar» al confirmar con Siri: di qué hace («Conservarlo»)"))
    return out


BUTTON_OPEN_RE = re.compile(r"(?<![\w.])(?:Button|Link)\b[^{]*\{\s*$|label:\s*\{\s*$|(?<![\w.])Button\s*\(")


def in_button_label(codes, index):
    """True when the modifier on this line styles a button's title: its statement is a `Button(…)`,
    or it sits in the label block of one (a few lines up, inside the same block)."""
    line = codes[index].strip()
    if not line.startswith("."):
        return bool(re.match(r"^(?:Button|Link)\s*\(", line))
    if re.match(r"^(?:Button|Link)\s*\(", owner_of_chain(codes, index)):
        return True
    depth = 0
    for j in range(index - 1, max(-1, index - 8), -1):
        line = codes[j]
        depth += line.count("}") - line.count("{")
        if depth < 0:
            return bool(BUTTON_OPEN_RE.search(line))
    return False


SIZE_TOKEN_RE = re.compile(r"static\s+let\s+(\w+)\s*:\s*CGFloat\s*=\s*(-?\d+(?:\.\d+)?)")


def theme_sizes():
    """`Theme.Size.<name>` → points, read from Centavo/Theme (every `extension Theme.Size` too)."""
    sizes = {}
    for f in sorted((APP / "Theme").glob("*.swift")):
        inside = False
        depth = 0
        for line in f.read_text(encoding="utf-8").splitlines():
            code = strip_comment(line)
            if re.search(r"\benum\s+Size\b|extension\s+Theme\.Size\b", code):
                inside, depth = True, 0
            if inside:
                m = SIZE_TOKEN_RE.search(code)
                if m:
                    sizes[m.group(1)] = float(m.group(2))
                depth += code.count("{") - code.count("}")
                if depth <= 0 and "}" in code:
                    inside = False
    return sizes


SIZES = None
TAP = 44.0


def scaled_bases(codes):
    """`@ScaledMetric … var name … = Theme.Size.token` in this file: name → token."""
    bases = {}
    for c in codes:
        m = re.search(r"@ScaledMetric[^=]*\bvar\s+(\w+)[^=]*=\s*Theme\.Size\.(\w+)", c)
        if m:
            bases[m.group(1)] = m.group(2)
    return bases


def block_at(codes, i):
    """The line and, if it leaves a block open, what is inside it."""
    depth, out = 0, []
    for c in codes[i:i + 40]:
        out.append(c)
        depth += c.count("{") - c.count("}")
        if depth <= 0:
            break
    return out


def small_touch(codes, index, bases):
    """The first size under 44 pt in the `.frame` just before a `.contentShape` (same chain)."""
    global SIZES
    if SIZES is None:
        SIZES = theme_sizes()
    for j in range(index - 1, max(-1, index - 4), -1):
        line = codes[j].strip()
        if not line.startswith("."):
            return None
        if line.startswith(".frame("):
            for m in re.finditer(r"\b(width|height|minWidth|minHeight):\s*([\w.]+)", line):
                value = m.group(2)
                token = value.split("Theme.Size.", 1)[1] if value.startswith("Theme.Size.") else bases.get(value)
                if token and token in SIZES and SIZES[token] < TAP:
                    return (token, SIZES[token])
            return None
    return None


# The type and the spacing scale, where they are defined (`Centavo/Theme/`), CT-7 (2026-11-20).
SPACE_SCALE = {0, 4, 8, 16, 24, 32, 48, 64}
# Named exceptions to the scale, each with its reason in Tokens.swift and docs/DESIGN_SYSTEM.md.
SPACE_EXCEPTIONS = {"outset", "tileLine", "tileItem", "screen"}
LETTER_FLOOR = 12


def lint_theme():
    """Spacing tokens on the scale 4·8·16·24·32·48·64 (never 12, X3-B) and no letter under 12 pt."""
    problems = []
    tokens = APP / "Theme" / "Tokens.swift"
    for f in sorted((APP / "Theme").glob("*.swift")):
        lines = f.read_text(encoding="utf-8").splitlines()
        rel = f.relative_to(ROOT)
        in_space = False
        in_size_switch = False
        depth = 0
        for n, raw in enumerate(lines, 1):
            code = strip_comment(raw)
            if re.search(r"\benum\s+Space\b|extension\s+Theme\.Space\b", code):
                in_space, depth = True, 0
            if in_space:
                m = SIZE_TOKEN_RE.search(code)
                if m:
                    name, value = m.group(1), float(m.group(2))
                    if abs(value) == 12:
                        problems.append((rel, n, "space-12",
                                         "un espacio de 12: la escala es 4·8·16·24·32·48·64 (X3-B); usa 8 o 16",
                                         raw.strip()))
                    elif f == tokens and abs(value) not in SPACE_SCALE and name not in SPACE_EXCEPTIONS \
                            and not ALLOW_RE.search(raw):
                        problems.append((rel, n, "space-scale",
                                         "un paso de espacio fuera de la escala 4·8·16·24·32·48·64",
                                         raw.strip()))
                depth += code.count("{") - code.count("}")
                if depth <= 0 and "}" in code:
                    in_space = False
            if re.search(r"\bvar\s+size\s*:\s*CGFloat\s*\{", code):
                in_size_switch = True
                continue
            if in_size_switch:
                for m in re.finditer(r"case\s+[^:]+:\s*(\d+(?:\.\d+)?)\s*$", code):
                    if float(m.group(1)) < LETTER_FLOOR:
                        problems.append((rel, n, "letter-under-12",
                                         "letra de menos de 12 pt: nada que se lee va abajo de 12 (CT-6)",
                                         raw.strip()))
                if code.strip() == "}" and raw.startswith("    }"):
                    in_size_switch = False
            m = re.search(r"static\s+let\s+smallest\s*:\s*CGFloat\s*=\s*(\d+(?:\.\d+)?)", code)
            if m and float(m.group(1)) < LETTER_FLOOR:
                problems.append((rel, n, "letter-under-12",
                                 "letra de menos de 12 pt: nada que se lee va abajo de 12 (CT-6)", raw.strip()))
    return problems



def strip_comment(line: str) -> str:
    """Drops a trailing // comment that is not inside a string literal."""
    in_str = False
    i = 0
    while i < len(line):
        c = line[i]
        if c == "\\" and in_str:
            i += 2
            continue
        if c == '"':
            in_str = not in_str
        elif not in_str and line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def strip_strings(line: str) -> str:
    """Blanks string literals so numbers inside text («Cada 2 semanas») don't count."""
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', line)


def arg_span(code: str, start: int, opener: str) -> str:
    """The argument text after `name(` (balanced) or `name:` (up to , or ) at depth 0)."""
    depth = 1 if opener == "(" else 0
    out = []
    i = start
    while i < len(code):
        c = code[i]
        if c in "([":
            depth += 1
        elif c in ")]":
            depth -= 1
            if depth < 0 or (opener == "(" and depth == 0):
                break
        elif c == "," and depth == 0 and opener == ":":
            break
        out.append(c)
        i += 1
    return "".join(out)


def numeric_violation(code: str):
    for m in ARG_RE.finditer(code):
        name, opener = m.group(1), m.group(2)
        span = arg_span(code, m.end(), opener)
        # `.infinity`, tokens and expressions without literals are fine.
        if re.search(NUM, span):
            return name
    return None


def owner_of_chain(codes, index):
    """The statement a modifier line belongs to: walks up over the modifiers before it
    (and over the blocks they close) and returns that statement's first line."""
    j = index - 1
    while j >= 0:
        line = codes[j].strip()
        if not line:
            return ""
        if line[0] in "})":
            # A block or call ends here: back to the line that opens it.
            depth = 0
            while j >= 0:
                for c in reversed(codes[j]):
                    if c in "})":
                        depth += 1
                    elif c in "{(":
                        depth -= 1
                if depth <= 0:
                    break
                j -= 1
            line = codes[j].strip() if j >= 0 else ""
        if not line.startswith("."):
            return line
        j -= 1
    return ""


TAP_FRAME_RE = re.compile(r"^\.frame\([^)]*\bmin(?:Width|Height):\s*Theme\.Size\.tapTarget")
BUTTON_RE = re.compile(r"^(?:Button|Link|ShareLink|Menu)\s*[({]")


# A menu choice writes its value in the system's typeface: `TicketMenuPicker` does not (2026-11-11).
MENU_PICKER_FILE = APP / "Components" / "TicketMenuPicker.swift"
PICKER_RE = re.compile(r"(?<![\w.])Picker\s*\(")
PICKER_STYLE_RE = re.compile(r"\.pickerStyle\(\s*\.(\w+)")
MENU_OPEN_RE = re.compile(r"(?<![\w.])Menu\s*(?:\([^{]*\))?\s*\{\s*$")
MENU_PICKER_MESSAGE = ("selector de menú con la letra del sistema: usa TicketMenuPicker "
                       "(o dale .pickerStyle(.segmented) / .inline)")


def system_menu_picker(codes, index):
    """True when the `Picker(` on this line ends up as the system's menu: it says `.menu`, or
    it says no style and is not the content of a `Menu { … }` (in a form, no style is a menu)."""
    depth = 0
    j = index
    while j < len(codes):
        line = codes[j]
        if j > index and depth <= 0 and not line.strip().startswith("."):
            break
        style = PICKER_STYLE_RE.search(line)
        if style and depth <= 0:
            return style.group(1) == "menu"
        for c in line[PICKER_RE.search(line).start():] if j == index else line:
            if c in "({[":
                depth += 1
            elif c in ")}]":
                depth -= 1
        j += 1
    k = index - 1
    while k >= 0 and not codes[k].strip():
        k -= 1
    return not (k >= 0 and MENU_OPEN_RE.search(codes[k]))


def lint_file(path: Path):
    problems, allows = [], []
    drawing = path in DRAWINGS
    lines = path.read_text(encoding="utf-8").splitlines()
    codes = [strip_strings(strip_comment(line)) for line in lines]
    in_block_comment = False
    for n, raw in enumerate(lines, 1):
        stripped = raw.strip()
        if in_block_comment:
            if "*/" in stripped:
                in_block_comment = False
            continue
        if stripped.startswith("/*"):
            in_block_comment = "*/" not in stripped
            continue
        if stripped.startswith("//"):
            continue
        allow = ALLOW_RE.search(raw)
        code = strip_strings(strip_comment(raw))
        found = []
        for rule_id, regex, message, on_drawings in RULES:
            if drawing and not on_drawings:
                continue
            if path in RULE_EXEMPT.get(rule_id, ()):
                continue
            if regex.search(code):
                found.append((rule_id, message))
        # A frame around a button gives it room, not a bigger touch area: only its label is.
        if TAP_FRAME_RE.match(code.strip()) and BUTTON_RE.match(owner_of_chain(codes, n - 1)):
            found.append(("tap-target-outside",
                          "el área de toque no crece con un .frame por fuera del botón: usa "
                          ".buttonStyle(.tapTarget) o pon el .frame dentro de su etiqueta"))
        if not drawing and path != MENU_PICKER_FILE and PICKER_RE.search(code) \
                and system_menu_picker(codes, n - 1):
            found.append(("system-menu-picker", MENU_PICKER_MESSAGE))
        if not drawing:
            name = numeric_violation(code)
            if name:
                found.append(("magic-number",
                              f"número suelto en `{name}`: usa Theme.Space/Radius/Size/Stroke/"
                              "Opacity/Tracking/MinimumScale/Motion"))
        # A field component anchors its row's line at its own edge (`anchorsRowSeparator`):
        # otherwise iOS starts it at the row's first text and it looks broken (2026-11-14).
        if path.parent == APP / "Components" and re.search(r"(?<![\w.])TextField\(", code) \
                and not any("anchorsRowSeparator" in c or "ticketField" in c for c in codes[n - 1:n + 12]):
            found.append(("field-separator",
                          "un campo de componente sin .anchorsRowSeparator(): la línea de su "
                          "renglón empezaría en otro texto y se vería cortada"))
        # What is saved reaches the screen on its own (`@AppStorage`), without the animation that
        # wrapped the tap: the yearly notices' card went away in one frame (2026-12-25).
        if re.search(r"(?<![\w.])withAnimation\(", code) and re.search(r"\w+Book\.(?:set|change)\(|UserDefaults\.standard\.set\(",
                                                                   " ".join(block_at(codes, n - 1))):
            found.append(("saved-animation",
                          "withAnimation alrededor de algo que se guarda no anima nada: la pantalla brinca. "
                          "Usa .animation(…, value:) con lo guardado, en la lista"))
        # A day of another year says which: «Mié 20 oct», next, was 2027 and «Mar 20 oct», paid, 2026.
        said = " ".join(codes[n - 1:n + 2])
        if re.search(r"\.day\(", code) and re.search(r"\.month\(\.(?:abbreviated|wide)", code) \
                and not re.search(r"\.year\(|\.sayingYear\(|FormatStyle\.dateTime.*\.sayingYear", said):
            found.append(("date-without-year",
                          "una fecha que puede ser de otro año se escribe con .sayingYear(of:); si nunca lo es, dilo"))
        # Every currency menu lists its options with `CurrencyOptions` (flag and name), the
        # same in every screen; before, one said «MXN», another «Pesos (MXN)», another «pesos».
        if re.search(r"(?:Ticket)?(?:Menu)?Picker\(\s*\"Moneda", raw) \
                and not any("CurrencyOptions" in line for line in lines[n - 1:n + 4]):
            found.append(("currency-option",
                          "un selector de moneda sin CurrencyOptions: cada moneda se muestra igual "
                          "en toda la app (bandera y nombre)"))
        # The owner's choices of 2026-11-16 (D1-A, D3-A, D6-A, D8-A), so they stay made.
        if not drawing and path.name != "AmountInputField.swift" \
                and re.search(r"(?<![\w.])TextField\(", code) \
                and not any("ticketField" in c for c in codes[n - 1:n + 12]) \
                and not any("field(" in c for c in codes[max(0, n - 4):n - 1]):
            found.append(("ticket-field",
                          "campo de texto sin .ticketField(): todos llevan la letra y el espaciado del "
                          "ticket (o usa TicketTextField)"))
        # «Cerrar» too (2026-12-09): in «Corte del mes» it went bold beside «Guardar» and both
        # weighed the same.
        if re.search(r'Button\(\s*"(Cancelar|Cerrar)"', raw) \
                and any("footnoteStrong" in c for c in codes[n - 1:n + 4]):
            found.append(("cancel-weight",
                          "«Cancelar» o «Cerrar» en negritas: va con letra normal; lo fuerte es solo lo que guarda"))
        if "\\u{00A0}·" in raw:
            found.append(("dotted-line",
                          "«·» armado a mano entre datos de un renglón: usa DottedLine, que no deja un "
                          "punto colgando al partir la línea"))
        if "LinkActionLabel(" in code and any("ticketOutline" in c for c in codes[n - 1:n + 4]):
            found.append(("link-outline",
                          "enlace de agregar con recuadro punteado: dentro de una lista va solo, sin recuadro"))
        if not drawing and path.name != "RowChevron.swift" \
                and re.search(r'Image\(\s*systemName:[^)]*"chevron\.(right|up|down)"', raw):
            found.append(("row-chevron",
                          "flecha de renglón a mano: usa RowChevron() (chica y gris tenue); la de una "
                          "frase («Ver más ⌄») lleva ds-allow"))
        # A name in capitals is `.rowName()`: the same weight, tracking and case everywhere.
        if re.search(r"\.tracking\(\s*Theme\.Tracking\.name\s*\)", code) \
                and any(".textCase(.uppercase)" in c for c in codes[max(0, n - 3):n + 2]):
            found.append(("row-name",
                          "nombre en mayúsculas a mano: usa .rowName()"))
        if not drawing:
            found += copy_problems_raw(raw)
        # «Cancelar» in a question: both buttons say what they do («Conservar…», CT-4). Only an
        # alert that asks to type something (a password, a sentence) keeps «Cancelar».
        if not drawing and CANCEL_ROLE_RE.search(strip_comment(raw)) \
                and not any(FIELD_RE.search(c) for c in codes[max(0, n - 8):n - 1]):
            found.append(("cancel-in-question",
                          "«Cancelar» en una pregunta: el botón dice qué hace («Conservar el corte», "
                          "«Ahora no»); solo una alerta que pide escribir algo lleva «Cancelar»"))
        # Capitals are for small labels only, never on a button or a sentence (owner, X2-A).
        if not drawing and ".textCase(.uppercase)" in code and in_button_label(codes, n - 1):
            found.append(("caps-on-button",
                          "mayúsculas en un botón: las mayúsculas del ticket son solo para etiquetas "
                          "chicas; el botón va como se escribe"))
        # A touch area under 44 pt (CT-7): a frame right before a `contentShape` with a size token
        # under `Theme.Size.tapTarget`.
        if not drawing and ".contentShape(" in code:
            small = small_touch(codes, n - 1, scaled_bases(codes))
            if small:
                found.append(("tap-target-small",
                              f"área de toque de {small[1]:g} pt (`{small[0]}`): todo lo que se toca mide "
                              "44 (Theme.Size.tapTarget); lo chico se dibuja chico dentro de 44"))
        # What sits under something that changes height travels in one piece (owner, 2026-12-23):
        # without it the texts jumped to their final place and the bars came after, over them.
        unfolds = re.search(r"\.transition\(\.(uncover|unfold)\)", code)
        row = re.search(r"struct (HomeLedger|TicketRow)\b", code)
        page = re.search(r"var body: some View", code) and path.name == "MonthCarousel.swift" \
            and any("foot" in c for c in codes[n - 1:n + 5])
        near = codes[max(0, n - 4):n] if unfolds else codes[n - 1:n + 110] if row else codes[n - 1:n + 5]
        if (unfolds or row or page) and not any("movesAsOne()" in c for c in near):
            found.append(("moves-apart",
                          "lo que está debajo de algo que se abre o cambia de alto viaja junto: "
                          "le falta .movesAsOne()"))
        if ".contentTransition(.opacity)" in code:
            found.append(("words-fade", "un texto que cambia, cambia de una vez: "
                          ".contentTransition(.identity)"))
        if not found:
            continue
        rel = path.relative_to(ROOT)
        if allow:
            reason = allow.group(1).strip()
            if not reason:
                problems.append((rel, n, "ds-allow-sin-motivo",
                                 "`// ds-allow:` necesita un motivo", raw.strip()))
            else:
                allows.append((rel, n, reason, [f[0] for f in found]))
            continue
        for rule_id, message in found:
            problems.append((rel, n, rule_id, message, raw.strip()))
    return problems, allows


NEW_IOS_RE = re.compile(r"#(?:un)?available\s*\(\s*iOS\s+(\d+)")
CI_IOS = 26  # the newest iOS the CI's Xcode knows


def lint_new_ios():
    """What only exists in an iOS newer than the CI's Xcode, outside `#if compiler(…)`: it builds
    here and breaks every CI job (2026-12-24)."""
    problems = []
    folders = ["Centavo", "CentavoWidgets", "CentavoTests", "CentavoUITests", "Packages/CentavoCore/Sources"]
    for f in sorted(f for d in folders for f in (ROOT / d).rglob("*.swift")):
        guards = []
        for n, raw in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
            line = raw.strip()
            if line.startswith("#if"):
                guards.append("compiler(" in line)
            elif line.startswith("#endif") and guards:
                guards.pop()
            elif not line.startswith("//"):
                found = NEW_IOS_RE.search(line)
                if found and int(found.group(1)) > CI_IOS and not any(guards):
                    problems.append((f.relative_to(ROOT), n, "ios-nuevo-sin-guarda",
                                     "la CI no conoce este iOS: va dentro de `#if compiler(>=…)`", line))
    return problems


def main(argv):
    quiet = "--quiet" in argv
    summary = "--summary" in argv
    files = [Path(a).resolve() for a in argv if not a.startswith("--")]
    explicit = bool(files)
    if not files:
        files = sorted(f for d in UI_DIRS for f in d.rglob("*.swift"))
    files = [f for f in files if not any(d in f.parents for d in TOKEN_DIRS)]

    problems, allows = [], []
    for f in files:
        p, a = lint_file(f)
        problems += p
        allows += a
    if not explicit:
        problems += lint_theme()
        problems += lint_new_ios()
        # CentavoCore writes some of the buttons' words (`UnlockMethod.button`): the copy rules.
        for f in sorted(CORE_SOURCES.rglob("*.swift")):
            for n, raw in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
                if raw.strip().startswith("//"):
                    continue
                # CentavoCore knows real shops to recognize them in a payment: not examples.
                for rule_id, message in copy_problems_raw(raw, brands=False):
                    problems.append((f.relative_to(ROOT), n, rule_id, message, raw.strip()))

    if summary:
        from collections import Counter
        for (rel, rule_id), count in sorted(Counter((p[0], p[2]) for p in problems).items()):
            print(f"{count:4d}  {rule_id:22s} {rel}")
    else:
        for rel, n, rule_id, message, line in problems:
            print(f"{rel}:{n}: [{rule_id}] {message}\n    {line}")
    if allows and not quiet:
        print(f"\nExcepciones `// ds-allow` ({len(allows)}):")
        for rel, n, reason, rules in allows:
            print(f"  {rel}:{n} [{', '.join(rules)}] {reason}")
    print(f"\nlint-design: {len(files)} archivos, {len(problems)} problemas, "
          f"{len(allows)} excepciones ds-allow, "
          f"excluidos: Centavo/Theme/ (definición de tokens); "
          f"solo reglas de color en {', '.join(sorted(p.name for p in DRAWINGS))} (dibujos de Atajos).")
    if problems:
        print("lint-design: FALLA. Usa los tokens y componentes de docs/DESIGN_SYSTEM.md.")
        return 1
    print("lint-design: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
