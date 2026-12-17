import Foundation
import Security

// MARK: - Respuestas de la Pi (PocketBase + endpoints /api/ndvicam/*)

struct Registro: Decodable, Identifiable {
    let id: String
    let collectionId: String
    let created: String
    let sesion: String?
    let secuencia: Double?
    let dispositivo: String?
    let parcela: String?
    let notas: String?
    let img_rgb: String?
    let img_ir: String?
}

struct ListaRegistros: Decodable {
    let totalItems: Int
    let items: [Registro]
}

struct Archivo: Decodable, Identifiable {
    let nombre: String
    let bytes: Int64
    var id: String { nombre }
}

struct Carpeta: Decodable, Identifiable {
    let nombre: String
    let archivos: [Archivo]
    var id: String { nombre }
}

struct Almacen: Decodable {
    let ruta: String
    let pares: Int
    let bytes: Int64
    let carpetas: [Carpeta]
    let disco: String
}

private struct Log: Decodable {
    let total: Int
    let lineas: [String]
}

private struct Auth: Decodable {
    let token: String
}

/// Respuesta de POST /api/ndvicam/comando y GET /api/ndvicam/ayuda.
private struct RespuestaComando: Decodable {
    let error: String?
    let message: String?
    let lineas: [String]?
    let fondo: Bool?
    let desde: Int?
}

private let marcaFin = "__NDVICAM_FIN__"           // la Pi la escribe al terminar un comando largo

enum ErrorPi: LocalizedError {
    case http(Int)
    case sinSesion

    var errorDescription: String? {
        switch self {
        case .http(401), .http(403): return "sesión no válida, vuelve a conectarte"
        case .http(let c): return "la Pi respondió HTTP \(c)"
        case .sinSesion: return "primero conéctate con tu cuenta de PocketBase"
        }
    }
}

func tamano(_ bytes: Int64) -> String {
    bytes < 1_048_576 ? "\(max(1, bytes / 1024))K" : String(format: "%.1fM", Double(bytes) / 1_048_576)
}

// MARK: - Token en el Llavero (nunca se guarda la contraseña)

enum Llavero {
    private static let cuenta = "ndvicam-token"

    static func leer() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: cuenta,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var dato: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &dato) == errSecSuccess, let d = dato as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func guardar(_ token: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: cuenta]
        SecItemDelete(base as CFDictionary)
        guard let token, let d = token.data(using: .utf8) else { return }
        var nuevo = base
        nuevo[kSecValueData as String] = d
        SecItemAdd(nuevo as CFDictionary, nil)
    }
}

// MARK: - Estado de las 3 ventanas

@MainActor
final class Monitor: ObservableObject {
    @Published var servidor: String { didSet { UserDefaults.standard.set(servidor, forKey: "servidor") } }
    @Published var correo: String { didSet { UserDefaults.standard.set(correo, forKey: "correo") } }
    @Published private(set) var token: String?
    @Published var estado = "Sin conectar"

    // Ventana 1
    @Published private(set) var salida: [String] = [
        "CAPTURA NDVICam", "", "Escribe un comando de la Pi y presiona Enter, por ejemplo:",
        "   capturar", "   python3 ndvicam_subir.py --sesion vuelo-1 --pares 3 --cada 5",
        "   tail -20 ~/ndvicam_capturas.log", "(escribe ayuda para ver todos; limpiar borra la ventana)",
    ]
    /// Salida idéntica a la terminal de la Pi: prompt real y sin mensajes de la app.
    @Published var limpio: Bool { didSet { UserDefaults.standard.set(limpio, forKey: "limpio") } }
    @Published private(set) var capturando = false
    // Ventana 2
    @Published private(set) var almacen: Almacen?
    @Published private(set) var errorAlmacen: String?
    @Published private(set) var nuevoParHasta = Date.distantPast
    // Ventana 3
    @Published private(set) var registros: [Registro] = []
    @Published private(set) var totalPB: Int?
    @Published private(set) var errorPB: String?
    @Published private(set) var nuevoRegistroHasta = Date.distantPast
    @Published private(set) var actualizado = Date()
    // App de administración (Admin.swift)
    @Published var ajustes: Ajustes?
    @Published var fotos: [Registro] = []
    @Published var totalFotos = 0
    @Published var programas: [Programa] = []
    @Published var aviso: Aviso?

    private var bucle: Task<Void, Never>?
    private var logDesde = 0
    private var logHasta = Date.distantPast
    private var logLimpio = false

    init() {
        servidor = UserDefaults.standard.string(forKey: "servidor") ?? "http://172.20.10.14:8090"
        correo = UserDefaults.standard.string(forKey: "correo") ?? ""
        limpio = UserDefaults.standard.bool(forKey: "limpio")
        token = Llavero.leer()
        if token != nil { estado = "Sesión guardada" }
    }

    /// Como se ve el prompt en la terminal de la Pi (cambia si se renombra en Ajustes).
    var promptPi: String { "pi@\(ajustes?.sistema["nombre"] ?? "admin"):~/Desktop/NDVIPhotos $ " }

