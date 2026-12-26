import XCTest

/// «Novedades», as someone who updates meets them (2026-12-25).
@MainActor
final class NewsFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = [], still: Bool = true, english: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = (english ? ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
                                       : ["-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX"])
            + ["-centavo-demo", "-monthlyBudget", "8000"] + (still ? ["-centavo-sin-animaciones"] : []) + extra
        app.launch()
        // The permission a freshly installed app may be asking for: under it, what is new waits.
        // Allowed, the last button: refused here, it stays refused for every test after these (2026-12-25).
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.exists { permission.buttons.element(boundBy: permission.buttons.count - 1).tap() }
        return app
    }

    private func title(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["novedades-titulo"] }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Sale sola, se cierra deslizando y no vuelve.
    func testSeVeUnaVezYSeCierraDeslizando() {
        let app = launch(["-centavo-novedades"])
        XCTAssertTrue(title(app).waitForExistence(timeout: 20), "No se presentó lo nuevo")
        XCTAssertTrue(app.buttons["probar-cobros"].exists)
        snap("novedades-hoja")
        let from = title(app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 500)))
        XCTAssertTrue(title(app).waitForNonExistence(timeout: 5), "No se cerró deslizando")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(title(app).waitForExistence(timeout: 5), "Se presentó otra vez")
    }

    /// «Pruébalo» abre la función y no guarda nada; «Ver todo» lleva a Ajustes › Novedades.
    func testPruebaloAbreLaFuncionYVerTodoLleva() {
        var app = launch(["-centavo-novedades"])
        app.buttons["novedad-avisarme-antes"].firstMatch.tapWhenThere()
        XCTAssertTrue(title(app).exists, "Tocar un renglón enseña su ejemplo; no cierra")
        snap("novedades-otro-renglon")
        let charges = app.buttons["probar-cobros"]
        XCTAssertTrue(charges.waitForExistence(timeout: 20))
        charges.tap()
        XCTAssertTrue(app.buttons["hoja-listo"].waitForExistence(timeout: 10), "«Pruébalo» no abrió Cobros")
        snap("novedades-pruebalo")
        app.terminate()

        app = launch(["-centavo-novedades"])
        app.buttons["probar-avisarme-antes"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["hoja-cancelar"].waitForExistence(timeout: 10), "No abrió un cobro nuevo, donde vive el aviso")
        let notice = app.switches["avisarme-antes"].firstMatch
        let inView = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: notice)
        XCTAssertEqual(XCTWaiter().wait(for: [inView], timeout: 5), .completed, "Hay que buscar el interruptor")
        snap("novedades-pruebalo-aviso")
        // Encendido y cerrado sin guardar: se pregunta, en vez de perderse sin decir nada.
        notice.switches.firstMatch.exists ? notice.switches.firstMatch.tap() : notice.tap()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 4) { permission.buttons.element(boundBy: permission.buttons.count - 1).tap() }
        app.buttons["hoja-cancelar"].tap()
        XCTAssertTrue(app.buttons["Descartar"].firstMatch.waitForExistence(timeout: 5), "Se cerró sin preguntar")
        app.terminate()

        app = launch(["-centavo-novedades"])
        XCTAssertTrue(app.buttons["novedades-ver-todo"].waitForExistence(timeout: 20))
        app.buttons["novedades-ver-todo"].tap()
        XCTAssertTrue(app.buttons["novedades-todo"].waitForExistence(timeout: 10), "No llegó a Novedades")
        snap("novedades-ajustes")
        app.buttons["novedades-todo"].tap()
        XCTAssertTrue(app.buttons["funcion-hoy-puedes-gastar"].waitForExistence(timeout: 10))
        snap("novedades-todo")
    }

    /// Llegó por el «+» de un widget o por Siri: primero lo suyo, y lo nuevo espera.
    func testQuienLlegaPorAlgoNoSeInterrumpe() throws {
        let app = launch(["-centavo-novedades", "-centavo-abrir", "anotar"])
        let close = app.buttons["hoja-cancelar"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 20), "No abrió «Anotar gasto»")
        close.tap()
        XCTAssertFalse(title(app).waitForExistence(timeout: 5), "Lo nuevo se metió en medio")
        app.terminate()

        let second = launch(["-centavo-novedades"])
        XCTAssertTrue(title(second).waitForExistence(timeout: 20))
        XCUIDevice.shared.system.open(try XCTUnwrap(URL(string: "centavo://anotar")))
        XCTAssertTrue(second.buttons["hoja-cancelar"].firstMatch.waitForExistence(timeout: 10), "La hoja no dejó pasar al «+»")
        XCTAssertFalse(title(second).exists)
    }

    /// Un pago por anotar va primero.
    func testConUnPagoPendienteEspera() {
        let app = launch(["-centavo-novedades", "-centavo-pendientes"])
        XCTAssertTrue(app.buttons["Anotar gasto"].waitForExistence(timeout: 20))
        XCTAssertFalse(title(app).waitForExistence(timeout: 6), "Tapó un pago pendiente")
    }

    /// A quien ya tiene cobros no se le anuncian, y «Avisarme antes» abre uno suyo.
    func testQuienYaTieneCobrosVeLoDemas() {
        let app = launch(["-centavo-novedades", "-centavo-cobros"])
        let notice = app.buttons["probar-avisarme-antes"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["probar-cobros"].exists, "Le anunció lo que ya usa")
        notice.tap()
        XCTAssertTrue(app.switches["avisarme-antes"].waitForExistence(timeout: 10), "No abrió su cobro")
        snap("novedades-aviso-de-su-cobro")
    }

    /// Con la renta como único cobro, «Avisarme antes» la abre con el interruptor a la vista.
    func testElAvisoDeLaRentaQuedaALaVista() {
        let app = launch(["-centavo-novedades", "-centavo-renta-sola"])
        app.buttons["probar-avisarme-antes"].firstMatch.tapWhenThere()
        let notice = app.switches["avisarme-antes"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "No abrió la renta")
        let inView = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: notice)
        XCTAssertEqual(XCTWaiter().wait(for: [inView], timeout: 5), .completed, "Hay que buscar el interruptor")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        snap("novedades-aviso-de-la-renta")
    }

    /// Desde abajo de la lista, «Tu mes en calendario» sube y lo enseña.
    func testElCalendarioSeVeDesdeAbajoDeLaLista() {
        let app = launch()
        XCTAssertTrue(app.buttons["Anotar gasto"].waitForExistence(timeout: 20))
        for _ in 0..<3 { app.swipeUp() }
        app.buttons["Más"].tap()
        app.buttons["Ajustes"].firstMatch.tapWhenThere()
        app.buttons["ajustes-todo-lo-que-hace"].firstMatch.tapWhenThere()
        app.buttons["funcion-calendario"].firstMatch.tapWhenThere()
        let calendar = app.buttons["Calendario"].firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 10), "No hay calendario")
        let inView = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true AND isSelected == true"), object: calendar)
        let result = XCTWaiter().wait(for: [inView], timeout: 5)
        sleep(1)
        snap("novedades-calendario")
        XCTAssertEqual(result, .completed, "El calendario quedó fuera de la vista")
        XCTAssertTrue(calendar.isHittable, "El calendario se fue de la vista al terminar de abrirse")
    }

    /// Sin nada nuevo no aparece.
    func testSinNovedadesNoAparece() {
        let app = launch()
        XCTAssertTrue(app.buttons["Anotar gasto"].waitForExistence(timeout: 20))
        XCTAssertFalse(title(app).waitForExistence(timeout: 5))
    }

    /// Con la letra más grande y en inglés se llega a todo.
    func testLetraMaximaEIngles() {
        let app = launch(["-centavo-novedades", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], english: true)
        XCTAssertTrue(title(app).waitForExistence(timeout: 20))
        snap("novedades-letra-maxima")
        let last = app.buttons["probar-algo-no-se-anoto-bien"]
        for _ in 0..<8 where !last.isHittable { app.swipeUp() }
        XCTAssertTrue(last.isHittable, "No se llega al último renglón")
        XCTAssertTrue(app.buttons["novedades-cerrar"].isHittable)
        snap("novedades-letra-maxima-final")
    }
}

private extension XCUIElement {
    @MainActor func tapWhenThere() {
        XCTAssertTrue(waitForExistence(timeout: 20))
        tap()
    }
}
