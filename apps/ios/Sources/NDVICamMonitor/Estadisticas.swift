import SwiftUI
import Charts
import UIKit

// Pestaña Estadísticas: cómo va la salud de las plantas, en palabras simples.
// Calcula el VARI de la foto a color de cada captura de la Pi (miniatura de 640x480) en el teléfono
// y lo compara con dos fotos de referencia que vienen dentro de la app. No cambia nada en la Pi.

struct PuntoVARI: Identifiable {
    let id: String
    let fecha: Date
    let grupo: String          // la parcela; si no tiene, la sesión
    let promedio: Double       // VARI promedio de la vegetación
    let vegetacion: Double     // % de la foto que es planta
    let revisar: Double        // % de la vegetación bajo el umbral
    var sano: Double { 100 - revisar }
    var conPlantas: Bool { vegetacion >= 5 }
}

struct Referencia: Identifiable {
    let id: String
    let titulo: String
    let imagen: UIImage
    let sano: Double
}

/// "2026-10-20 18:26:34.857Z" (UTC de PocketBase) -> Date.
func fechaPB(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s.replacingOccurrences(of: " ", with: "T"))
}

@MainActor
final class Estadisticas: ObservableObject {
    @Published private(set) var puntos: [PuntoVARI] = []
    @Published private(set) var referencias: [Referencia] = []
    @Published private(set) var cargando = false
    @Published private(set) var progreso = 0
    @Published private(set) var total = 0
    @Published var error: String?
    private var cache: [String: PuntoVARI] = [:]   // una foto ya analizada no se vuelve a calcular

    // ponytail: solo las últimas 60 capturas; paginar si el historial crece mucho.
    func cargar(_ m: Monitor) async {
        guard !cargando else { return }
        cargando = true
        error = nil
        defer { cargando = false }
        await cargarReferencias()
        do {
            let d = try await m.pedir("GET", "/api/collections/capturas/records?sort=-created&perPage=60")
            let regs = try JSONDecoder().decode(ListaRegistros.self, from: d).items
            total = regs.count
            progreso = 0
            var nuevos: [PuntoVARI] = []
            for r in regs {
                progreso += 1
                if let p = cache[r.id] { nuevos.append(p); continue }
                guard let url = m.urlFoto(r, r.img_rgb), let fecha = fechaPB(r.created),
                      let res = try? await URLSession.shared.data(from: url), let img = UIImage(data: res.0),
                      let a = await Task.detached(priority: .userInitiated, operation: { AnalisisVARI.calcular(img, lado: 320) }).value
                else { continue }
                let grupo = [r.parcela, r.sesion].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                    .first { !$0.isEmpty && $0 != "-" } ?? "Sin parcela"
                let p = PuntoVARI(id: r.id, fecha: fecha, grupo: grupo,
                                  promedio: a.promedio, vegetacion: a.vegetacion, revisar: a.revisar)
                cache[r.id] = p
                nuevos.append(p)
            }
            puntos = nuevos.sorted { $0.fecha < $1.fecha }
        } catch {
            self.error = "No se pudieron leer las fotos de la Pi: " + m.texto(error)
        }
    }

    private func cargarReferencias() async {
        guard referencias.isEmpty else { return }
        var lista: [Referencia] = []
        for (id, titulo) in [("sana", "Cultivo sano"), ("estres", "Cultivo con estrés")] {
            guard let url = Bundle.module.url(forResource: id, withExtension: "jpg", subdirectory: "Referencias"),
                  let img = UIImage(contentsOfFile: url.path),
                  let a = await Task.detached(priority: .userInitiated, operation: { AnalisisVARI.calcular(img, lado: 320) }).value
            else { continue }
            lista.append(Referencia(id: id, titulo: titulo, imagen: img, sano: 100 - a.revisar))
        }
        referencias = lista
    }
}

// MARK: - Estado en palabras

enum EstadoPlanta {
    case sana, revisar, sinPlantas

    var color: Color {
        switch self {
        case .sana: return verde
        case .revisar: return amarillo
        case .sinPlantas: return .gray
        }
    }
    var icono: String {
        switch self {
        case .sana: return "leaf.fill"
        case .revisar: return "exclamationmark.triangle.fill"
        case .sinPlantas: return "eye.slash.fill"
        }
    }
    var titulo: String {
        switch self {
        case .sana: return "Tus plantas se ven sanas"
        case .revisar: return "Revisa esta zona"
        case .sinPlantas: return "No se ven plantas"
        }
    }
}

/// La última foto contra las anteriores del mismo grupo.
/// Se pide revisar si menos de la mitad de la planta se ve sana, o si la parte sana bajó 15 puntos o más.
struct Resumen {
    let ultima: PuntoVARI
    let previo: Double?        // % sano promedio de las 5 fotos anteriores con plantas

