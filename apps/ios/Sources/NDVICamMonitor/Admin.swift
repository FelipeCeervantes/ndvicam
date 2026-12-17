import SwiftUI

// App de administración de la Pi: pestañas Fotos y Ajustes.
// Usa los endpoints /api/ndvicam/ajustes, /wifi, /sistema (ndvicam_ajustes.js) y las colecciones capturas y programas.

// MARK: - Modelos

struct CamaraAjustes: Codable, Equatable {
    var ancho: Int
    var alto: Int
    var calidad: Int
    var pares: Int
    var cada: Double
    var rotacion: Int
    var invertir_filtro: Bool
    var espera_filtro: Double
}

struct RedGuardada: Decodable, Identifiable {
    let id: Int
    let ssid: String
    let actual: Bool
    let protegida: Bool
}

struct RedCercana: Decodable, Identifiable {
    let ssid: String
    let senal: Int
    let segura: Bool
    var id: String { ssid }
}

struct Ajustes: Decodable {
    var camara: CamaraAjustes
    let sistema: [String: String]
    let redes: [RedGuardada]
    let resoluciones: [[Int]]
}

struct Programa: Decodable, Identifiable {
    let id: String
    let nombre: String
    let sesion: String?
    let parcela: String?
    let pares: Double?
    let cada_seg: Double?
    let cada_min: Double?
    let activo: Bool?
    let ultima_ts: Double?
}

struct Aviso: Identifiable, Equatable {
    let id = UUID()
    let texto: String
    let error: Bool
}

private struct ListaProgramas: Decodable { let items: [Programa] }
private struct Escaneo: Decodable { let redes: [RedCercana] }
/// Errores de los endpoints propios ({error}) y de PocketBase ({status, message}).
private struct RespuestaAccion: Decodable {
    let error: String?
    let message: String?
    let status: Int?
}

let zonasMexico = ["America/Mexico_City", "America/Monterrey", "America/Merida", "America/Cancun", "America/Chihuahua",
                   "America/Mazatlan", "America/Hermosillo", "America/Tijuana", "UTC"]

/// "2026-10-20 18:26:34.857Z" (UTC de PocketBase) -> fecha y hora local corta.
func fechaLocal(_ s: String) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let d = f.date(from: s.replacingOccurrences(of: " ", with: "T")) else { return s }
    return d.formatted(date: .abbreviated, time: .shortened)
}

// MARK: - Peticiones de administración

extension Monitor {
    func avisar(_ texto: String, error: Bool = false) {
        let a = Aviso(texto: texto, error: error)
        aviso = a
        Task { try? await Task.sleep(nanoseconds: 4_000_000_000); if aviso == a { aviso = nil } }
    }

    /// Ejecuta una acción en la Pi y avisa el resultado. Regresa true si salió bien.
    @discardableResult
    func accion(_ metodo: String, _ ruta: String, cuerpo: (any Encodable)? = nil, exito: String? = nil) async -> Bool {
        do {
            let d = try await pedir(metodo, ruta, cuerpo: cuerpo, conSesion: true, aceptar: [200, 204, 400, 404])
            let r = try? JSONDecoder().decode(RespuestaAccion.self, from: d)
            if let e = r?.error ?? ((r?.status ?? 0) >= 400 ? r?.message : nil) {
                avisar(e, error: true)
                return false
            }
            if let exito { avisar(exito) }
            return true
        } catch {
            avisar(texto(error), error: true)
            return false
        }
    }

    func cargarAjustes() async {
        guard token != nil else { return }
        do {
            let d = try await pedir("GET", "/api/ndvicam/ajustes", conSesion: true)
            ajustes = try JSONDecoder().decode(Ajustes.self, from: d)
        } catch {
            avisar("Ajustes: " + texto(error), error: true)
        }
    }

