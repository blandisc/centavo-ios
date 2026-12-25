# Sistema de diseño «Noche ticket»

**Lectura obligatoria antes de tocar cualquier pantalla.** Si sigues este documento al pie de la letra, tu pantalla se verá como el resto de la app y pasará el lint. Si algo que necesitas no está aquí, **no inventes un valor**: agrega el token o el componente (con comentario) en el mismo PR y anótalo en este documento.

- Código fuente: `Centavo/Theme/` (tokens) y `Centavo/Components/` (piezas reutilizables).
- Catálogo visual: `Centavo/Components/DesignSystemCatalog.swift` (ábrelo en el lienzo de Xcode, `#Preview`).
- Barandal automático: `Tools/lint-design.sh` (corre en `Tools/verify.sh` y en la CI). **Falla** si escribes un número, un tamaño de letra o un color sueltos.
- Decisiones de diseño: [DECISIONS.md](DECISIONS.md). Estilo aprobado por el dueño: no se cambia sin preguntar.

---

## 1. Principios (HIG de Apple + identidad)

1. **Estructura nativa, ropa propia.** `NavigationStack`, `Form`, `List`, `Section`, `Toggle`, `Picker`, `Menu`, `.sheet`, `.toolbar`, `swipeActions`. En iOS 26 eso es Liquid Glass sin código extra. Nunca dibujes barras, pestañas o botones de sistema a mano.
2. **Lo que se viste usa tokens.** Fondo, colores, tipografía, espacios, radios, trazos, opacidades y animaciones salen de `Theme` y `TicketStyle`.
3. **Modo oscuro forzado.** La app ya lo fuerza en `CentavoApp`; no uses `.preferredColorScheme` ni colores del sistema (`.primary`, `.red`, `Color.gray`…).
4. **Dynamic Type siempre.** Todo texto escala (los roles de `TicketStyle` ya lo hacen). Lo que mide junto al texto (íconos, columnas, alturas de barra) va con `@ScaledMetric`. Con letra de accesibilidad, las filas se apilan; el texto se envuelve, no se encoge.
5. **Toque mínimo de 44 pt** (`Theme.Size.tapTarget`) en todo lo que se toca, también en los widgets. Lo que se ve chico se dibuja chico dentro de 44 (el «+» del widget: círculo de 36 o 26, toque de 44). Si unas filas se dibujan pegadas y más chicas que 44 (las de 29 pt de «En qué se va», X4-B), el toque es de la lista: la primera y la última se extienden hacia afuera hasta 44 y un toque entre filas va a la más cercana; una fila nunca le quita el toque a otra. El espacio va **dentro** del botón: un `.frame` por fuera de un `Button` le da lugar, pero el dedo solo responde sobre su etiqueta. Un botón de solo texto o de solo símbolo usa `.buttonStyle(.tapTarget)` (regla del 2026-11-11; el lint la revisa). Un `.frame` dentro de la etiqueta de un botón `.plain` tampoco basta: sin `contentShape` solo responde el texto (17 pt en «Después», cuarta ronda de QA, 2026-11-19); usa `.tapTarget`, que pone las dos cosas.
6. **Copy en es-MX**, sin suponer género. **Un botón dice qué hace, con su objeto** (X1-B, 2026-11-20): nunca «Aceptar», «OK», «Omitir», ni «Siguiente» o «Continuar» solos («Ver el siguiente paso», «Ir al comercio», «Siguiente cuenta», «Ahora no», «Entendido, cerrar»). **En una pregunta, los dos botones dicen qué hacen**: «Conservar…» o «Ahora no», no «Cancelar» (CT-4); solo una alerta que pide escribir algo (una contraseña, una frase) lleva «Cancelar». Identificadores de accesibilidad en español (`"hoja-guardar"`).
7. **Minimalismo.** Antes de agregar una pantalla, pregunta si cabe en una que ya existe.
8. **Mayúsculas solo en etiquetas chicas** (X2-A, 2026-11-20): encabezados, llaves, nombres de fila, el título de la barra. Nunca en un botón ni en una frase: el botón va como se escribe.
9. **Un ícono, una idea** (CT-5): un símbolo nombra una sola acción en toda la app. «Exportar» ↑ (`square.and.arrow.up`), «Importar» (`tray.and.arrow.down`), «Guardar una copia» (`externaldrive`), «Agregar» +, «Hacer corte» (`checklist`). `repeat` es «Cobros», lo que se repite; «lo anota Al día en su día» es `calendar.badge.clock`. Antes de usar un símbolo, búscalo: si ya dice otra cosa, elige otro.

---

## 2. Tokens

Todos los valores son puntos al tamaño de letra predeterminado.

### Color (`Theme`, en `Theme/Theme.swift`)

