import SwiftUI

let verde = Color(red: 0.13, green: 0.77, blue: 0.37)        // #22C55E
let fondo = Color(red: 0.04, green: 0.08, blue: 0.06)        // #0B1410
let carta = Color(red: 0.07, green: 0.13, blue: 0.10)        // #12201A
let terminal = Color(red: 0.02, green: 0.035, blue: 0.024)
let textoTerminal = Color(red: 0.73, green: 0.96, blue: 0.78)
let amarillo = Color(red: 0.92, green: 0.70, blue: 0.03)

private func hora(_ d: Date) -> String { d.formatted(date: .omitted, time: .standard) }

// MARK: - Raíz: pestañas en iPhone, las 3 ventanas a la vez en iPad

struct ContentView: View {
    @EnvironmentObject var m: Monitor
    @Environment(\.horizontalSizeClass) private var ancho
    @Environment(\.scenePhase) private var fase

    var body: some View {
        Group {
            if ancho == .regular {
                // iPad: las 3 ventanas juntas en una pestaña, más Fotos y Ajustes.
                TabView {
                    VStack(spacing: 12) {
                        ConexionBarra()
                        HStack(spacing: 12) { ComandoView(); AlmacenView() }
                        PocketBaseView()
                    }
                    .padding(12)
                    .background(fondo)
                    .tabItem { Label("Monitor", systemImage: "rectangle.split.3x1") }
                    FotosView().tabItem { Label("Fotos", systemImage: "photo.on.rectangle") }
                    EstadisticasView().tabItem { Label("Estadísticas", systemImage: "chart.xyaxis.line") }
                    AnalisisView().tabItem { Label("Análisis", systemImage: "leaf") }
                    AjustesView().tabItem { Label("Ajustes", systemImage: "gearshape") }
                }
            } else {
                // La conexión vive en Ajustes: sin sesión, esa pestaña muestra el login.
                TabView {
                    // iPhone muestra 4 pestañas y el resto va en "Más": Análisis, Almacén y PocketBase quedan ahí.
                    FotosView()
                        .tabItem { Label("Fotos", systemImage: "photo.on.rectangle") }
                    EstadisticasView()
                        .tabItem { Label("Estadísticas", systemImage: "chart.xyaxis.line") }
                    ComandoView().padding(12).background(fondo)
                        .tabItem { Label("Comando", systemImage: "terminal") }
                    AjustesView()
                        .tabItem { Label("Ajustes", systemImage: "gearshape") }
                    AnalisisView()
                        .tabItem { Label("Análisis", systemImage: "leaf") }
                    AlmacenView().padding(12).background(fondo)
                        .tabItem { Label("Almacén", systemImage: "internaldrive") }
                    PocketBaseView().padding(12).background(fondo)
                        .tabItem { Label("PocketBase", systemImage: "cylinder.split.1x2") }
                }
            }
        }
        .overlay(alignment: .bottom) { AvisoFlotante().animation(.snappy, value: m.aviso) }
        .tint(verde)
        .onAppear { m.iniciar() }
        .onChange(of: fase) { _, nueva in nueva == .active ? m.iniciar() : m.detener() }
    }
}

// MARK: - Marco común de cada "ventana"

struct Ventana<Contenido: View>: View {
    let titulo: String
    var aviso: String? = nil
    var avisoHasta: Date = .distantPast
    @ViewBuilder var contenido: () -> Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(titulo).font(.headline).foregroundStyle(.white)
                Spacer()
                // TimelineView vuelve a evaluar el aviso cada segundo para que se apague solo.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    if let aviso, ctx.date < avisoHasta {
                        Text(aviso).font(.caption.bold()).foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(amarillo, in: Capsule())
                            .accessibilityLabel(aviso.replacingOccurrences(of: "<< ", with: ""))
                    }
                }
            }
            contenido()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(10)
                .background(terminal, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(12)
        .background(carta, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08)))
    }
}

private struct Linea: View {
    let texto: String
    var color: Color = textoTerminal
    var body: some View {
        Text(texto.isEmpty ? " " : texto)
            .font(.system(.footnote, design: .monospaced))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}

// MARK: - Conexión

struct ConexionView: View {
    @EnvironmentObject var m: Monitor
    @State private var clave = ""
    @State private var conectando = false

