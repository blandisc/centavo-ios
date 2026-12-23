import XCTest

/// Temporal: recorre la app con sus animaciones para verla en video. Falla a propósito al
/// final, porque Xcode solo guarda el video de las pruebas que fallan. No entra a `main`.
final class MotionReview: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private func start(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX"] + extra
        app.launch()
        sleep(3)
        return app
    }

    private func tap(_ element: XCUIElement, wait: useconds_t = 1_300_000) {
        guard element.waitForExistence(timeout: 6) else { print("SIN: \(element)"); return }
        if element.isHittable { element.tap() } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        usleep(wait)
    }

    private func row(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func scroll(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: from))
        a.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: to)))
        usleep(1_200_000)
    }

    func testHoy() {
        let app = start(["-centavo-demo", "-monthlyBudget", "8000"])
        tap(app.buttons["Calendario"]); tap(app.buttons["Boleto"])
        tap(app.buttons["ver-cuenta"]); tap(app.buttons["ver-cuenta"])
        tap(app.buttons["en-que-se-va-mas"]); tap(app.buttons["en-que-se-va-mas"])
        tap(app.buttons["Calendario"])
        scroll(app, from: 0.8, to: 0.55)
        tap(app.buttons["Boleto"]); tap(app.buttons["Calendario"]); tap(app.buttons["ver-cuenta"])
        scroll(app, from: 0.8, to: 0.2); scroll(app, from: 0.2, to: 0.9); scroll(app, from: 0.2, to: 0.9)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Día 12'")).firstMatch)
        tap(app.buttons["ver-todo-el-mes"])
        tap(app.buttons["parte-Despensa"]); tap(app.buttons["parte-Despensa"])
        tap(app.buttons["Mes anterior"]); tap(app.buttons["Mes siguiente"])
        tap(app.buttons["Boleto"])
        tap(app.buttons["Mes anterior"]); tap(app.buttons["Mes siguiente"])
        XCTFail("video")
    }

    func testHojas() {
        let app = start(["-centavo-demo", "-monthlyBudget", "8000"])
        tap(app.buttons["Anotar gasto"])
        app.typeText("125"); sleep(1)
        tap(app.buttons["Ir al comercio"].firstMatch); app.typeText("Cafetería"); sleep(1)
        tap(app.buttons["ver-todas-categorias"]); tap(app.buttons["ver-todas-categorias"])
        tap(app.buttons["categoria-Café"])
        tap(app.buttons["mas-detalles"]); app.swipeUp(); sleep(1)
        tap(app.buttons["hoja-listo"], wait: 3_000_000)
        scroll(app, from: 0.8, to: 0.4)
        let cine = row(app, "Zapatería")
        if cine.waitForExistence(timeout: 4) { cine.swipeLeft(); sleep(1) }
        tap(app.buttons["deslizar-borrar"]); tap(app.buttons["Borrar"])
        tap(app.buttons["deshacer-borrado"], wait: 2_000_000)
        tap(app.buttons["Buscar"]); app.typeText("cine"); sleep(2)
        tap(app.buttons["Cerrar"])
        XCTFail("video")
    }

    func testMenus() {
        for name in ["fijos", "presupuesto", "ajustes", "catalogos"] {
            let app = start(["-centavo-demo", "-monthlyBudget", "8000", "-centavo-abrir", name])
            if name == "fijos" { tap(app.buttons["agregar-fijo"]) }
            if name == "ajustes" { app.swipeUp(); sleep(1); tap(app.buttons["ajustes-respaldo"]) }
            if name == "catalogos" { app.swipeUp(); sleep(1) }
            sleep(1)
            app.terminate()
        }
        XCTFail("video")
    }

    func testBienvenida() {
        let app = start(["-centavo-empty", "-centavo-onboarding"])
        sleep(5)
        tap(app.buttons["bienvenida-siguiente"], wait: 2_500_000)
        tap(app.buttons["$12,000"], wait: 2_000_000)
        tap(app.buttons["bienvenida-siguiente"], wait: 2_500_000)
        tap(app.buttons["bienvenida-siguiente"], wait: 2_500_000)
        tap(app.buttons["Ahora no"], wait: 2_500_000)
        tap(app.buttons["bienvenida-tutorial"], wait: 5_000_000)
        for _ in 0..<5 { tap(app.buttons["tutorial-siguiente"], wait: 4_500_000) }
        XCTFail("video")
    }
}