| Token | Uso |
|---|---|
| `Theme.background` | Papel: fondo de toda pantalla y hoja |
| `Theme.surface` | Filas de `Form` (`.listRowBackground(Theme.surface)`), campos, paneles |
| `Theme.raised` | Un paso arriba de `surface` (días por venir en el boleto) |
| `Theme.ink` | Texto principal |
| `Theme.muted` | Texto secundario (6.5:1) |
| `Theme.faint` | Texto más callado: pistas, *placeholders* (5.2:1) |
| `Theme.brass` | El único acento, y solo para tres cosas: lo que se toca, lo que está elegido y la cifra principal (más los dígitos del folio y las marcas). Lo que solo informa va en `ink`/`muted`; lo que avisa, con `WarningText` (regla del 2026-11-11). Tres excepciones aprobadas: el encabezado de cada día de la lista, los puntos «·» entre partes de un renglón y el monto de una devolución |
| `Theme.brassMid` / `Theme.brassLow` | Latón atenuado para gráficas (nunca texto) |
| `Theme.onBrass` | Texto sobre latón |
| `Theme.hairline` | Perforación y bordes finos |
| `Theme.outline` | Borde punteado del ticket en blanco (3:1, solo líneas) |
| `Theme.dimmed` | Algo presente pero no actual (un paso que aún no llega) |
| `Theme.danger` | Solo borrar |
| `Theme.good` | «Vas bien» |
| `Theme.categories[i]`, `Theme.categoryColorNames[i]` | La paleta de 8 colores fijos de categorías y formas de pago (`CatalogColors`, `ColorTags`); nunca se elige por lugar |
| `Theme.categoryRest` | «Otras» y lo que no tiene categoría |
| `Theme.Shortcuts.*` | **Solo** para los dibujos de la app Atajos en la guía |

### Tipografía (`TicketStyle`, en `Theme/TicketFont.swift`)

Se usa así: `.font(.ticket(.body))`. Nunca `.ticket(15, …)` ni `.font(.system(size:))`.

| Rol | Tamaño / peso | Crece con | Interletrado sugerido | Para |
|---|---|---|---|---|
| `.hero` | 54 medium | largeTitle | `Tracking.hero` | La cifra principal de la pantalla de inicio |
| `.amountInput` | 44 medium | largeTitle | `Tracking.amount` | Monto que se escribe (`AmountInputField`) |
| `.display` | 32 semibold | largeTitle | — | Cifra que encabeza una hoja |
| `.pageTitle` | 28 semibold | title | — | Título de página sin barra (bienvenida) |
| `.heading` | 22 medium | title2 | — | Título de un mensaje |
| `.figure` | 22 regular | title2 | `Tracking.figure` | Cifra dentro de una tarjeta |
| `.subheading` | 20 semibold | title3 | — | Título de un paso |
| `.field` | 17 regular | body | `Tracking.detail` | Texto que se escribe (`TicketTextField`) |
| `.headline` | 17 medium | headline | — | Cifra de una fila junto a su nombre |
| `.body` | 15 regular | body | — | Texto y filas normales |
| `.bodyMedium` | 15 medium | body | `Tracking.name` si va en mayúsculas | Nombre de una fila (comercio) |
| `.bodyStrong` | 15 semibold | body | — | Línea fuerte, botón destructivo |
| `.callout` | 14 regular | callout | — | Párrafo que explica |
| `.button` | 14 semibold | body | — | Título de botón cápsula («Guardar») |
| `.footnote` | 13 regular | footnote | — | Líneas secundarias, botones de barra |
| `.footnoteStrong` | 13 semibold | footnote | `Tracking.title` en el título de barra | Títulos de barra y botones (como se escriben, sin mayúsculas) |
| `.detail` | 12 regular | footnote | — | Notas bajo un campo, resúmenes |
| `.label` | 12 semibold | footnote | `Tracking.label` | Etiquetas y botones compactos |
| `.caption` | 12 regular | caption | `Tracking.caption` | Encabezados de sección (`ticketCaption()`) |
| `.captionStrong` | 12 semibold | caption | `Tracking.caption` | Encabezado de la cifra héroe |
| `.hint` | 12 regular | caption2 | `Tracking.detail` | Pistas (`HintText`), detalles de fila |
| `.micro` | 12 regular | caption2 | — | Ejes, letras de la semana, total del día |
| `.microStrong` | 12 semibold | caption2 | `Tracking.action` | Nombre del día en la lista |

Símbolos SF: `.font(Theme.Symbol.regular)` o `.font(Theme.Symbol.large)`.

### Ritmo (regla, 2026-11-05)

Una sola altura de renglón, una sola separación entre secciones y una sola curva, repetidas en toda la app:
- **Renglón:** en un formulario, todos los de una línea miden lo mismo, `tallRow` (52), lleven interruptor, menú, fecha o botón (`.evenRow()`; `TicketMenuPicker` y `DestructiveRowButton` ya lo traen). Fuera de un formulario, `tapTarget` (44), y `tallRow` si lleva dos líneas. Lo que no va en tarjeta (las categorías) empieza y termina en la orilla de las tarjetas.
- **Separación entre bloques de una página:** `Theme.Space.xl` (24), siempre la misma. En un formulario, entre tarjetas, `m` (16): el teclado deja poco lugar.
- **Curva:** 12 para todo lo que es tarjeta, campo, botón o ticket; 4 solo para barras y días; 28 para hojas.
- **Escala de espacios: 4 · 8 · 16 · 24 · 32 · 48 · 64** (X3-B, 2026-11-20; el 12 pasó a 16). No se agregan pasos intermedios; el lint falla con un espacio de 12 o con un paso de `Theme.Space` fuera de la escala.
- **Excepciones con nombre**, nunca números sueltos: si una pieza no cabe con la escala (como las tarjetas de «En qué se va»), se crea un token propio que diga por qué.

### Espaciado (`Theme.Space`)

