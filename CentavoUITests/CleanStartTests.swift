import XCTest

/// Somebody who installs the app and has neither iCloud nor Apple Pay, as in a simulator: the real
/// store, no demo data and no arguments but the language. What they write has to be there after
/// closing the app. Asked for by hand, on a freshly installed app, since it leaves its data:
/// `TEST_RUNNER_CENTAVO_LIMPIO=es` (or `en`).
@MainActor
final class CleanStartTests: XCTestCase {
    private var english = false

    override func setUp() async throws {
        continueAfterFailure = false
        let asked = ProcessInfo.processInfo.environment["CENTAVO_LIMPIO"]
        try XCTSkipIf(asked == nil, "Se pide con CENTAVO_LIMPIO, con la app recién instalada")
        english = asked == "en"
    }

    private func open() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = english ? ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US"]
            : ["-AppleLanguages", "(es-MX)", "-AppleLocale", "es_MX"]
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "limpio-\(english ? "en" : "es")-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @discardableResult
    private func need(_ element: XCUIElement, _ message: String) -> XCUIElement {
        if !element.waitForExistence(timeout: 20) { snap("fallo"); XCTFail(message) }
        return element
    }

    private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Panadería' AND label CONTAINS '120'"))
    }

    func testWhatIsWrittenStaysWithoutICloudOrWallet() {
        let app = open()
        let next = app.buttons["bienvenida-siguiente"]
        need(next, "No abrió la bienvenida: la app no está recién instalada")
        snap("1-bienvenida")
        let budget = app.textFields["bienvenida-presupuesto"]
        for _ in 0..<4 where !budget.exists { next.tap(); _ = budget.waitForExistence(timeout: 4) }
        need(budget, "No llegó al presupuesto").tap()
        budget.typeText("9000")
        snap("2-presupuesto")
        let later = app.buttons["bienvenida-despues"]
        for _ in 0..<4 where !later.exists { next.tap(); _ = later.waitForExistence(timeout: 4) }
        need(later, "No llegó a Wallet, o no deja seguir sin conectarlo")
        snap("3-wallet")
        later.tap()
        need(app.buttons["bienvenida-tutorial"], "«Ahora no» no llevó al final")
        next.tap()

        let add = app.buttons[english ? "Add expense" : "Anotar gasto"].firstMatch
        need(add, "No abrió «Hoy»")
        snap("4-hoy-vacio")
        add.tap()
        need(app.textFields["monto"], "No abrió la hoja del gasto").tap()
        app.textFields["monto"].typeText("120")
        app.textFields["comercio"].tap()
        app.textFields["comercio"].typeText("Panadería")
        app.buttons["hoja-guardar"].tap()
        need(rows(app).firstMatch, "El gasto no salió en la lista")
        snap("5-con-gasto")

        // Sent to the background first, as a person leaves an app, and then closed.
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.terminate()
        let again = open()
        need(rows(again).firstMatch, "Al volver a abrir no está el gasto")
        XCTAssertEqual(rows(again).count, 1, "El gasto salió repetido")
        XCTAssertFalse(again.buttons["bienvenida-siguiente"].exists, "La bienvenida volvió a salir")
        snap("6-abierta-otra-vez")

        again.buttons[english ? "More" : "Más"].firstMatch.tap()
        need(again.buttons[english ? "Settings" : "Ajustes"], "No abrió el menú").tap()
        let backup = again.buttons["ajustes-respaldo"]
        for _ in 0..<6 where !(backup.waitForExistence(timeout: 1) && backup.isHittable) { again.swipeUp() }
        snap("7-ajustes")
        backup.tap()
        sleep(2)
        snap("8-respaldo-sin-icloud")
    }
}
