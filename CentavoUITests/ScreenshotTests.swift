import XCTest

/// Photographs every screen so the design can be reviewed without a Mac at hand.
/// The CI exports the attachments; nothing here asserts pixels.
@MainActor
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = [], demo: Bool = true,
                        budget: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX"]
        arguments += [demo ? "-centavo-demo" : "-centavo-empty"]
        if budget { arguments += ["-monthlyBudget", "8000"] }
        XCUIDevice.shared.appearance = .dark
        app.launchArguments = arguments + extra
        app.launch()
        XCTAssertTrue(app.buttons["Anotar gasto"].waitForExistence(timeout: 20),
                      "La pantalla principal no abrió")
        return app
    }

    /// Types once the field has the keyboard. On CI's smaller iPhone the field can sit at the
    /// bottom edge, under the keyboard's bar, or (after a full swipe) under the top bar, and a tap
    /// there lands on something else: the keyboard is put away («Ocultar teclado»), short drags
    /// bring the field to the middle, and the tap aims above its middle.
    private func type(_ text: String, into field: XCUIElement, in app: XCUIApplication) {
        let hide = app.buttons["Ocultar teclado"]
        if app.keyboards.firstMatch.exists, hide.exists { hide.tap(); usleep(400_000) }
        let screen = app.windows.firstMatch.frame
        let top = screen.minY + screen.height * 0.25
        let bottom = screen.minY + screen.height * 0.6
        for _ in 0..<5 where field.frame.maxY > bottom { drag(app, from: 0.7, to: 0.5) }
        for _ in 0..<5 where field.frame.minY < top { drag(app, from: 0.4, to: 0.6) }
        for _ in 0..<3 where (field.value(forKey: "hasKeyboardFocus") as? Bool) != true {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            usleep(400_000)
        }
        field.typeText(text)
    }

    /// A short vertical drag, a fifth of the screen: a full swipe scrolls too far.
    private func drag(_ app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
        usleep(300_000)
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The row App Review looks for: there, and a link.
    func testPrivacidadEnAjustes() {
        let app = launch()
        app.buttons["Más"].tap()
        XCTAssertTrue(app.buttons["Ajustes"].waitForExistence(timeout: 5))
        app.buttons["Ajustes"].tap()
        let row = app.descendants(matching: .any)["ajustes-privacidad"].firstMatch
        for _ in 0..<6 where !(row.waitForExistence(timeout: 1) && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.isHittable, "No está «Privacidad» en Ajustes")
        XCTAssertEqual(row.label, "Privacidad")
        snap("32-ajustes-privacidad")
    }

    /// Las de la página web y la tienda, en los dos idiomas. Solo a mano: `CENTAVO_PORTADA=1`.
    func testPortada() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CENTAVO_PORTADA"] != nil, "Solo a mano, para la página y la tienda")
        for (language, region, budget, currency) in [("es-MX", "es_MX", "16000", "MXN"), ("en-US", "en_US", "2400", "USD")] {
            func open(_ extra: [String] = []) -> XCUIApplication {
                let app = XCUIApplication()
                XCUIDevice.shared.appearance = .dark
                app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region, "-centavo-demo", "-centavo-portada",
                                       "-monthlyBudget", budget, "-primaryCurrency", currency] + extra
                app.launch()
                sleep(5)
                return app
            }
            let tag = String(language.prefix(2))
            for style in ["bar", "mosaic"] {
                let app = open(["-whereItGoesStyle", style])
                snap("portada-\(tag)-hoy-\(style)")
                if style == "bar" {
                    app.buttons[tag == "es" ? "Calendario" : "Calendar"].firstMatch.tap()
                    sleep(2)
                    snap("portada-\(tag)-calendario")
                    for _ in 0..<8 where !app.buttons["ver-cobros"].isHittable { app.swipeUp(velocity: .slow) }
                    snap("portada-\(tag)-cobros")
                }
                app.terminate()
            }
            let budgetSheet = open(["-centavo-abrir", "presupuesto"])
            snap("portada-\(tag)-presupuesto")
            budgetSheet.terminate()

            let app = open(["-centavo-abrir", "cobros"])
            snap("portada-\(tag)-lista-cobros")
            let row = app.buttons["renglon-" + (tag == "es" ? "Películas" : "Movies")].firstMatch
            for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(row.exists, "No está el cobro (\(tag))")
            row.tap()
            let toggle = app.switches["avisarme-antes"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), "No ofrece avisar (\(tag))")
            for _ in 0..<8 where !toggle.isHittable { app.swipeUp(velocity: .slow) }
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            // El permiso del sistema, la primera vez en ese simulador.
            let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
            if alert.waitForExistence(timeout: 4) { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
            sleep(2)
            XCTAssertEqual(toggle.value as? String, "1", "No se encendió el aviso (\(tag))")
            snap("portada-\(tag)-aviso")
            app.terminate()
        }
    }

    /// «Algo no se anotó bien», junto a un pago pendiente y en Ajustes, con la letra normal y la más
    /// grande. Sin la app Correo (el simulador) dice a dónde escribir.
    func testReportarAlgo() {
        for (size, name) in [([], "normal"),
                             (["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "grande")] as [([String], String)] {
            let app = launch(["-centavo-pendientes"] + size)
            let notice = app.descendants(matching: .any)["pagos-pendientes"].firstMatch
            for _ in 0..<8 where !(notice.waitForExistence(timeout: 1) && notice.isHittable) { app.swipeUp(velocity: .slow) }
            notice.tap()
            let near = app.buttons["pendientes-reportar"]
            // Entero por encima de la barra: debajo de ella dice que se puede tocar, y el toque no llega.
            let floor = app.buttons["Anotar gasto"].frame.minY
            func isClear() -> Bool { near.waitForExistence(timeout: 1) && near.isHittable && near.frame.maxY < floor }
            for _ in 0..<8 where !isClear() { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(isClear(), "No está junto a los pagos pendientes (\(name))")
            // Still: a tap on a list that is slowing down only stops it.
            sleep(1)
            snap("33-reportar-pendientes-\(name)")
            near.tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10), "Sin correo, no dice a dónde escribir (\(name))")
            sleep(1)
            snap("33-reportar-sin-correo-\(name)")
            app.alerts.buttons["Entendido, cerrar"].tap()
            for _ in 0..<8 where !app.buttons["Más"].isHittable { app.swipeDown() }
            app.buttons["Más"].tap()
            XCTAssertTrue(app.buttons["Mosaico"].waitForExistence(timeout: 5))
            snap("33-menu-\(name)")
            // Con la letra más grande el menú no cabe entero: se desliza.
            let menu = app.buttons["Mosaico"].firstMatch
            for _ in 0..<6 where !app.buttons["Ajustes"].isHittable { menu.exists && menu.isHittable ? menu.swipeUp(velocity: .slow) : app.swipeUp(velocity: .slow) }
            app.buttons["Ajustes"].tap()
            let row = app.descendants(matching: .any)["ajustes-reportar"].firstMatch
            for _ in 0..<12 where !(row.waitForExistence(timeout: 1) && row.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(row.isHittable, "No está en Ajustes (\(name))")
            snap("33-reportar-ajustes-\(name)")
            app.terminate()
        }
    }

    func testRespaldo() {
        let app = launch()
        app.buttons["Más"].tap()
        XCTAssertTrue(app.buttons["Ajustes"].waitForExistence(timeout: 5))
        app.buttons["Ajustes"].tap()
        let backup = app.buttons["ajustes-respaldo"]
        // On an iPhone SE or a mini the row is below the fold, and a Form only builds the rows on
        // screen (2026-11-18, «Dispositivos»): scroll to it.
        for _ in 0..<6 where !backup.waitForExistence(timeout: 1) { app.swipeUp() }
        XCTAssertTrue(backup.waitForExistence(timeout: 5), "No está «Respaldo» en Ajustes")
        snap("30-ajustes-respaldo")
        backup.tap()
        sleep(1)
        snap("31-respaldo-sin-configurar")
        let password = app.secureTextFields["respaldo-contrasena"]
        if password.waitForExistence(timeout: 3) {
            password.tap()
            password.typeText("clave-de-prueba")
            let again = app.secureTextFields["respaldo-repite"]
            again.tap()
            again.typeText("clave-de-prueba")
            app.buttons["respaldo-guardar-contrasena"].tap()
            sleep(1)
        }
        snap("32-respaldo-con-contrasena")
    }

    func testPrincipalPresupuesto() {
        _ = launch()
        snap("01-principal-presupuesto")
    }

    func testPrincipalCalendario() {
        let app = launch()
        app.buttons["Calendario"].tap()
        sleep(1)
        snap("02-principal-calendario")
    }

    func testPrincipalSinPresupuesto() {
        _ = launch(budget: false)
        snap("03-principal-sin-presupuesto")
    }

    /// The four pages of the welcome, one launch each (the app opens on the page asked for).
    func testBienvenida() {
        for page in 0...4 {
            let app = XCUIApplication()
            XCUIDevice.shared.appearance = .dark
            app.launchArguments = ["-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX", "-centavo-empty",
                                   "-centavo-onboarding", "-centavo-bienvenida-pagina", "\(page)",
                                   "-centavo-bienvenida-ejemplo", "-centavo-dibujos-quietos"]
            app.launch()
            XCTAssertTrue(app.buttons["bienvenida-siguiente"].waitForExistence(timeout: 20)
                          || app.buttons["bienvenida-configurar"].waitForExistence(timeout: 5), "No abrió la bienvenida")
            sleep(page == 0 ? 3 : 1)
            snap("70-bienvenida-\(page + 1)")
            if page == 0 {
                sleep(3)
                snap("70-bienvenida-1b")
            }
            app.terminate()
        }
    }

    func testPrimeraVez() {
        _ = launch(demo: false, budget: false)
        snap("04-primera-vez")
    }

    func testNuevoGasto() {
        let app = launch()
        app.buttons["Anotar gasto"].tap()
        sleep(1)
        snap("05-nuevo-gasto")
    }

    func testEditarGasto() {
        let app = launch()
        let liverpool = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Zapatería'")).firstMatch
        for _ in 0..<4 where !liverpool.exists { app.swipeUp() }
        liverpool.tap()
        sleep(1)
        snap("06-editar-gasto")
    }

    func testNuevoGastoEnDolares() {
        let app = launch()
        app.buttons["Anotar gasto"].tap()
        sleep(1)
        // The currency is a menu next to the amount (2026-10-29).
        app.buttons["moneda"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Dólar de EE. UU.")).firstMatch.tap()
        snap("05b-nuevo-gasto-dolares")
    }

    func testMenuMas() {
        let app = launch()
        app.buttons["Más"].tap()
        sleep(1)
        snap("07-menu-mas")
    }

    func testFijarPresupuesto() {
        let app = launch()
        app.buttons["Más"].tap()
        budgetMenuItem(app).tap()
        sleep(1)
        snap("08-fijar-presupuesto")
    }

    func testGuia() throws {
        let app = launch()
        app.buttons["Más"].tap()
        app.buttons["Conectar Wallet"].tap()
        // On iOS 27 «Configurar atajo» adds the ready-made shortcut instead (2026-10-29): the
        // step-by-step guide is the iOS 26 path.
        try XCTSkipUnless(app.buttons["guia-siguiente"].waitForExistence(timeout: 5),
                          "Sin guía paso a paso en esta versión de iOS")
        sleep(1)
        snap("09-guia")
        app.buttons["guia-siguiente"].tap(); sleep(1); snap("09b-guia-paso-2")
        app.buttons["guia-siguiente"].tap(); sleep(1); snap("09c-guia-paso-3")
        app.buttons["guia-siguiente"].tap(); sleep(1); snap("09d-guia-paso-4")
        app.buttons["guia-siguiente"].tap(); sleep(1); snap("09e-guia-paso-5")
        app.buttons["guia-siguiente"].tap()
        // Step 6 plays its taps one every 2.6 s: photograph each.
        for frame in ["a", "b", "c"] { snap("09f-guia-paso-6-\(frame)"); usleep(2_600_000) }
        app.buttons["guia-siguiente"].tap()
        sleep(4)  // let the taps play out
        snap("14-guia-conectar-importe")
    }

    func testPrincipalMosaico() {
        let app = launch(["-whereItGoesStyle", "mosaic"])
        snap("03-principal-mosaico")
        app.buttons["parte-Ropa"].tap()
        sleep(1)
        snap("04-principal-mosaico-ropa")
    }

    func testPrincipalMosaicoDetalle() {
        let app = launch(["-whereItGoesStyle", "mosaic"])
        app.buttons["parte-Despensa"].press(forDuration: 1.2)
        sleep(1)
        snap("03b-principal-mosaico-detalle")
    }

    func testPrincipalSinEnQueSeVa() {
        let app = launch(["-whereItGoesStyle", "hidden"])
        XCTAssertFalse(app.otherElements["en-que-se-va"].exists, "Se ve «En qué se va» aunque está apagado")
        snap("05-principal-sin-en-que-se-va")
    }

    func testLetraGrandeMosaico() {
        _ = launch(["-whereItGoesStyle", "mosaic", "-UIPreferredContentSizeCategoryName",
                    "UICTContentSizeCategoryAccessibilityXXXL"])
        snap("12-letra-grande-mosaico")
    }

    func testLetraGrande() {
        let app = launch(["-UIPreferredContentSizeCategoryName",
                          "UICTContentSizeCategoryAccessibilityXXXL"])
        snap("10-letra-grande-presupuesto")
        app.buttons["Calendario"].tap()
        sleep(1)
        snap("11-letra-grande-calendario")
    }

    /// The week drawn in «Tu presupuesto» with the largest type: its seven figures were cut
    /// («$1…», 2026-12-22).
    func testLetraGrandeFijarPresupuesto() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                          "-centavo-abrir", "presupuesto"])
        XCTAssertTrue(app.buttons["Cancelar"].waitForExistence(timeout: 20), "No abrió «Tu presupuesto»")
        app.swipeUp()
        sleep(2)
        snap("12-letra-grande-fijar-presupuesto")
    }

    // MARK: «No cuenta» (el Taxi de hoy de la demo, «Me lo reembolsan»)

    /// The demo's Taxi of today, the expense that doesn't count.
    private func uncountedRow(_ app: XCUIApplication) -> XCUIElement {
        let uber = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Taxi'")).firstMatch
        for _ in 0..<4 where !uber.isHittable { app.swipeUp() }
        return uber
    }

    func testNoCuentaHoja() {
        let app = launch()
        let row = uncountedRow(app)
        row.tap()
        // A tap while «Hoy» is still coming in can be lost: once more, then say what is on screen
        // in the log, where the CI shows it (2026-11-18).
        if !app.textFields["monto"].waitForExistence(timeout: 5), row.exists { row.tap() }
        if !app.textFields["monto"].waitForExistence(timeout: 5) { print(app.debugDescription) }
        XCTAssertTrue(app.textFields["monto"].exists, "No abrió el gasto")
        // «No cuenta» is a switch in view under the card, out of «Más detalles» (2026-12-09); on
        // CI's smaller iPhone its row is below the fold, and the form only makes rows once scrolled to.
        let uncounted = app.switches["no-cuenta"]
        for _ in 0..<4 where !uncounted.isHittable { app.swipeUp() }
        XCTAssertTrue(uncounted.waitForExistence(timeout: 5), "No está el interruptor «No cuenta»")
        XCTAssertEqual(uncounted.value as? String, "1", "El Taxi de la demo no cuenta: el interruptor debe estar encendido")
        XCTAssertFalse(app.buttons["motivo"].exists, "Ya no se pide el motivo")
        snap("nc-01-hoja-no-cuenta")
    }

    func testNoCuentaLista() {
        let app = launch()
        _ = uncountedRow(app)
        sleep(1)
        snap("nc-03-lista-no-cuenta")
    }

    func testNoCuentaDesglose() {
        let app = launch()
        let bar = app.buttons["ver-cuenta"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "No está la barra del presupuesto")
        bar.tap()
        sleep(1)
        snap("nc-04-desglose-fuera-del-presupuesto")
    }

    func testMesAnterior() {
        let app = launch()
        app.buttons["Mes anterior"].tap()
        sleep(1)
        snap("12-mes-anterior-presupuesto")
        app.buttons["Calendario"].tap()
        sleep(1)
        snap("13-mes-anterior-calendario")
    }

}