| Token | pt | Uso típico |
|---|---:|---|
| `none` | 0 | Pegado |
| `xxxs` | 4 | Líneas de un mismo bloque |
| `xxs` | 4 | Etiqueta y valor; filas apiladas con letra grande |
| `xs` | 8 | Encabezado y su texto |
| `s` | 8 | Elementos de una fila (el hueco chico por omisión) |
| `sm` | 16 | Filas de una lista corta (12 hasta el 2026-11-20) |
| `m` | 16 | Ícono a texto; elementos de una tarjeta (12 hasta el 2026-11-20) |
| `ml` | 16 | Dentro de un ticket en blanco |
| `l` | 16 | Dentro de una tarjeta o fila seleccionable |
| `lx` | 16 | Alrededor del ticket de «Borrar» |
| `xl` | 24 | **La** separación entre bloques de una página |
| `xlx` | 24 | Dentro del ticket de lista vacía |
| `xxl` | 24 | Arriba y abajo de una página |
| `xxxl` | 32 | Arriba de una hoja sin barra |
| `screen` | 24 | **Margen izquierdo y derecho de toda pantalla** |
| `tileLine` / `tileItem` | 2 / 6 | **Excepción:** dentro de una tarjeta de «En qué se va», que es demasiado chica para la escala y perdería su monto |
| `outset` | −3 | Ajuste óptico (el «$» del héroe, un anillo por fuera) |

### Radios (`Theme.Radius`)

`bar`, `tile`, `chip` 4 (barras y días) · `ticket`, `control`, `panel`, `card` 12 (todo lo demás) · `sheet` 28 (la del sistema). Nunca tarjetas en forma de píldora.

### Tamaños (`Theme.Size`)

| Token | pt | Uso |
|---|---:|---|
| `tapTarget` | 44 | Altura mínima de todo lo que se toca |
| `capsuleLabel` / `wideCapsuleLabel` | 34 / 36 | Alto de la etiqueta dentro de un botón cápsula |
| `choiceTile` | 48 | Cuadro de elección en una cuadrícula |
| `tallRow` | 52 | Renglón de formulario; fila de dos líneas; tarjeta seleccionable |
| `categoryTile` | 58 | Botón de categoría |
| `iconColumn` / `iconColumnNarrow` / `iconColumnWide` | 28 / 22 / 32 | **Base de `@ScaledMetric`** para la columna del ícono |
| `rowTile`, `rowTileSymbol`, `categorySymbol`, `glyph`, `stepNumber` | 32, 15, 22, 14, 16 | **Base de `@ScaledMetric`** |
| `stepEmblem` | 44 | **Base de `@ScaledMetric`**: el emblema de latón de cada paso (bienvenida y guía del atajo), del alto de un renglón de título, con `Theme.Space.m` de hueco |
| `stepBadge` | 26 | **Base de `@ScaledMetric`**: el círculo latón con el número de cada acción sobre las capturas de la guía de iOS 27 (`GuideFrameSequence`) |
| `pageDot`, `pageDotCurrent`, `legendDot`, `dayTick`, `todayMarkWidth`, `mapPreview` | | Piezas de gráficas y de la lista |

Más tokens de gráficas por zona en `Theme/Tokens+Home.swift`, `Tokens+Editor.swift`, `Tokens+Sheets.swift`, `Tokens+Onboarding.swift`.

**Widgets** (`CentavoWidgets/`, también los revisa el lint): su caja la fija el sistema, así que tienen roles de letra propios, **nunca de menos de 12 pt** (CT-6, 2026-11-20; antes de 8 a 11: el piso de la app es 12 desde el 2026-10-29 y el lint lo vigila en `TicketStyle` y `WidgetTextStyle`) (`.font(.widget(.caption))`, `WidgetTextStyle`) y sus medidas en `Theme/Tokens+Widgets.swift`. Los colores salen de `Ink`, que usa los de `Theme` a todo color y el tono único del sistema cuando iOS tiñe el widget o lo pone en la pantalla bloqueada.

### Trazos, guiones, opacidad, interletrado, encogimiento y movimiento

| Grupo | Tokens |
|---|---|
| `Theme.Stroke` | `hairline` 1 · `mark` 1.2 · `emphasis` 1.5 · `strong` 2 |
| `Theme.Dash` | `perforation` [3,3] · `ticket` [5,4] · `dotted` [3,2] |
| `Theme.Opacity` | `hidden` 0 · `visible` 1 · `rule` 0.25 · `glow` 0.35 · `unselected` 0.4 · `paceBehind` 0.55 · `paceAhead` 0.8 · `onTileSecondary` 0.75. Solo marcas y rellenos; el texto usa `ink`/`muted`/`faint`. |
| `Theme.Tracking` | `none` 0 · `hero` −2 · `amount` −1.5 · `figure` −0.5 · `name` 0.4 · `detail` 0.6 · `compactLabel` 0.8 · `tag` 1 · `label` 1.2 · `action` 1.4 · `caption` 1.6 · `title` 2 |
| `Theme.MinimumScale` | `text` 0.75 (palabras) · `figure` 0.6 (una cifra en una línea). Último recurso: primero envuelve o apila. |
| `Theme.Motion` | `quick` (toque) · `select` (aro o tinte al elegir, 0.12 s) · `instantly { }` (sin animación: un filtro que cambia una lista) · `page` · `settle` · `restyle` · `countUp` · `toggle` · `Entrance.*` (el boleto del mes). Siempre con `accessibilityReduceMotion`: `Theme.Motion.animation(.quick, reduceMotion: reduceMotion)`. **Lo que está debajo de algo que se abre o cambia de alto viaja junto** (2026-12-23), textos, íconos y barras a la vez: `.movesAsOne()`; si lo que cambió se guarda (`@AppStorage`), se anima en la lista con `.animation(…, value:)`, porque `withAnimation` no lo alcanza y brinca (2026-12-25); y **un texto que cambia, cambia de una vez**, sin desvanecerse sobre el otro (los revisa el lint). Sin rebote: nada usa `.snappy`, `.bouncy` ni `bounce` mayor que 0. Dibujos y bucles: `MotionPolicy.isStill(reduceMotion:)` (también bajo consumo, observado en vivo, y pruebas); nada corre sin fin: unas vueltas y descansa. |

