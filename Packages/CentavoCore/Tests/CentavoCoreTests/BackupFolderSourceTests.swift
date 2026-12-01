import Foundation
import Testing
@testable import CentavoCore

/// El respaldo va solo a iCloud (2026-12-01, R1): sin elegir carpeta, y un iPhone nuevo encuentra
/// el más reciente para recuperarlo.
@Suite("Respaldo en iCloud sin elegir carpeta")
struct BackupFolderSourceTests {
    @Test("Con iCloud y sin carpeta elegida, el respaldo va a la carpeta de Al día en iCloud")
    func ownCloudWithoutPicking() {
        #expect(BackupFolderSource.decide(hasPickedFolder: false, cloudAvailable: true) == .ownCloud)
    }

    @Test("Una carpeta elegida a mano se respeta aunque haya iCloud")
    func pickedWins() {
        #expect(BackupFolderSource.decide(hasPickedFolder: true, cloudAvailable: true) == .picked)
        #expect(BackupFolderSource.decide(hasPickedFolder: true, cloudAvailable: false) == .picked)
    }

    @Test("Sin iCloud ni carpeta, no hay dónde respaldar")
    func nowhere() {
        #expect(BackupFolderSource.decide(hasPickedFolder: false, cloudAvailable: false) == .none)
    }

    @Test("Un iPhone nuevo recupera el respaldo diario más reciente, aunque aún no haya bajado")
    func newestEvenAsPlaceholder() {
        let names = ["al-dia-2026-11-28.aldia", ".al-dia-2026-11-30.aldia.icloud",
                     "al-dia-aparte-2026-12-01-0310.aldia", "notas.txt"]
        let now = Date(timeIntervalSince1970: 1_796_100_000)
        #expect(BackupFolderSource.newestToRestore(names, now: now) == "al-dia-2026-11-30.aldia")
    }

    @Test("Sin respaldos en iCloud no se ofrece ninguno")
    func emptyFolder() {
        #expect(BackupFolderSource.newestToRestore([], now: .now) == nil)
        #expect(BackupFolderSource.newestToRestore(["foto.jpg"], now: .now) == nil)
    }
}