    func cargarFotos(mas: Bool = false) async {
        let pagina = mas ? fotos.count / 40 + 1 : 1
        do {
            let d = try await pedir("GET", "/api/collections/capturas/records?sort=-created&perPage=40&page=\(pagina)")
            let l = try JSONDecoder().decode(ListaRegistros.self, from: d)
            fotos = mas ? fotos + l.items.filter { n in !fotos.contains { $0.id == n.id } } : l.items
            totalFotos = l.totalItems
        } catch {
            avisar("Fotos: " + texto(error), error: true)
        }
    }

    func cargarProgramas() async {
        do {
            let d = try await pedir("GET", "/api/collections/programas/records?sort=-created&perPage=100", conSesion: true)
            programas = try JSONDecoder().decode(ListaProgramas.self, from: d).items
        } catch {
            avisar("Tomas programadas: " + texto(error), error: true)
        }
    }

    func escanearRedes() async -> [RedCercana] {
        do {
            let d = try await pedir("GET", "/api/ndvicam/wifi/escanear", conSesion: true)
            return try JSONDecoder().decode(Escaneo.self, from: d).redes
        } catch {
            avisar("Buscar redes: " + texto(error), error: true)
            return []
        }
    }

    func urlOriginal(_ r: Registro, _ archivo: String?) -> URL? {
        guard let archivo else { return nil }
        return URL(string: "\(base)/api/files/capturas/\(r.id)/\(archivo)")
    }

    /// Baja las fotos a archivos temporales para poder compartirlas o guardarlas en Fotos.
    func descargar(_ r: Registro) async -> [URL] {
        var urls: [URL] = []
        for (nombre, archivo) in [("rgb", r.img_rgb), ("ir", r.img_ir)] {
            guard let u = urlOriginal(r, archivo), let res = try? await URLSession.shared.data(from: u) else { continue }
            let destino = FileManager.default.temporaryDirectory.appendingPathComponent("ndvicam_\(r.id)_\(nombre).jpg")
            if (try? res.0.write(to: destino)) != nil { urls.append(destino) }
        }
        return urls
    }
}

// MARK: - Fotos

struct FotosView: View {
    @EnvironmentObject var m: Monitor
    @State private var tomar = false
    private let columnas = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if m.fotos.isEmpty {
                    ContentUnavailableView("Sin fotos", systemImage: "photo.on.rectangle",
                                           description: Text("Toca la cámara para tomar el primer par RGB/IR."))
                        .padding(.top, 60)
                }
                LazyVGrid(columns: columnas, spacing: 10) {
                    ForEach(m.fotos) { r in
                        NavigationLink { FotoDetalleView(r: r) } label: { TarjetaFoto(r: r) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(12)
                if m.fotos.count < m.totalFotos {
                    Button("Cargar más (\(m.fotos.count) de \(m.totalFotos))") { Task { await m.cargarFotos(mas: true) } }
                        .frame(minHeight: 44).padding(.bottom, 20)
                }
            }
            .background(fondo)
            .navigationTitle("Fotos (\(m.totalFotos))")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { tomar = true } label: { Label("Tomar foto", systemImage: "camera.fill") }
                        .disabled(m.token == nil)
                }
            }
            .refreshable { await m.cargarFotos() }
            .task { await m.cargarFotos() }
            // El monitor revisa PocketBase cada 1.5 s: si llega un registro nuevo, se recarga la galería.
            .onChange(of: m.totalPB) { _, _ in Task { await m.cargarFotos() } }
            .sheet(isPresented: $tomar) { TomarFotoView() }
        }
    }
}