---

## 3. Componentes (`Centavo/Components/` y `Theme/Theme.swift`)

| Componente | Cuándo usarlo | Ejemplo |
|---|---|---|
| `.ticketForm()` | Todo `Form`/`List` de pantalla u hoja | `Form { … }.ticketForm()` |
| `.readsFold($fold)` | Pantalla que en el iPhone Duo abierto se parte en dos en el doblez (Hoy, la bienvenida, «Cómo funciona»); `nil` es una sola columna | `if let fold { dosColumnas(fold) } else { unaColumna }` |
| `.ticketBarTitle(_:)` | Título chico en mayúsculas de una hoja | `.ticketBarTitle("Nuevo gasto")` con `.navigationBarTitleDisplayMode(.inline)` |
| `Text(…).ticketCaption(strong:)` | Encabezado de `Section` y de cada bloque de la pantalla principal («En qué se va», «Cada día del mes»); `strong: true` solo sobre la cifra grande | `header: { Text("Formas de pago").ticketCaption() }` |
| `Text(…).ticketKey(_:)` | Llave chica sobre una cifra dentro de un ticket («Llevas», «Nota») | `Text("Por venir").ticketKey()` |
| `.saveBar(_:enabled:action:)` | «Guardar» de toda hoja que guarda (abajo, con resumen) | `.saveBar("$89 en Oxxo", enabled: ok, action: save)`. También deja fija la barra de arriba, del color de la hoja: nada pasa por debajo ni queda cortado. Una hoja de «Cobros» sin «Guardar» usa `.staysUnderItsBar()`: el título y la salida siempre a la vista |
| `.bottomBar(fades:isShown:) { … }` | **La única** barra de abajo con botones de la app; `.saveBar` la usa. Mide lo que su botón más 8 de aire y baja hasta dejar libre la línea de inicio | `.bottomBar { answers.cardMargins() }` |
| `.ticketProminent(_:)` | **El único** estilo de botón prominente (Liquid Glass en iOS 26) | `Button { … } label: { PrimaryButtonLabel("Listo") }.ticketProminent()` |
| `PrimaryButtonLabel` | Etiqueta de la acción principal a todo lo ancho | `PrimaryButtonLabel("Configurar ahora", systemImage: "wallet.pass")` |
| `SecondaryButton` | La alternativa callada («Después») | `SecondaryButton("Después") { … }` |
| `.buttonStyle(.tapTarget)` | Botón callado de una palabra o un símbolo («Listo», «Quitar», «Sin cambio», ✕): 44 pt de toque aunque se vea chico | `Button("Listo", action: done).buttonStyle(.tapTarget)` |
| `Signature` | La firma de una barra de navegación («al día.», «mi dinero.»); deja de crecer donde dejan de crecer los botones de la barra | `Signature("al día", spoken: "Al día")` |
| `TicketMenuPicker` | **Todo** selector de menú dentro de un formulario: el valor va en la letra del ticket y en latón, y todo el renglón abre el menú. Nunca `Picker` con `.pickerStyle(.menu)` (el lint lo revisa). Fechas y segmentados siguen siendo del sistema | `TicketMenuPicker("Motivo", selection: $reason, value: reason.title) { ForEach(UncountedReason.allCases) { Text($0.title).tag($0) } }` |
| `.keyboardBar { … }` | **La única** barra sobre el teclado: a todo lo ancho, con fondo, pegada al teclado, con «Ocultar teclado» a la derecha. Nunca `ToolbarItemGroup(placement: .keyboard)` (el lint lo revisa). `tracksKeyboard(_:)` avisa para apartar otra barra de abajo | `.keyboardBar { Button("Sin cambio") { keep() }; Button("Siguiente") { next() } }` |
| `WarningText` | Lo que avisa: triángulo en latón delante y texto en `ink`. `WarningText.inline(_:)` dentro de un renglón | `WarningText("Falta el tipo de cambio de EUR.")` |
| `TicketHead` | La cabecera del ticket sobre su perforación: el día y el folio con dígitos en latón; con letra de accesibilidad, en una línea si cabe o en dos (día y folio), y deja de crecer en `accessibility2`. La usan «Hoy» y «Mi dinero» | `TicketHead(title: TicketHead.day(now), number: 42, spoken: "42 pagos este mes", titleIdentifier: "fecha-ticket", folioIdentifier: "folio")` |
| `LinkActionLabel` | Acción callada en latón dentro de una pantalla («Ajustar presupuesto», «Agregar cobro», «Deshacer») | `Button(action: a) { LinkActionLabel("Agregar", systemImage: "plus") }.buttonStyle(.plain)` |
| `DestructiveRowButton` | **La única** forma de borrar o quitar dentro de una hoja; luego se confirma | `DestructiveRowButton("Borrar gasto", identifier: "borrar-gasto") { … }` |
| `ReportButton` | «Algo no se anotó bien»: abre el correo ya escrito y, sin correo, dice a dónde escribir | `ReportButton(identifier: "ajustes-reportar") { … }` |
| `TicketChip` | Toda sugerencia de un toque (comercios, fijos, ejemplos de búsqueda); `selected` la llena de latón | `TicketChip("Renta", systemImage: "plus") { … }` |
| `CategoryTile` | Categoría o forma de pago como mosaico (hoja de gasto y «Pagos y categorías») | `CategoryTile(name: "Comida", icon: "fork.knife", color: colors.category("Comida"))` |
| `ExpenseRowLayout` + `CategoryIconTile` + `ExpenseMetaText` | **La** fila de un gasto, en cualquier lista. El segundo renglón usa todo el ancho, así todos miden lo mismo; si el importe lleva algo debajo («Por verificar»), `amountHasNote: true` | `ExpenseRowLayout(name: n, tile: CategoryIconTile(icon: i, color: c)) { ExpenseMetaText("Comida · BBVA") } amount: { … }` |
| `ChargeRow` | **El** renglón de un cobro (se anote solo o espere el pago), en el día abierto del calendario y en «Cobros que vienen» | `ChargeRow(item: item, currency: currency) { open(SubscriptionRoute(item)) }` |
| `RepeatTimeline` | Los próximos cobros de algo que se repite: línea continua y puntos llenos si se anota solo, punteada y huecos si espera el pago; con letra de accesibilidad, en columna | `RepeatTimeline(start: date, next: dates, how: .payment, icon: "dumbbell", color: tint)` |
| `HowNotedSection` | **La** pregunta «¿Cómo se anota?», en la hoja del gasto y en la de un cobro nuevo | `HowNotedSection(…)` |
| `IconAndColorSections` | Color y símbolo de lo que lleva nombre propio (categoría, tarjeta, cobro) | `IconAndColorSections(icons: icons, icon: $icon, color: $color)` |
| `ColorRow`, `ColorMenu` | Elegir el color de una categoría o forma de pago (hoja o menú de un mosaico) | `ColorRow(selection: $color)` |
| `AmountInputField` | Escribir un monto (teclado decimal, miles automáticos) | `AmountInputField("Monto", text: $t, prompt: "0.00", identifier: "monto")` |
| `TicketTextField` | Escribir texto de una línea | `TicketTextField("Comercio", text: $n, prompt: "Oxxo, Uber…")` |
| `SectionLabel` | Etiqueta en mayúsculas dentro de una fila (toggle, stepper); `.detail` con interletrado `label` | `Toggle(isOn: $x) { SectionLabel("Es una devolución") }` |
| `HintText` | **Todo** pie de sección y pista bajo un campo (también con símbolos: `HintText(Text("\\(Image(…)) …"))`) | `footer: { HintText("Puedes cambiarlo después.") }` |
| `NoteText` | Nota dentro del contenido que explica (`muted`) o avisa (`color: Theme.danger`); nunca como pie de sección | `NoteText("Ya existe.", color: Theme.danger)` |
| `IconRow` | Fila de formulario con ícono (columna escalable) | `IconRow("BBVA", systemImage: "creditcard")` |
| `AdaptiveStack` | Fila que con letra de accesibilidad se vuelve columna | `AdaptiveStack { a; b }` |
| `TicketOutline` / `.ticketOutline(_:)` | Ticket en blanco punteado (estado vacío, aviso) | `.ticketOutline(.emphasis)` |
| `.ticketPanel()` | Panel callado (`surface`, radio `panel`) | nota, vista previa |
| `.heroFigure()` | La cifra grande (lo que puedes gastar, lo que tienes): tamaño, el aire del «$» hacia atrás, recorte y encogido. El color lo pone quien la usa | `Text(left).heroFigure().foregroundStyle(Theme.brass)` |
| `.rowName()` | Un nombre como lo imprime el ticket: peso medio, su espaciado y mayúsculas | `Text(account.name).rowName().foregroundStyle(Theme.ink)` |
| `CurrencyMenuLabel` | La moneda como menú: «MXN ⌄» (bienvenida, hoja del gasto) | `Menu { … } label: { CurrencyMenuLabel(code: code) }` |
| `.problemAlert(problem:)` + `SaveProblem` | **El único** aviso de que algo no se guardó: el título dice qué («No se guardó el corte»), abajo «Nada cambió. Intenta otra vez.», y los botones «Intentar otra vez» (corre `retry`, que rehace todo el cambio: el `rollback` lo deshizo) y «Ahora no». `retry: nil` solo si reintentar no sirve (un archivo rechazado): entonces un solo «Entendido, cerrar». `retry` es obligatorio: quien avisa decide (CT-3, 2026-11-20) | `saveProblem = SaveProblem(title: "No se guardó el gasto", retry: save)` |
| `RowChevron` | **La única** flecha de renglón: chica y gris tenue. `.opens` (›), `.discloses(Bool)` (› que gira a ⌄), `.folds(Bool)` (⌄ que gira a ⌃) | `RowChevron(.discloses(showsDetails))` |
| `.ticketField(_:)` | Lo que hace a un campo del ticket: letra `.field` (o la que se pida), espaciado, tinta y la línea del renglón desde su borde | `TextField("Tasa", text: $rate, prompt: …).ticketField()` |
| `.plainRowInsets()` | Un renglón de formulario sin tarjeta detrás: su texto empieza donde los rótulos. Al borde, la esquina redonda de la sección le corta la primera letra | título del respaldo, monto del presupuesto |
| `.selectableCard(selected:)` | Opción como tarjeta con borde latón al elegirla | modos del presupuesto |
| `StepEmblem` | Emblema de latón decorativo que acompaña al título; oculto con letra de accesibilidad | Se usa dentro de `StepHeader`, no sola |
| `StepHeader` | Encabezado reutilizable de cada paso: «Paso X de N» + emblema junto al título | `StepHeader(step: 3, of: 8, title: "Conecta el importe", systemImage: "wallet.pass")` |
| `CloseItem` | La salida de toda hoja que guarda algo: «✕» arriba a la izquierda; VoiceOver dice «Cancelar» | `.toolbar { CloseItem { dismiss() } }` |
| `CaptionHeader` | Rótulo de una sección con su dato o su acción a la derecha | ver `CatalogSettingsView` |
| `SecondaryButtonLabel` | La segunda acción, callada, junto a un `PrimaryButtonLabel` | ver `StoreErrorView` |
| `MonthStage` · `StageFigure` · `SampleRow` · `.walletNotice` | Enseñar algo con las piezas de «Hoy»: rótulo, cifra, boleto y un pago de ejemplo que llega (bienvenida y «Cómo funciona»). Los ejemplos, sin marcas registradas | `MonthStage(caption: …, days: …, outlined: 12) { … }` |
| `StepDots` | Avance de pasos por puntitos en la barra inferior; decorativo (la etiqueta «Paso X de N» lleva el progreso) | `StepDots(current: 2, of: 5)` |
| `.choiceTile(selected:)` | Cuadro chico de elección (categoría, símbolo) | cuadrícula de íconos |
| `Perforation()` | Toda línea divisoria dentro de un ticket (renglones, la resta del presupuesto); nunca `Divider()` ahí | `.overlay(alignment: .top) { Perforation() }` |
| `.confirmsDelete(of:…)` | Preguntar antes de borrar un gasto | lista y hoja de gasto |
| `.confirmsRemoval(of:question:onConfirm:)` + `TicketQuestion` | **La única** forma de preguntar antes de borrar, quitar, archivar o dejar de repetir cualquier cosa: la misma hoja de abajo, con «Conservar». Nunca `confirmationDialog` ni `alert` para eso | `.confirmsRemoval(of: $removing, question: { TicketQuestion(title: "¿Quitar esta cuenta?", name: $0.name, verb: "Quitar") }) { remove($0) }` |
| `.confirmsDiscard(hasChanges:isAsking:discard:)` | Toda hoja con algo escrito: «Cancelar» o deslizar preguntan «¿Descartar cambios?». Sustituye a `interactiveDismissDisabled` | `.confirmsDiscard(hasChanges: hasChanges, isAsking: $asking) { dismiss() }` |
| `.breathes(_:times:seconds:low:begins:after:)` | Una marca que respira unas veces al aparecer y descansa a opacidad completa (la celda de hoy); con `begins`, solo cuando su vista ya entró; quieta con `MotionPolicy`, aun si cambia a mitad | `.breathes(isToday, times: Theme.Motion.todayBreaths, seconds: Theme.Motion.todayBreathSeconds, low: Theme.Opacity.tileBreath)` |
| `.ticketPreview()` | Envoltura de todo `#Preview` | `#Preview { MiVista().ticketPreview() }` |

