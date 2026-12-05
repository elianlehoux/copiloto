import Foundation

/// Dónde están los datos de navegación que usa X-Plane.
///
/// X-Plane trae una base en `Resources/default data/`. Si hay datos más nuevos en `Custom Data/`
/// (por ejemplo de Navigraph), X-Plane usa esos y deja de lado la base. Copiloto hace lo mismo,
/// así la ruta que arma coincide con lo que después ve el FMC.
public struct NavDataSource: Hashable, Sendable {
    public enum Origin: String, Sendable {
        /// `Custom Data/`: datos actualizados (Navigraph u otro proveedor).
        case custom
        /// `Resources/default data/`: la base que viene con X-Plane.
        case defaultData
    }

    public var origin: Origin
    public var folder: URL

    public init(origin: Origin, folder: URL) {
        self.origin = origin
        self.folder = folder
    }

    public var fixFile: URL { folder.appendingPathComponent("earth_fix.dat") }
    public var airwayFile: URL { folder.appendingPathComponent("earth_awy.dat") }
    public var navaidFile: URL { folder.appendingPathComponent("earth_nav.dat") }
    /// Alturas mínimas por cuadro de 1° (Grid MORA).
    public var moraFile: URL { folder.appendingPathComponent("earth_mora.dat") }
    public var cifpFolder: URL { folder.appendingPathComponent("CIFP", isDirectory: true) }

    public func cifpFile(icao: String) -> URL {
        cifpFolder.appendingPathComponent("\(icao.uppercased()).dat")
    }
}

public enum NavDataLocatorError: Error, Equatable, Sendable {
    case notAnXPlaneFolder(String)
    case noNavData(String)
}

extension NavDataLocatorError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notAnXPlaneFolder(let path):
            return "La carpeta \(path) no parece ser una instalación de X-Plane 12 (no tiene Resources/default data)."
        case .noNavData(let path):
            return "No encontré earth_fix.dat ni en Custom Data ni en Resources/default data dentro de \(path)."
        }
    }
}

public enum NavDataLocator {
    /// Busca los datos de navegación dentro de la carpeta de X-Plane.
    public static func locate(xplaneRoot root: URL) throws -> NavDataSource {
        let fm = FileManager.default
        let defaultFolder = root
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("default data", isDirectory: true)
        let customFolder = root.appendingPathComponent("Custom Data", isDirectory: true)

        let custom = NavDataSource(origin: .custom, folder: customFolder)
        if fm.fileExists(atPath: custom.fixFile.path) {
            return custom
        }

        guard fm.fileExists(atPath: defaultFolder.path) else {
            throw NavDataLocatorError.notAnXPlaneFolder(root.path)
        }
        let base = NavDataSource(origin: .defaultData, folder: defaultFolder)
        guard fm.fileExists(atPath: base.fixFile.path) else {
            throw NavDataLocatorError.noNavData(root.path)
        }
        return base
    }

    /// Lee el ciclo AIRAC de `cycle_info.txt` si existe (lo trae Navigraph en `Custom Data/`):
    ///
    ///     AIRAC cycle    : 2513
    public static func cycleFromCycleInfo(in folder: URL) -> String? {
        let url = folder.appendingPathComponent("cycle_info.txt")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(whereSeparator: \.isNewline) where line.lowercased().contains("airac cycle") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = line[line.index(after: colon)...].trimmingSpaces()
            let digits = value.prefix { $0.isNumber }
            if digits.count == 4 { return String(digits) }
        }
        return nil
    }

    /// El `apt.dat` global con todos los aeropuertos que trae X-Plane.
    /// (Los escenarios de `Custom Scenery` pueden traer su propio `apt.dat` y tienen prioridad; eso viene después.)
    public static func globalAirportsFile(xplaneRoot root: URL) -> URL {
        root.appendingPathComponent("Global Scenery/Global Airports/Earth nav data/apt.dat")
    }

    /// Cantidad de aeropuertos con procedimientos (archivos `.dat` en la carpeta CIFP).
    public static func cifpAirportCount(in source: NavDataSource) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: source.cifpFolder.path)) ?? []
        return files.filter { $0.lowercased().hasSuffix(".dat") }.count
    }
}