private struct TarjetaFoto: View {
    @EnvironmentObject var m: Monitor
    let r: Registro

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Miniatura(url: m.urlFoto(r, r.img_rgb), etiqueta: "RGB")
                Miniatura(url: m.urlFoto(r, r.img_ir), etiqueta: "IR")
            }
            Text(r.sesion?.isEmpty == false ? r.sesion! : "sin sesión").font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
            Text(fechaLocal(r.created)).font(.caption).foregroundStyle(.white.opacity(0.7))
        }
        .padding(8)
        .background(carta, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

struct FotoDetalleView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var cerrar
    let r: Registro
    @State private var sesion = ""
    @State private var parcela = ""
    @State private var notas = ""
    @State private var archivos: [URL] = []
    @State private var borrar = false
    @State private var analisis: ResultadoVARI?
    @State private var analizado = false

    private struct Cambios: Encodable { let sesion: String; let parcela: String; let notas: String }

    var body: some View {
        Form {
            Section {
                FotoGrande(url: m.urlOriginal(r, r.img_rgb), etiqueta: "RGB")
                FotoGrande(url: m.urlOriginal(r, r.img_ir), etiqueta: "Infrarrojo")
            }
            // Mapa de salud calculado solo, en el iPhone, con la foto a color de la Pi.
            Section {
                if let a = analisis {
                    Image(uiImage: a.mapa).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Mapa de salud: rojo es revisar, verde es sana")
                    VStack(alignment: .leading, spacing: 4) {
                        LinearGradient(colors: [Color(red: 0.9, green: 0.24, blue: 0.16), Color(red: 0.9, green: 0.85, blue: 0.16),
                                                Color(red: 0, green: 0.78, blue: 0.16)], startPoint: .leading, endPoint: .trailing)
                            .frame(height: 8).clipShape(Capsule())
                        HStack { Text("Revisar"); Spacer(); Text("Sana") }.font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("Vegetación en la foto", value: String(format: "%.0f%%", a.vegetacion))
                    LabeledContent("VARI promedio", value: String(format: "%.2f", a.promedio))
                    LabeledContent("Vegetación a revisar", value: String(format: "%.0f%%", a.revisar))
                } else if analizado {
                    Text("No se pudo calcular el mapa de esta foto.").foregroundStyle(.secondary)
                } else {
                    HStack { ProgressView(); Text("Calculando mapa de salud…").foregroundStyle(.secondary) }
                }
            } header: { Text("Mapa de salud") } footer: {
                Text("Se calcula solo en el iPhone con el índice VARI de la foto a color. Gris: no es planta. Cuando el filtro infrarrojo de la Pi funcione, el NDVI será más preciso.")
            }
            Section("Datos") {
                TextField("Sesión", text: $sesion).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Parcela", text: $parcela)
                TextField("Notas", text: $notas, axis: .vertical)
                Button("Guardar cambios") {
                    Task {
                        if await m.accion("PATCH", "/api/collections/capturas/records/\(r.id)",
                                          cuerpo: Cambios(sesion: sesion, parcela: parcela, notas: notas), exito: "Cambios guardados") {
                            await m.cargarFotos()
                        }
                    }
                }
                .disabled(m.token == nil)
                LabeledContent("Tomada", value: fechaLocal(r.created))
                LabeledContent("Secuencia", value: "\(Int(r.secuencia ?? 0))")
                LabeledContent("Dispositivo", value: r.dispositivo ?? "-")
                LabeledContent("ID", value: r.id)
            }
            Section {
                if archivos.isEmpty {
                    HStack { ProgressView(); Text("Preparando fotos para compartir…").foregroundStyle(.secondary) }
                } else {
                    ShareLink(items: archivos) { Label("Compartir o guardar en Fotos", systemImage: "square.and.arrow.up") }
                }
                Button(role: .destructive) { borrar = true } label: { Label("Borrar de PocketBase", systemImage: "trash") }
                    .disabled(m.token == nil)
            }
        }
        .navigationTitle(r.sesion?.isEmpty == false ? r.sesion! : "Foto")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { sesion = r.sesion ?? ""; parcela = r.parcela ?? ""; notas = r.notas ?? "" }
        .task {
            archivos = await m.descargar(r)
            if let rgb = archivos.first(where: { $0.lastPathComponent.hasSuffix("_rgb.jpg") }),
               let img = UIImage(contentsOfFile: rgb.path) {
                analisis = await Task.detached(priority: .userInitiated) { AnalisisVARI.calcular(img) }.value
            }
            analizado = true
        }
        .confirmationDialog("¿Borrar este par de fotos de PocketBase?", isPresented: $borrar, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                Task {
                    if await m.accion("DELETE", "/api/collections/capturas/records/\(r.id)", exito: "Foto borrada") {
                        await m.cargarFotos()
                        cerrar()
                    }
                }
            }
        } message: {
            Text("La copia que queda en la Pi (pestaña Almacenamiento) no se borra.")
        }
    }
}