---

## 4. Receta: pantalla (hoja) nueva

Copia esto y cambia el contenido. Compila tal cual (está en `DesignSystemCatalog.swift` como `RecipeSheet`).

```swift
import SwiftUI

/// Una hoja nueva: Form nativo vestido de ticket, título chico, «Guardar» abajo.
struct RecipeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var amount = ""
    @State private var name = ""
    @State private var repeats = false

    private var canSave: Bool { !amount.isEmpty && !name.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountInputField("Monto", text: $amount, prompt: "0.00", identifier: "receta-monto")
                    TicketTextField("Nombre", text: $name, prompt: "Renta, gimnasio…",
                                    identifier: "receta-nombre")
                    Toggle(isOn: $repeats) { SectionLabel("Se repite") }
                        .tint(Theme.brass)
                } header: {
                    Text("Gasto").ticketCaption()
                } footer: {
                    HintText("Puedes cambiarlo después en «Más».")
                }
                .listRowBackground(Theme.surface)
                Section {
                    IconRow("Efectivo", systemImage: "banknote")
                } header: {
                    Text("Cómo pagas").ticketCaption()
                }
                .listRowBackground(Theme.surface)
            }
            .ticketForm()
            .navigationBarTitleDisplayMode(.inline)
            .ticketBarTitle("Nuevo cobro")
            .toolbar {
                CloseItem { dismiss() }
            }
            .saveBar(canSave ? "\(name) · \(amount)" : "Falta el monto", enabled: canSave) { dismiss() }
        }
    }
}

#Preview { RecipeSheet().ticketPreview() }
```