    var body: some View {
        Form {
            Section("Raspberry Pi") {
                TextField("http://172.20.10.14:8090", text: $m.servidor)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("En el hotspot ITTJ la Pi es 172.20.10.14. También sirve un link https de trycloudflare.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Cuenta de superusuario de PocketBase") {
                TextField("Correo", text: $m.correo)
                    .keyboardType(.emailAddress).textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Contraseña", text: $clave).textContentType(.password)
                Button {
                    conectando = true
                    Task { await m.conectar(clave: clave); clave = ""; conectando = false }
                } label: {
                    HStack { if conectando { ProgressView() }; Text("Conectar") }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(conectando || m.correo.isEmpty || clave.isEmpty)
                if m.token != nil {
                    Button("Cerrar sesión", role: .destructive) { m.cerrarSesion() }
                        .frame(minHeight: 44)
                }
            }
            Section("Estado") {
                Text(m.estado)
                Text("Sin sesión solo funciona la pestaña PocketBase.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("NDVICam")
    }
}

/// Versión compacta para iPad (arriba de las 3 ventanas).
struct ConexionBarra: View {
    @EnvironmentObject var m: Monitor
    @State private var clave = ""

    var body: some View {
        HStack(spacing: 10) {
            TextField("Servidor", text: $m.servidor).frame(maxWidth: 260)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Correo de superusuario", text: $m.correo).frame(maxWidth: 260)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("Contraseña", text: $clave).frame(maxWidth: 180)
            Button("Conectar") { Task { await m.conectar(clave: clave); clave = "" } }
                .buttonStyle(.borderedProminent).frame(minHeight: 44)
            Text(m.estado).font(.footnote).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
            Spacer()
        }
        .textFieldStyle(.roundedBorder)
    }
}

// MARK: - Ventana 1: comando

struct ComandoView: View {
    @EnvironmentObject var m: Monitor
    @State private var comando = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        Ventana(titulo: "NDVI-1 · Comando") {
            ScrollViewReader { lector in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(m.salida.enumerated()), id: \.offset) { i, l in
                            Linea(texto: l, color: l.hasPrefix("$") || l.hasPrefix("pi@") ? verde : textoTerminal).id(i)
                        }
                    }
                }
                // Arrastrar la salida hacia abajo o tocarla esconde el teclado.
                .scrollDismissesKeyboard(.interactively)
                .onTapGesture { enfocado = false }
                .onChange(of: m.salida.count) { _, n in withAnimation { lector.scrollTo(n - 1, anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .top) {
            Toggle("Salida idéntica a la Pi", isOn: $m.limpio)
                .font(.subheadline).foregroundStyle(.white)
                .padding(.horizontal, 4).padding(.bottom, 6)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                TextField("Comando de la Pi (capturar, ayuda…)", text: $comando)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.send).focused($enfocado)
                    // Antes se volvía a enfocar el campo después de cada comando y el teclado no se podía cerrar.
                    // Ahora "Enviar" ejecuta y cierra el teclado; se vuelve a abrir tocando el campo.
                    .onSubmit { m.ejecutar(comando); comando = ""; enfocado = false }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                if m.capturando { ProgressView().accessibilityLabel("Ejecutando en la Pi") }
                if enfocado {
                    Button { enfocado = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Ocultar teclado")
                }
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - Ventana 2: almacenamiento de la Pi

struct AlmacenView: View {
    @EnvironmentObject var m: Monitor

    var body: some View {
        Ventana(titulo: "NDVI-2 · Almacenamiento de la Pi", aviso: "<< NUEVO PAR", avisoHasta: m.nuevoParHasta) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    Linea(texto: "ALMACENAMIENTO DE LA PI   \(hora(m.actualizado))", color: .white)
                    if let a = m.almacen {
                        Linea(texto: a.ruta, color: .gray)
                        Linea(texto: "")
                        Linea(texto: "Pares guardados: \(a.pares)   Espacio: \(tamano(a.bytes))")
                        Linea(texto: "")
                        ForEach(a.carpetas) { c in
                            Linea(texto: "[carpeta] \(c.nombre)", color: verde)
                                // Mantener presionado: borrar la copia local de ese par (PocketBase no se toca).
                                .contextMenu {
                                    Button(role: .destructive) {
                                        Task { await m.accion("DELETE", "/api/ndvicam/almacen/\(c.nombre)", exito: "Copia local borrada") }
                                    } label: { Label("Borrar copia en la Pi", systemImage: "trash") }
                                }
                            ForEach(c.archivos) { f in
                                Linea(texto: "   " + f.nombre.padding(toLength: 12, withPad: " ", startingAt: 0) + tamano(f.bytes))
                            }
                        }
                        Linea(texto: "")
                        Linea(texto: "Tarjeta SD: \(a.disco)")
                    }
                    if let e = m.errorAlmacen {
                        Linea(texto: "")
                        Linea(texto: e, color: amarillo)
                    }
                }
            }
        }
    }
}

// MARK: - Ventana 3: PocketBase

struct PocketBaseView: View {
    @EnvironmentObject var m: Monitor

    var body: some View {
        Ventana(titulo: "NDVI-3 · PocketBase", aviso: "<< NUEVO REGISTRO", avisoHasta: m.nuevoRegistroHasta) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    Linea(texto: "POCKETBASE · colección capturas   \(hora(m.actualizado))", color: .white)
                    if let total = m.totalPB { Linea(texto: "Registros en la base: \(total)") }
                    if let e = m.errorPB {
                        Linea(texto: "Sin respuesta de \(m.base) (\(e)), reintentando…", color: amarillo)
                    } else if m.registros.isEmpty, m.totalPB != nil {
                        Linea(texto: "")
                        Linea(texto: "Todavía no hay capturas. Escribe \"capturar\" en la ventana 1.")
                    }
                    ForEach(Array(m.registros.enumerated()), id: \.element.id) { i, r in
                        Linea(texto: "")
                        Linea(texto: "registro \(r.id)   \(String(r.created.prefix(19))) UTC", color: verde)
                        Linea(texto: "  sesion: \(r.sesion ?? "-")   secuencia: \(Int(r.secuencia ?? 0))   dispositivo: \(r.dispositivo ?? "-")")
                        Linea(texto: "  img_rgb: \(r.img_rgb ?? "-")")
                        Linea(texto: "  img_ir:  \(r.img_ir ?? "-")")
                        if i == 0 {
                            Linea(texto: "  archivo en disco: pb_data/storage/\(r.collectionId)/\(r.id)/", color: .gray)
                        }
                        HStack(spacing: 6) {
                            Miniatura(url: m.urlFoto(r, r.img_rgb), etiqueta: "RGB")
                            Miniatura(url: m.urlFoto(r, r.img_ir), etiqueta: "Infrarrojo")
                        }
                        .padding(.top, 4)
                    }
                }
            }
        }
    }
}

struct Miniatura: View {
    let url: URL?
    let etiqueta: String

    var body: some View {
        AsyncImage(url: url) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Color.white.opacity(0.06)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottomLeading) {
            Text(etiqueta).font(.caption2.bold()).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(.black.opacity(0.6), in: Capsule()).padding(6)
        }
        .accessibilityLabel("Foto \(etiqueta)")
    }
}