private struct FotoGrande: View {
    let url: URL?
    let etiqueta: String

    var body: some View {
        AsyncImage(url: url) { img in
            img.resizable().scaledToFit()
        } placeholder: {
            ZStack { Color.white.opacity(0.06); ProgressView() }.aspectRatio(4 / 3, contentMode: .fit)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topLeading) {
            Text(etiqueta).font(.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.6), in: Capsule()).padding(6)
        }
        .accessibilityLabel("Foto \(etiqueta)")
    }
}

struct TomarFotoView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var cerrar
    @State private var sesion = ""
    @State private var parcela = ""
    @State private var notas = ""
    @State private var pares = 1
    @State private var cada = 5.0
    @State private var enviando = false

    private struct Captura: Encodable { let sesion: String; let parcela: String; let notas: String; let pares: Int; let cada: Double }

    var body: some View {
        NavigationStack {
            Form {
                Section("Datos de la toma") {
                    TextField("Sesión (vacío = fecha y hora)", text: $sesion)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Parcela", text: $parcela)
                    TextField("Notas", text: $notas)
                }
                Section {
                    Stepper("Pares RGB/IR: \(pares)", value: $pares, in: 1...50)
                    Stepper("Cada \(Int(cada)) s entre pares", value: $cada, in: 0...3600, step: 5)
                } header: {
                    Text("Captura")
                } footer: {
                    Text("Cada par es una foto RGB y una infrarroja (mueve el filtro IR-Cut). Se suben a PocketBase y queda copia en la Pi.")
                }
            }
            .navigationTitle("Tomar foto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tomar") {
                        enviando = true
                        Task {
                            let ok = await m.accion("POST", "/api/ndvicam/capturar",
                                                    cuerpo: Captura(sesion: sesion, parcela: parcela, notas: notas, pares: pares, cada: cada),
                                                    exito: "Tomando fotos, aparecen en unos segundos…")
                            enviando = false
                            if ok { cerrar() }
                        }
                    }
                    .disabled(enviando)
                }
            }
            .onAppear { if let c = m.ajustes?.camara { pares = c.pares; cada = c.cada } }
        }
    }
}

// MARK: - Ajustes

private enum AccionSistema: String, Identifiable {
    case reiniciar_pocketbase, reiniciar, apagar
    var id: String { rawValue }
    var pregunta: String {
        switch self {
        case .reiniciar_pocketbase: return "¿Reiniciar PocketBase? La app pierde conexión ~1 minuto."
        case .reiniciar: return "¿Reiniciar la Raspberry Pi? Tarda ~1 minuto en volver."
        case .apagar: return "¿Apagar la Raspberry Pi? Para prenderla hay que desconectar y conectar la corriente."
        }
    }
    var boton: String {
        switch self {
        case .reiniciar_pocketbase: return "Reiniciar PocketBase"
        case .reiniciar: return "Reiniciar la Pi"
        case .apagar: return "Apagar la Pi"
        }
    }
}

struct AjustesView: View {
    @EnvironmentObject var m: Monitor
    @State private var confirmar: AccionSistema?