    init?(_ serie: [PuntoVARI]) {
        guard let u = serie.last else { return nil }
        ultima = u
        let previas = serie.dropLast().filter(\.conPlantas).suffix(5)
        previo = previas.isEmpty ? nil : previas.map(\.sano).reduce(0, +) / Double(previas.count)
    }

    var diferencia: Double? { previo.map { ultima.sano - $0 } }

    var estado: EstadoPlanta {
        if !ultima.conPlantas { return .sinPlantas }
        if ultima.sano < 50 { return .revisar }
        if let d = diferencia, d <= -15 { return .revisar }
        return .sana
    }

    var detalle: String {
        switch estado {
        case .sinPlantas: return "La última foto casi no tiene plantas. Apunta la cámara al cultivo."
        case .revisar:
            if let p = previo, let d = diferencia, d <= -15 {
                return "La parte sana bajó de \(Int(p.rounded()))% a \(Int(ultima.sano.rounded()))%."
            }
            return "Menos de la mitad de la planta se ve sana."
        case .sana: return "La mayor parte de la planta se ve verde y vigorosa."
        }
    }

    var tendencia: (icono: String, texto: String) {
        guard ultima.conPlantas, let d = diferencia else { return ("circle.dashed", "Aún no hay fotos anteriores para comparar.") }
        let n = Int(abs(d).rounded())
        if d >= 5 { return ("arrow.up.right", "Mejoró \(n) puntos contra los días anteriores.") }
        if d <= -5 { return ("arrow.down.right", "Bajó \(n) puntos contra los días anteriores.") }
        return ("arrow.right", "Igual que los días anteriores.")
    }
}

// MARK: - Pantalla

struct EstadisticasView: View {
    @EnvironmentObject var m: Monitor
    @StateObject private var e = Estadisticas()
    @State private var grupo = "Todas"