    var base: String {
        var s = servidor.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    func urlFoto(_ r: Registro, _ archivo: String?) -> URL? {
        guard let archivo else { return nil }
        return URL(string: "\(base)/api/files/capturas/\(r.id)/\(archivo)?thumb=640x480")
    }

    // MARK: red

    func pedir(_ metodo: String, _ ruta: String, cuerpo: (any Encodable)? = nil, conSesion: Bool = false,
                       aceptar: Set<Int> = [200]) async throws -> Data {
        guard let url = URL(string: base + ruta) else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = metodo
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if conSesion {
            guard let token else { throw ErrorPi.sinSesion }
            req.setValue(token, forHTTPHeaderField: "Authorization")
        }
        if let cuerpo { req.httpBody = try JSONEncoder().encode(cuerpo) }
        let (datos, resp) = try await URLSession.shared.data(for: req)
        let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 && conSesion { cerrarSesion("La sesión expiró, vuelve a conectarte") }
        guard aceptar.contains(codigo) else { throw ErrorPi.http(codigo) }
        return datos
    }

    func texto(_ e: Error) -> String {
        (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
    }

    // MARK: sesión

    func conectar(clave: String) async {
        struct Login: Encodable { let identity: String; let password: String }
        estado = "Conectando…"
        do {
            let d = try await pedir("POST", "/api/collections/_superusers/auth-with-password",
                                    cuerpo: Login(identity: correo.trimmingCharacters(in: .whitespaces), password: clave))
            token = try JSONDecoder().decode(Auth.self, from: d).token
            Llavero.guardar(token)
            estado = "Conectado a \(base)"
        } catch ErrorPi.http(let c) where c == 400 || c == 401 {
            estado = "Correo o contraseña incorrectos"
        } catch {
            estado = "No se pudo entrar: \(texto(error))"
        }
    }

    func cerrarSesion(_ motivo: String = "Sesión cerrada") {
        token = nil
        Llavero.guardar(nil)
        almacen = nil
        estado = motivo
    }

    // MARK: polling (se detiene cuando la app pasa a segundo plano)

    func iniciar() {
        guard bucle == nil else { return }
        bucle = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refrescar()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    func detener() {
        bucle?.cancel()
        bucle = nil
    }

    private func refrescar() async {
        async let a: Void = refrescarPocketBase()
        async let b: Void = refrescarAlmacen()
        async let c: Void = refrescarLog()
        _ = await (a, b, c)
        actualizado = Date()
    }

    private func refrescarPocketBase() async {
        do {
            let d = try await pedir("GET", "/api/collections/capturas/records?sort=-created&perPage=3")
            let lista = try JSONDecoder().decode(ListaRegistros.self, from: d)
            if let anterior = totalPB, lista.totalItems > anterior { nuevoRegistroHasta = Date().addingTimeInterval(8) }
            totalPB = lista.totalItems
            registros = lista.items
            errorPB = nil
        } catch {
            errorPB = texto(error)
        }
    }

    private func refrescarAlmacen() async {
        guard token != nil else { errorAlmacen = ErrorPi.sinSesion.errorDescription; return }
        do {
            let d = try await pedir("GET", "/api/ndvicam/almacen", conSesion: true)
            let nuevo = try JSONDecoder().decode(Almacen.self, from: d)
            if let anterior = almacen, nuevo.pares > anterior.pares { nuevoParHasta = Date().addingTimeInterval(8) }
            almacen = nuevo
            errorAlmacen = nil
        } catch {
            errorAlmacen = texto(error)
        }
    }

    private func refrescarLog() async {
        guard token != nil, Date() < logHasta else { return }
        do {
            let d = try await pedir("GET", "/api/ndvicam/log?desde=\(logDesde)", conSesion: true)
            let log = try JSONDecoder().decode(Log.self, from: d)
            for linea in log.lineas {
                logDesde += 1
                if linea.hasPrefix(marcaFin) {
                    let codigo = linea.dropFirst(marcaFin.count).trimmingCharacters(in: .whitespaces)
                    if !logLimpio { agregar(codigo == "0" ? "[terminado]" : "[terminado con código \(codigo)]") }
                    logHasta = .distantPast
                    break
                }
                agregar(linea)
            }
        } catch {}
        if Date() >= logHasta { capturando = false }
    }

    // MARK: ventana 1: comandos

    private func agregar(_ s: String) {
        salida.append(s)
        if salida.count > 300 { salida.removeFirst(salida.count - 300) }
    }

    func ejecutar(_ entrada: String) {
        let linea = entrada.trimmingCharacters(in: .whitespaces)
        guard !linea.isEmpty else { return }
        let modoLimpio = limpio
        if modoLimpio {
            agregar(promptPi + linea)
        } else {
            agregar("")
            agregar("$ " + linea)
        }
        let orden = linea.lowercased()
        if orden == "limpiar" || orden == "clear" { salida = []; return }
        guard token != nil else { agregar("Primero conéctate en la pestaña Conexión."); return }
        Task { await enviar(linea, ayuda: orden == "ayuda", modoLimpio: modoLimpio) }
    }

    private func enviar(_ linea: String, ayuda: Bool, modoLimpio: Bool) async {
        struct Cuerpo: Encodable { let linea: String }
        capturando = true
        do {
            let d = ayuda
                ? try await pedir("GET", "/api/ndvicam/ayuda", conSesion: true)
                : try await pedir("POST", "/api/ndvicam/comando", cuerpo: Cuerpo(linea: linea), conSesion: true, aceptar: [200, 400])
            let r = try JSONDecoder().decode(RespuestaComando.self, from: d)
            if let error = r.error ?? r.message { agregar(error); capturando = false; return }
            r.lineas?.forEach(agregar)
            if r.fondo == true {
                // Comando largo: su salida se va leyendo del log de la Pi hasta la marca de fin.
                logDesde = r.desde ?? 0
                logHasta = Date().addingTimeInterval(180)
                logLimpio = modoLimpio
                if !modoLimpio { agregar("(ejecutándose en la Pi, la salida aparece en vivo…)") }
            } else {
                capturando = false
            }
        } catch {
            agregar("[error] " + texto(error))
            capturando = false
        }
    }
}