    var body: some View {
        NavigationStack {
            if m.token == nil {
                ConexionView()
            } else {
                Form {
                    Section("Conexión") {
                        NavigationLink { ConexionView() } label: { LabeledContent("Cuenta", value: m.estado) }
                    }
                    Section("Estado de la Pi") {
                        if let s = m.ajustes?.sistema {
                            fila("Nombre", s["nombre"])
                            fila("IP", s["ip"])
                            fila("Red Wi-Fi", s["red"].map { "\($0)  (\(s["rssi"] ?? "?") dBm)" })
                            fila("Temperatura", s["temp"])
                            fila("Cámara", s["camara"])
                            fila("Tarjeta SD", s["disco"])
                            fila("Memoria", s["memoria"])
                            fila("Encendida", s["encendida"])
                            fila("Zona horaria", s["zona"])
                            fila("Hora de la Pi", s["hora"])
                        } else {
                            HStack { ProgressView(); Text("Leyendo la Pi…").foregroundStyle(.secondary) }
                        }
                    }
                    Section("Configuración") {
                        NavigationLink { CamaraAjustesView() } label: { Label("Cámara y captura", systemImage: "camera.aperture") }
                        NavigationLink { ProgramasView() } label: { Label("Tomas programadas", systemImage: "calendar.badge.clock") }
                        NavigationLink { WifiView() } label: { Label("Red Wi-Fi", systemImage: "wifi") }
                        NavigationLink { HoraNombreView() } label: { Label("Hora y nombre", systemImage: "clock") }
                    }
                    Section("Sistema") {
                        Button { confirmar = .reiniciar_pocketbase } label: { Label("Reiniciar PocketBase", systemImage: "arrow.clockwise") }
                        Button { confirmar = .reiniciar } label: { Label("Reiniciar la Pi", systemImage: "restart") }
                        Button(role: .destructive) { confirmar = .apagar } label: { Label("Apagar la Pi", systemImage: "power") }
                    }
                }
                .navigationTitle("Ajustes de la Pi")
                .refreshable { await m.cargarAjustes() }
                .task { await m.cargarAjustes() }
                .confirmationDialog(confirmar?.pregunta ?? "", isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } }),
                                    titleVisibility: .visible, presenting: confirmar) { a in
                    Button(a.boton, role: .destructive) {
                        Task { await m.accion("POST", "/api/ndvicam/sistema", cuerpo: ["accion": a.rawValue], exito: "Listo: \(a.boton.lowercased())") }
                    }
                }
            }
        }
    }

    private func fila(_ titulo: String, _ valor: String?) -> some View {
        LabeledContent(titulo, value: valor?.isEmpty == false ? valor! : "-")
    }
}

struct CamaraAjustesView: View {
    @EnvironmentObject var m: Monitor
    @State private var c: CamaraAjustes?