    private var grupos: [String] { ["Todas"] + Set(e.puntos.map(\.grupo)).sorted() }
    private var serie: [PuntoVARI] { grupo == "Todas" ? e.puntos : e.puntos.filter { $0.grupo == grupo } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if grupos.count > 2 { chips }
                    if e.cargando {
                        HStack { ProgressView(); Text("Revisando fotos \(e.progreso) de \(e.total)…").foregroundStyle(.secondary) }
                    }
                    if let err = e.error { Text(err).font(.footnote).foregroundStyle(amarillo) }
                    if let r = Resumen(serie) {
                        estado(r)
                        if r.ultima.conPlantas { referencias(r.ultima.sano) }
                        grafica
                        historial
                        tecnico(r)
                    } else if !e.cargando {
                        ContentUnavailableView("Sin fotos todavía", systemImage: "leaf",
                                               description: Text("Cuando la Pi tome fotos, aquí verás cómo va la salud de tus plantas."))
                        referencias(nil)
                    }
                }
                .padding(16)
            }
            .background(fondo)
            .navigationTitle("Estadísticas")
            .refreshable { await e.cargar(m) }
            .task { await e.cargar(m) }
            .onChange(of: m.totalPB) { _, _ in Task { await e.cargar(m) } }
        }
    }

    // Parcelas como botones, en lugar de un menú.
    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(grupos, id: \.self) { g in
                    Button(g) { grupo = g }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(grupo == g ? verde : carta, in: Capsule())
                        .foregroundStyle(grupo == g ? .black : .white)
                }
            }
        }
    }

    // Tarjeta principal: semáforo, porcentaje sano y tendencia.
    private func estado(_ r: Resumen) -> some View {
        let est = r.estado
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                anillo(r.ultima.conPlantas ? r.ultima.sano : nil, color: est.color)
                VStack(alignment: .leading, spacing: 6) {
                    Label(est.titulo, systemImage: est.icono)
                        .font(.title3.bold()).foregroundStyle(est.color)
                    Text(r.detalle).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    Text("Última foto: \(r.ultima.fecha.formatted(date: .abbreviated, time: .shortened)) · \(r.ultima.grupo)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            let t = r.tendencia
            Label(t.texto, systemImage: t.icono)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(16)
        .background(LinearGradient(colors: [est.color.opacity(0.22), carta], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private func anillo(_ valor: Double?, color: Color) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 12)
            Circle().trim(from: 0, to: (valor ?? 0) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(valor.map { "\(Int($0.rounded()))%" } ?? "—").font(.title2.bold()).foregroundStyle(.white)
                Text("sana").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(width: 92, height: 92)
    }

    // Tu cultivo junto a las dos fotos de referencia.
    private func referencias(_ tuyo: Double?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compara con las referencias").font(.headline).foregroundStyle(.white)
            HStack(spacing: 10) {
                ForEach(e.referencias) { ref in
                    VStack(alignment: .leading, spacing: 6) {
                        Image(uiImage: ref.imagen).resizable().scaledToFill()
                            .frame(height: 96).frame(maxWidth: .infinity).clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel(ref.titulo)
                        Text(ref.titulo).font(.caption.bold()).foregroundStyle(.white)
                        Text("\(Int(ref.sano.rounded()))% sana").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let tuyo {
                barra("Tu cultivo", tuyo, verde)
            }
            ForEach(e.referencias) { ref in
                barra(ref.titulo, ref.sano, ref.id == "sana" ? verde.opacity(0.5) : amarillo.opacity(0.7))
            }
        }
        .padding(16)
        .background(carta, in: RoundedRectangle(cornerRadius: 20))
    }

    private func barra(_ titulo: String, _ valor: Double, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Text(titulo).font(.caption).foregroundStyle(.white).frame(width: 110, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(color).frame(width: g.size.width * max(0.02, min(1, valor / 100)))
                }
            }
            .frame(height: 10)
            Text("\(Int(valor.rounded()))%").font(.caption.monospacedDigit().bold()).foregroundStyle(.white).frame(width: 40, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var grafica: some View {
        let datos = serie.filter(\.conPlantas)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Planta sana a lo largo del tiempo").font(.headline).foregroundStyle(.white)
            if datos.count < 2 {
                Text("Con dos o más fotos aquí verás si tus plantas mejoran o empeoran.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart(datos) { p in
                    AreaMark(x: .value("Fecha", p.fecha), y: .value("Sana", p.sano))
                        .foregroundStyle(LinearGradient(colors: [verde.opacity(0.35), verde.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Fecha", p.fecha), y: .value("Sana", p.sano))
                        .foregroundStyle(verde).lineStyle(StrokeStyle(lineWidth: 3))
                    PointMark(x: .value("Fecha", p.fecha), y: .value("Sana", p.sano))
                        .foregroundStyle(p.sano < 50 ? amarillo : verde)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(values: [0, 50, 100]) { v in
                    AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") }
                } }
                .frame(height: 180)
            }
        }
        .padding(16)
        .background(carta, in: RoundedRectangle(cornerRadius: 20))
    }

    private var historial: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Últimas fotos").font(.headline).foregroundStyle(.white)
            ForEach(serie.suffix(8).reversed()) { p in
                let est: EstadoPlanta = !p.conPlantas ? .sinPlantas : p.sano < 50 ? .revisar : .sana
                HStack(spacing: 12) {
                    Image(systemName: est.icono).foregroundStyle(est.color).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.fecha.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.white)
                        Text(p.grupo).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(p.conPlantas ? "\(Int(p.sano.rounded()))% sana" : "sin plantas")
                        .font(.subheadline.bold()).foregroundStyle(est.color)
                }
            }
        }
        .padding(16)
        .background(carta, in: RoundedRectangle(cornerRadius: 20))
    }

    // Lo técnico queda escondido: solo lo abre quien lo necesita.
    private func tecnico(_ r: Resumen) -> some View {
        DisclosureGroup("Ver datos técnicos") {
            VStack(alignment: .leading, spacing: 10) {
                fila("VARI de la última foto", String(format: "%.2f", r.ultima.promedio))
                fila("Planta en la foto", String(format: "%.0f%%", r.ultima.vegetacion))
                fila("Planta sana", String(format: "%.0f%%", r.ultima.sano))
                fila("Promedio sano anterior", r.previo.map { String(format: "%.0f%%", $0) } ?? "—")
                Divider().overlay(.white.opacity(0.1))
                termino("Planta sana", "De lo que es planta, la parte que se ve verde y vigorosa (VARI de 0.10 o más).")
                termino("Planta en la foto", "Qué parte de la imagen es planta. Suelo, macetas, paredes y cielo no cuentan.")
                termino("VARI", "Índice de verdor de la foto a color: (verde − rojo) / (verde + rojo − azul). Va de −1 a 1; en plantas suele quedar entre −0.1 y 0.3.")
                termino("Valores raros", "VARI negativo: hojas secas, frutos rojos o tierra. Planta 0%: la foto no tiene plantas (una pared o una mano). Saltos grandes: cambió la luz; toma las fotos siempre a la misma hora.")
            }
            .padding(.top, 10)
        }
        .tint(.white)
        .foregroundStyle(.white)
        .padding(16)
        .background(carta, in: RoundedRectangle(cornerRadius: 20))
    }

    private func fila(_ t: String, _ v: String) -> some View {
        HStack { Text(t).foregroundStyle(.white.opacity(0.85)); Spacer(); Text(v).bold().foregroundStyle(.white) }.font(.subheadline)
    }

    private func termino(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.subheadline.bold()).foregroundStyle(.white)
            Text(d).font(.footnote).foregroundStyle(.white.opacity(0.75))
        }
    }
}