Para una pantalla que no es formulario (p. ej. una página de bienvenida): `ScrollView { VStack(alignment: .leading, spacing: Theme.Space.xl) { … } .padding(.horizontal, Theme.Space.screen).padding(.vertical, Theme.Space.xxl) }` con `.background(Theme.background)`, título en `.ticket(.pageTitle)` + `.accessibilityAddTraits(.isHeader)` y la acción principal con `PrimaryButtonLabel` + `.ticketProminent()`.

---

## 5. Nunca hagas esto (el lint lo detecta)

| ✗ Nunca | ✓ En su lugar |
|---|---|
| Un interruptor encendido que necesita un permiso del iPhone y no lo tiene (negado, o nunca preguntado en este iPhone) | Un interruptor encendido siempre funciona; si le falta un permiso, lo pide o se ve apagado (`PaymentPlace.works`, `PaymentPlaceTests`) |
| `.safeAreaBar(edge: .bottom)` o `.safeAreaInset(edge: .bottom)` con botones propios (cada copia medía distinto) | `.saveBar(…)` o `.bottomBar { … }` |
| `.padding(16)`, `spacing: 12`, `.frame(minHeight: 44)` | `Theme.Space.l`, `Theme.Space.m`, `Theme.Size.tapTarget` |
| Un campo de `Components/` sin `.anchorsRowSeparator()` (la línea del renglón empieza en el siguiente texto y se ve cortada) | Todo campo de componente lleva `.anchorsRowSeparator()` |
| Un selector de moneda con sus propias opciones («MXN», «Pesos (MXN)», «pesos») | `CurrencyOptions(codes:)` en el menú y `CurrencyPreference.flagged(_:)` en su renglón: «🇲🇽  Peso mexicano» en toda la app |
| `.buttonStyle(.glass)` dentro de una pantalla | `.ticketGlass()`, solo para lo que flota junto a las barras del sistema (el «+» junto a las pestañas) |
| `.font(.ticket(.hero))` con su aire y recorte copiados | `.heroFigure()` y el color de quien la usa: la cifra grande se dibuja de una sola forma |
| `RoundedRectangle(…).strokeBorder(…, dash: Theme.Dash.ticket)` | `.ticketOutline()` |
| `.background(Theme.surface, in: RoundedRectangle(…))` | `.ticketPanel()`, o `.selectableCard(selected:)` si se elige |
| `.font(.ticket(.bodyMedium)).tracking(Theme.Tracking.name).textCase(.uppercase)` | `.rowName()`: un nombre de comercio, cuenta o ingreso |
| `.alert(…, isPresented: Binding(get: { … != nil } …))` para un error | `.problemAlert(problem: $problem)` con `SaveProblem(title: "No se guardó el corte", retry: save)`: el título dice qué; abajo, «Nada cambió. Intenta otra vez.» y el botón para reintentar ahí mismo |
| `Button("Aceptar")`, `"OK"`, `"Omitir"`, `"Siguiente"` o `"Continuar"` solos | El verbo con su objeto: «Entendido, cerrar», «Ahora no», «Ver el siguiente paso», «Ir al comercio», «Siguiente cuenta» |
| `Button("Cancelar", role: .cancel)` en una pregunta | Lo que hace: «Conservar lo de este iPhone», «Conservar el otro corte», «Seguir con el aviso», «Ahora no». En Siri, `denyLabel: "Conservarlo"` |
| `.textCase(.uppercase)` en un botón o una frase | El texto como se escribe; las mayúsculas, solo en etiquetas chicas |
| Un espacio de 12 (`Theme.Space` con 12, o un paso fuera de 4·8·16·24·32·48·64) | `Theme.Space.s` (8) o `Theme.Space.m` (16) |
| Un `.frame` de menos de 44 antes de `.contentShape` (área de toque chica) | El dibujo chico dentro de un `.frame` de `Theme.Size.tapTarget` |
| Un rol de letra de menos de 12 pt (app o widget) | 12 es el piso: `TicketStyle.detail`/`.micro`, `WidgetTextStyle.smallest` |
| «Cancelar» escrito arriba en una hoja | `CloseItem`: una «✕» del mismo tamaño en todas; solo lo que guarda va con letra y en negritas |
| `LinkActionLabel` con `.ticketOutline()` | El enlace de agregar va solo dentro de una lista; el botón lleno, solo en una pantalla vacía; el cuadrito punteado, solo en una cuadrícula |
| `Image(systemName: "chevron.right")` al final de un renglón | `RowChevron()`, `RowChevron(.discloses(abierto))` o `RowChevron(.folds(abierto))`: chica y gris tenue. La de una frase («Ver 6 más ⌄») va con su frase y `// ds-allow` |
| `TextField` sin `.ticketField()` | `.ticketField()` (o `TicketTextField`): la letra, el espaciado y la tinta del ticket |
| `.cornerRadius(8)`, `RoundedRectangle(cornerRadius: 8)` | `RoundedRectangle(cornerRadius: Theme.Radius.control)` |
| `.font(.system(size: 15))`, `.font(.ticket(15))`, `.font(.body)` en texto | `.font(.ticket(.body))` |
| `Color(red:…)`, `Color(hex:)`, `.foregroundStyle(.secondary)`, `Color.gray`, `.red` | `Theme.muted`, `Theme.danger`… |
| `.buttonStyle(.borderedProminent)` | `.ticketProminent()` |
| `.buttonStyle(.bordered)` (botón gris del sistema) | `TicketChip` o `SecondaryButton` |
| `.opacity(0.4)`, `.tracking(1.2)`, `lineWidth: 1.5`, `dash: [5, 4]` | `Theme.Opacity.unselected`, `Theme.Tracking.label`, `Theme.Stroke.emphasis`, `Theme.Dash.ticket` |
| `.minimumScaleFactor(0.5)` | Envolver/apilar; si no hay otra, `Theme.MinimumScale.text` |
| `withAnimation(.spring(duration: 0.4))` | `withAnimation(Theme.Motion.animation(.restyle, reduceMotion: reduceMotion))` |
| `@ScaledMetric var w: CGFloat = 28` | `@ScaledMetric(relativeTo: .body) private var w = Theme.Size.iconColumn` |
| `.frame(width: 28)` en un ícono junto a texto | `@ScaledMetric` (crece con la letra) |
| `.preferredColorScheme(.dark)` en un preview | `.ticketPreview()` |
| Barras, pestañas o botones de sistema hechos a mano | Los nativos (`toolbar`, `TabView`, `Button`) |
| `Picker(…).pickerStyle(.menu)` | `TicketMenuPicker` |
| `ToolbarItemGroup(placement: .keyboard)` (en iOS 26 flota como pastillas y tapa lo que se llena) | `.keyboardBar { … }` |
| Texto en latón que ni se toca ni está elegido ni es la cifra principal | `ink`/`muted`; si avisa, `WarningText` |
| «✓» escrito en la letra del ticket | El símbolo `checkmark` del sistema |
| `Button("Listo") { … }.frame(minHeight: Theme.Size.tapTarget)` | `.buttonStyle(.tapTarget)`, o el `.frame` dentro de la etiqueta |