    var body: some View {
        Form {
            if let c = Binding($c) {
                Section {
                    Picker("Resolución", selection: Binding(
                        get: { "\(c.wrappedValue.ancho)x\(c.wrappedValue.alto)" },
                        set: { v in
                            let p = v.split(separator: "x").compactMap { Int($0) }
                            if p.count == 2 { c.wrappedValue.ancho = p[0]; c.wrappedValue.alto = p[1] }
                        })) {
                        ForEach(m.ajustes?.resoluciones ?? [], id: \.self) { r in Text("\(r[0]) × \(r[1])").tag("\(r[0])x\(r[1])") }
                    }
                    Stepper("Calidad JPEG: \(c.wrappedValue.calidad)", value: c.calidad, in: 10...100, step: 5)
                    Picker("Rotación", selection: c.rotacion) {
                        ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Foto")
                }
                Section {
                    Stepper("Pares por toma: \(c.wrappedValue.pares)", value: c.pares, in: 1...50)
                    Stepper("Segundos entre pares: \(Int(c.wrappedValue.cada))", value: c.cada, in: 0...3600, step: 1)
                    Stepper(String(format: "Espera del filtro: %.1f s", c.wrappedValue.espera_filtro), value: c.espera_filtro, in: 0.3...5, step: 0.1)
                    Toggle("Invertir filtro IR-Cut", isOn: c.invertir_filtro)
                } header: {
                    Text("Captura")
                } footer: {
                    Text("Se usan en capturar, camara -t now, el botón Tomar foto y las tomas programadas. Invertir sirve si el RGB y el IR salen al revés.")
                }
                Section {
                    Button("Guardar en la Pi") {
                        Task {
                            if await m.accion("POST", "/api/ndvicam/ajustes/camara", cuerpo: c.wrappedValue, exito: "Ajustes de cámara guardados") {
                                await m.cargarAjustes()
                            }
                        }
                    }
                    .disabled(c.wrappedValue == m.ajustes?.camara)
                }
            } else {
                HStack { ProgressView(); Text("Leyendo la Pi…").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Cámara y captura")
        .task {
            if m.ajustes == nil { await m.cargarAjustes() }
            c = m.ajustes?.camara
        }
    }
}

struct ProgramasView: View {
    @EnvironmentObject var m: Monitor
    @State private var nuevo = false

    var body: some View {
        List {
            Section {
                NavigationLink { SecuenciaPruebaView() } label: {
                    Label("Secuencia de prueba (en segundos)", systemImage: "timer")
                }
            } footer: {
                Text("Para pruebas: toma varias fotos seguidas, sin esperar minutos. Los programas de abajo se repiten cada cierto número de minutos.")
            }
            if m.programas.isEmpty {
                Text("No hay tomas programadas. Toca + para crear una.").foregroundStyle(.secondary)
            }
            ForEach(m.programas) { p in
                Toggle(isOn: Binding(get: { p.activo ?? false }, set: { v in
                    Task {
                        if await m.accion("PATCH", "/api/collections/programas/records/\(p.id)", cuerpo: ["activo": v],
                                          exito: v ? "Programa activado" : "Programa pausado") {
                            await m.cargarProgramas()
                        }
                    }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.nombre.isEmpty ? (p.sesion ?? "Programa") : p.nombre)
                        Text(detalle(p)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { indices in
                let ids = indices.map { m.programas[$0].id }
                Task {
                    for id in ids { await m.accion("DELETE", "/api/collections/programas/records/\(id)", exito: "Programa borrado") }
                    await m.cargarProgramas()
                }
            }
        }
        .navigationTitle("Tomas programadas")
        .toolbar {
            Button { nuevo = true } label: { Image(systemName: "plus") }.accessibilityLabel("Nueva toma programada")
        }
        .task { await m.cargarProgramas() }
        .refreshable { await m.cargarProgramas() }
        .sheet(isPresented: $nuevo) { NuevoProgramaView() }
    }

    private func detalle(_ p: Programa) -> String {
        let ultima = (p.ultima_ts ?? 0) > 0
            ? Date(timeIntervalSince1970: p.ultima_ts!).formatted(date: .abbreviated, time: .shortened) : "nunca"
        return "Cada \(Int(p.cada_min ?? 0)) min · \(Int(p.pares ?? 1)) par(es) · última: \(ultima)"
    }
}

/// Una sola tanda de pares cada pocos segundos, para ver en vivo cómo aparecen en la carpeta de la Pi.
struct SecuenciaPruebaView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var cerrar
    @State private var sesion = "prueba-" + Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)).replacingOccurrences(of: ":", with: "")
    @State private var pares = 5
    @State private var cada = 5

    private struct Captura: Encodable { let sesion: String; let parcela: String; let notas: String; let pares: Int; let cada: Int }

    /// Cada par tarda unos 7 s (mover el filtro dos veces, dos fotos y subirlas) más la espera.
    private var total: Int { pares * 7 + (pares - 1) * cada }

    var body: some View {
        Form {
            Section("Secuencia") {
                TextField("Sesión", text: $sesion).textInputAutocapitalization(.never).autocorrectionDisabled()
                Stepper("Pares RGB/IR: \(pares)", value: $pares, in: 1...50)
                Stepper("Espera entre pares: \(cada) s", value: $cada, in: 0...60)
            }
            Section {
                Button("Iniciar secuencia") {
                    Task {
                        let c = Captura(sesion: sesion, parcela: "", notas: "Secuencia de prueba", pares: pares, cada: cada)
                        if await m.accion("POST", "/api/ndvicam/capturar", cuerpo: c, exito: "Secuencia iniciada en la Pi") { cerrar() }
                    }
                }
                .frame(minHeight: 44)
            } footer: {
                Text("Durará cerca de \(total) s. Cada par crea una carpeta nueva en ~/Desktop/NDVIPhotos/capturas de la Pi.")
            }
        }
        .navigationTitle("Secuencia de prueba")
    }
}

struct NuevoProgramaView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.dismiss) private var cerrar
    @State private var nombre = ""
    @State private var sesion = ""
    @State private var parcela = ""
    @State private var cadaMin = 30
    @State private var pares = 1
    @State private var cadaSeg = 5
    @State private var activo = true

    private struct Nuevo: Encodable {
        let nombre: String, sesion: String, parcela: String
        let cada_min: Int, pares: Int, cada_seg: Int, activo: Bool, ultima_ts: Int
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Programa") {
                    TextField("Nombre (ej. Monitoreo lote 2)", text: $nombre)
                    TextField("Sesión", text: $sesion).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Parcela", text: $parcela)
                }
                Section {
                    Stepper("Cada \(cadaMin) min", value: $cadaMin, in: 1...1440)
                    Stepper("Pares por toma: \(pares)", value: $pares, in: 1...50)
                    Stepper("Segundos entre pares: \(cadaSeg)", value: $cadaSeg, in: 0...3600, step: 5)
                    Toggle("Activo", isOn: $activo)
                } header: {
                    Text("Frecuencia")
                } footer: {
                    Text("La Pi revisa cada minuto y toma las fotos cuando le toca, aunque la app esté cerrada.")
                }
            }
            .navigationTitle("Nueva toma programada")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear") {
                        Task {
                            let p = Nuevo(nombre: nombre, sesion: sesion, parcela: parcela, cada_min: cadaMin, pares: pares,
                                          cada_seg: cadaSeg, activo: activo, ultima_ts: 0)
                            if await m.accion("POST", "/api/collections/programas/records", cuerpo: p, exito: "Programa creado") {
                                await m.cargarProgramas()
                                cerrar()
                            }
                        }
                    }
                    .disabled(nombre.isEmpty && sesion.isEmpty)
                }
            }
        }
    }
}