Lo que el lint no ve pero también está prohibido: colores con opacidad para texto (`Theme.ink.opacity(…)`), `.textCase(.uppercase)` + `tracking` a mano cuando existe `SectionLabel`/`ticketCaption()`, y copiar una pieza privada de otra pantalla (súbela a `Components/`).

**Excepción por línea:** solo si un valor de verdad no es de diseño (p. ej. una altura inicial antes de medir), termina la línea con `// ds-allow: <motivo>`. El lint las cuenta y las lista; cada una se justifica en el PR. Los dibujos de Atajos (`ShortcutsDrawing.swift`, `GuideFrames.swift`) imitan otra app y solo pasan por las reglas de color.

---

**Sistema base común (D1-B · DB-A, 20 nov 2026).** Además de esta guardia, la CI corre el revisor común de todas las apps (`python3 Tools/sistema-base/revisar.py`, copia de `~/code/interoperabilidad/sistema-base`): botones que dicen qué hacen, la escala 4·8·16·24·32·48·64, letra de 12 o más y toque de 44. Falla solo con lo nuevo; lo que ya había se anota en `sistema-base.json` y solo baja (`--anotar` después de arreglar). No edites `Tools/sistema-base/` aquí: se cambia en la casa y se copia con `copiar.sh`.

## 6. Dynamic Type y accesibilidad

- **Prueba en AX5**: `-UIPreferredContentSizeCategoryName UICTContentSizeCategoryAccessibilityXXXL` (ver `CentavoUITests/FlowTests.swift`). Toda pantalla nueva entra a una prueba así.
- **Varios datos en un renglón** («No cuenta · Transporte · Banco morado») van con `DottedLine`: si no caben, la línea se parte entre dos datos y ningún punto queda colgando (el lint lo revisa).
- **Filas**: con `dynamicTypeSize.isAccessibilitySize`, apila (`AdaptiveStack`) en vez de cortar. Dos textos en un mismo renglón (fecha y folio, etiqueta y cifra) nunca llevan `lineLimit(1)` sin apilarse con letra de accesibilidad. `ViewThatFits` para elegir entre una versión ancha y una angosta.
- **`lineLimit`**: deja crecer (2–3 líneas) los nombres; `lineLimit(1)` solo para cifras con `Theme.MinimumScale.figure`: una cifra se encoge, pero nunca se parte en dos renglones. Una fecha que no es de este año dice su año, salvo hoy, ayer, mañana o bajo un título que ya lo dice (`.sayingYear(of:)`, 2026-12-25). Una fecha o una hora tampoco se parte, y si una frase termina en ella lleva un solo punto («9 a. m.», no «9 a. m..»; `withSingleStops`, 2026-12-25). La que encabeza una frase («$2,000 de tus $8,000») va con `FigureTitle`.
- **Medidas junto al texto** (íconos, columnas, barras): `@ScaledMetric(relativeTo:)` con base en `Theme.Size`.
- **VoiceOver**: `.accessibilityElement(children: .combine)` en filas, `.accessibilityAddTraits(.isHeader)` en títulos, `.accessibilityHidden(true)` en adornos, `.isSelected` en opciones elegidas.
- **Toque**: 44 pt mínimo; `contentShape(Rectangle())` en filas tocables.
- **Reducir movimiento**: `@Environment(\.accessibilityReduceMotion)` y `Theme.Motion.animation(_:reduceMotion:)`.
- **Contraste**: el texto solo en `ink`, `muted` o `faint` sobre `background`/`surface` (≥ 4.5:1). `outline` y `hairline` son para líneas, no texto.

---

## 7. Cómo agregar un token o componente

1. Si el valor se repite o tiene un rol, va en `Theme/Tokens.swift` (o en `Tokens+<zona>.swift` si es geometría de una sola gráfica) con un comentario de dónde se usa.
2. Si un patrón aparece en dos pantallas, se vuelve componente en `Components/` con `#Preview` y se agrega al catálogo y a la tabla de arriba.
3. `Tools/lint-design.sh` debe pasar; `Tools/verify.sh` lo corre.

## 8. Cómo agregar una novedad (2026-12-25)
1. Escribe su `NewsItem` en `Centavo/Model/NewsBook.swift`: ícono, título, una frase con lo que la persona gana y a dónde lleva «Pruébalo» (`NewsPlace`). Solo lo que ya funciona; un arreglo interno no se anuncia.
2. Ponla en `releases`, en su versión (la misma de `MARKETING_VERSION`, en `project.yml`), y en `everything` si se queda. Una versión solo de arreglos va sin novedades.
3. Pon su inglés en `Localizable.xcstrings`.
4. Con `demo` sale en la hoja al actualizar (tres como máximo). Elige uno de los ejemplos de `NewsStage` o agrega el suyo, siempre con piezas de «Hoy» y con «Ejemplo» a la vista.
5. Mírala con `-centavo-demo -centavo-novedades` y corre `NewsTests`: falla si a la versión le falta su novedad, si falta un idioma o si un símbolo no existe. Un destino que no abre nada no compila.