struct WifiView: View {
    @EnvironmentObject var m: Monitor
    @State private var cercanas: [RedCercana] = []
    @State private var buscando = false
    @State private var elegida = ""
    @State private var clave = ""
    @State private var pedirClave = false
    @State private var oculta = false

    var body: some View {
        List {
            Section {
                LabeledContent("Conectada a", value: m.ajustes?.sistema["red"] ?? "-")
            } footer: {
                Text("Agregar una red no cambia la conexión actual: la Pi la usa cuando no encuentre otra conocida. \(redProtegida) (hotspot del iPhone) está protegida y no se puede borrar.")
            }
            Section("Redes guardadas") {
                ForEach(m.ajustes?.redes ?? []) { r in
                    HStack {
                        Text(r.ssid)
                        Spacer()
                        if r.actual { Text("conectada").font(.caption).foregroundStyle(verde) }
                        if r.protegida { Image(systemName: "lock.fill").foregroundStyle(.secondary).accessibilityLabel("protegida") }
                    }
                    .deleteDisabled(r.protegida || r.actual)
                }
                .onDelete { indices in
                    let redes = indices.map { (m.ajustes?.redes ?? [])[$0] }
                    Task {
                        for r in redes { await m.accion("DELETE", "/api/ndvicam/wifi/\(r.id)", exito: "Red \(r.ssid) borrada") }
                        await m.cargarAjustes()
                    }
                }
            }
            Section("Redes cercanas") {
                Button {
                    Task { buscando = true; cercanas = await m.escanearRedes(); buscando = false }
                } label: {
                    HStack {
                        Label("Buscar redes", systemImage: "antenna.radiowaves.left.and.right")
                        if buscando { Spacer(); ProgressView() }
                    }
                }
                .disabled(buscando)
                ForEach(cercanas) { r in
                    let guardada = m.ajustes?.redes.contains { $0.ssid == r.ssid } == true
                    Button { elegida = r.ssid; clave = ""; pedirClave = true } label: {
                        HStack {
                            Text(r.ssid).foregroundStyle(guardada ? .secondary : .primary)
                            Spacer()
                            if guardada { Text("guardada").font(.caption).foregroundStyle(.secondary) }
                            if r.segura { Image(systemName: "lock").foregroundStyle(.secondary) }
                            Text("\(r.senal) dBm").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .disabled(guardada)
                }
                Button("Agregar red oculta…") { elegida = ""; clave = ""; oculta = true }
            }
        }
        .navigationTitle("Red Wi-Fi")
        .task { await m.cargarAjustes() }
        .alert("Agregar \(elegida)", isPresented: $pedirClave) {
            SecureField("Contraseña (vacía si es abierta)", text: $clave)
            Button("Agregar") { agregar(elegida) }
            Button("Cancelar", role: .cancel) { clave = "" }
        }
        .alert("Red oculta", isPresented: $oculta) {
            TextField("Nombre de la red", text: $elegida).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Contraseña", text: $clave)
            Button("Agregar") { agregar(elegida) }
            Button("Cancelar", role: .cancel) { clave = "" }
        }
    }

    private var redProtegida: String { m.ajustes?.redes.first { $0.protegida }?.ssid ?? "ITTJ" }

    private func agregar(_ ssid: String) {
        let c = clave
        clave = ""
        Task {
            if await m.accion("POST", "/api/ndvicam/wifi", cuerpo: ["ssid": ssid, "clave": c], exito: "Red \(ssid) guardada en la Pi") {
                await m.cargarAjustes()
            }
        }
    }
}

struct HoraNombreView: View {
    @EnvironmentObject var m: Monitor
    @State private var zona = ""
    @State private var nombre = ""

    var body: some View {
        Form {
            Section {
                Picker("Zona horaria", selection: $zona) {
                    ForEach(opciones, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                }
                LabeledContent("Hora de la Pi", value: m.ajustes?.sistema["hora"] ?? "-")
                Button("Guardar zona horaria") {
                    Task {
                        if await m.accion("POST", "/api/ndvicam/ajustes/zona", cuerpo: ["zona": zona], exito: "Zona horaria cambiada") {
                            await m.cargarAjustes()
                        }
                    }
                }
                .disabled(zona.isEmpty || zona == m.ajustes?.sistema["zona"])
            } header: {
                Text("Hora")
            } footer: {
                Text("Para el centro de México usa America/Mexico_City.")
            }
            Section {
                TextField("Nombre", text: $nombre).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Guardar nombre") {
                    Task {
                        if await m.accion("POST", "/api/ndvicam/ajustes/nombre", cuerpo: ["nombre": nombre], exito: "Nombre cambiado") {
                            await m.cargarAjustes()
                        }
                    }
                }
                .disabled(nombre.isEmpty || nombre == m.ajustes?.sistema["nombre"])
            } header: {
                Text("Nombre del dispositivo")
            } footer: {
                Text("Es el \"dispositivo\" que se guarda en cada captura y el que sale en el prompt pi@nombre. Minúsculas, números y guiones.")
            }
        }
        .navigationTitle("Hora y nombre")
        .task {
            if m.ajustes == nil { await m.cargarAjustes() }
            zona = m.ajustes?.sistema["zona"] ?? ""
            nombre = m.ajustes?.sistema["nombre"] ?? ""
        }
    }

    private var opciones: [String] {
        var z = zonasMexico
        if let actual = m.ajustes?.sistema["zona"], !actual.isEmpty, !z.contains(actual) { z.insert(actual, at: 0) }
        return z
    }
}

// MARK: - Aviso flotante con el resultado de cada acción

struct AvisoFlotante: View {
    @EnvironmentObject var m: Monitor

    var body: some View {
        if let a = m.aviso {
            Label(a.texto, systemImage: a.error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(a.error ? .black : .white)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(a.error ? amarillo : verde.opacity(0.9), in: Capsule())
                .padding(.horizontal, 16).padding(.bottom, 64)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { m.aviso = nil }
                .accessibilityAddTraits(.isStaticText)
        }
    }
}
