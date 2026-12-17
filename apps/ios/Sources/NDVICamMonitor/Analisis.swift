import SwiftUI
import PhotosUI
import _PhotosUI_SwiftUI  // el SDK de xtool no carga solo este "cross-import overlay" (PhotosPicker)
import UIKit

// Pestaña Análisis: índice de luz visible (VARI) de una foto del iPhone, calculado en el propio teléfono.
// No se sube nada a PocketBase ni a ningún servidor.
// El iPhone no capta infrarrojo, así que esto NO es NDVI: es una demostración de cómo se verá el análisis
// cuando la cámara infrarroja de la Pi entregue el NDVI real.

struct ResultadoVARI {
    let original: UIImage
    let mapa: UIImage
    let promedio: Double      // VARI promedio de los píxeles de vegetación
    let vegetacion: Double    // % de la imagen que es vegetación
    let revisar: Double       // % de la vegetación con VARI bajo el umbral
    let fecha = Date()
}

enum AnalisisVARI {
    // ponytail: umbrales fijos de demostración; calibrarlos con la prueba de campo antes de usarlos en serio.
    static let umbralVegetacion = 0.05   // exceso de verde normalizado (ExG) para contar un píxel como planta
    static let umbralRevisar = 0.10      // VARI por debajo de esto se marca "a revisar"

    /// VARI = (G − R) / (G + R − B). Se calcula sobre una copia reducida (lado máximo 600 px) para que sea rápido.
    static func calcular(_ imagen: UIImage, lado: CGFloat = 600) -> ResultadoVARI? {
        let reducida = imagen.reducida(lado: lado)
        guard let cg = reducida.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let espacio = CGColorSpaceCreateDeviceRGB()
        let dibujado = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: espacio, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard dibujado else { return nil }

        var salida = [UInt8](repeating: 255, count: w * h * 4)
        var suma = 0.0, nVeg = 0, nRevisar = 0
        for i in 0..<(w * h) {
            let r = Double(px[i * 4]), g = Double(px[i * 4 + 1]), b = Double(px[i * 4 + 2])
            let total = r + g + b
            let exg = total > 0 ? (2 * g - r - b) / total : 0
            if exg > umbralVegetacion {
                let den = g + r - b
                let vari = den == 0 ? 0 : max(-1, min(1, (g - r) / den))
                nVeg += 1
                suma += vari
                if vari < umbralRevisar { nRevisar += 1 }
                let c = color(vari)
                salida[i * 4] = c.0; salida[i * 4 + 1] = c.1; salida[i * 4 + 2] = c.2
            } else {
                // Lo que no es planta (suelo, maceta, cielo) se pinta en gris oscuro.
                let gris = UInt8(min(255, total / 3 * 0.35))
                salida[i * 4] = gris; salida[i * 4 + 1] = gris; salida[i * 4 + 2] = gris
            }
        }
        guard let proveedor = CGDataProvider(data: Data(salida) as CFData),
              let mapa = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: espacio,
                                 bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: proveedor, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return ResultadoVARI(original: reducida, mapa: UIImage(cgImage: mapa),
                             promedio: nVeg > 0 ? suma / Double(nVeg) : 0,
                             vegetacion: Double(nVeg) / Double(w * h) * 100,
                             revisar: nVeg > 0 ? Double(nRevisar) / Double(nVeg) * 100 : 0)
    }

    /// Rojo (VARI ≤ −0.1) → amarillo (0.1) → verde (≥ 0.3).
    static func color(_ vari: Double) -> (UInt8, UInt8, UInt8) {
        let t = max(0, min(1, (vari + 0.1) / 0.4))
        if t < 0.5 { return (230, UInt8(60 + 340 * t), 40) }
        return (UInt8(230 * (1 - t) * 2), 200, 40)
    }
}

extension UIImage {
    /// Copia con el lado mayor de `lado` píxeles y la orientación corregida (las fotos del iPhone vienen rotadas).
    func reducida(lado: CGFloat) -> UIImage {
        let px = CGSize(width: size.width * scale, height: size.height * scale)
        let factor = min(1, lado / max(px.width, px.height))
        let destino = CGSize(width: (px.width * factor).rounded(), height: (px.height * factor).rounded())
        let formato = UIGraphicsImageRendererFormat.default()
        formato.scale = 1
        return UIGraphicsImageRenderer(size: destino, format: formato).image { _ in draw(in: CGRect(origin: .zero, size: destino)) }
    }
}

// MARK: - Pantalla

struct AnalisisView: View {
    @State private var actual: ResultadoVARI?
    @State private var referencia: ResultadoVARI?
    @State private var verMapa = true
    @State private var camara = false
    @State private var elegida: PhotosPickerItem?
    @State private var calculando = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label {
                        Text("Índice de luz visible VARI, solo como demostración. El iPhone no capta infrarrojo, así que esto no es NDVI; el NDVI real lo da la cámara infrarroja de la Pi. Todo se calcula en el teléfono y no se sube nada.")
                    } icon: { Image(systemName: "info.circle.fill") }
                    .font(.footnote)
                    .foregroundStyle(.black)
                    .padding(12)
                    .background(amarillo, in: RoundedRectangle(cornerRadius: 12))

                    HStack(spacing: 10) {
                        Button { camara = true } label: {
                            Label("Tomar foto", systemImage: "camera.fill").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                        PhotosPicker(selection: $elegida, matching: .images) {
                            Label("Galería", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }

                    if calculando { HStack { ProgressView(); Text("Calculando…").foregroundStyle(.secondary) } }
                    if let error { Text(error).foregroundStyle(amarillo) }

                    if let a = actual {
                        resultado(a)
                    } else if !calculando {
                        consejos
                    }
                }
                .padding(16)
            }
            .background(fondo)
            .navigationTitle("Análisis")
            .fullScreenCover(isPresented: $camara) {
                CamaraPicker { analizar($0) }.ignoresSafeArea()
            }
            .onChange(of: elegida) { _, item in
                guard let item else { return }
                Task {
                    if let datos = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: datos) {
                        analizar(img)
                    } else {
                        error = "No se pudo abrir esa imagen."
                    }
                    elegida = nil
                }
            }
        }
    }

    @ViewBuilder
    private func resultado(_ a: ResultadoVARI) -> some View {
        Picker("Vista", selection: $verMapa) {
            Text("Mapa VARI").tag(true)
            Text("Original").tag(false)
        }
        .pickerStyle(.segmented)

        Image(uiImage: verMapa ? a.mapa : a.original)
            .resizable().scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel(verMapa ? "Mapa de colores del índice VARI" : "Foto original")

        // Leyenda
        VStack(alignment: .leading, spacing: 4) {
            LinearGradient(colors: [Color(red: 0.9, green: 0.24, blue: 0.16), Color(red: 0.9, green: 0.85, blue: 0.16),
                                    Color(red: 0, green: 0.78, blue: 0.16)], startPoint: .leading, endPoint: .trailing)
                .frame(height: 10).clipShape(Capsule())
            HStack {
                Text("Revisar"); Spacer(); Text("Sana")
            }
            .font(.caption).foregroundStyle(.secondary)
            Text("Gris: no es vegetación (suelo, maceta, cielo).").font(.caption).foregroundStyle(.secondary)
        }

        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            dato("Vegetación en la foto", String(format: "%.0f%%", a.vegetacion))
            dato("VARI promedio", String(format: "%.2f", a.promedio))
            dato("Vegetación a revisar", String(format: "%.0f%%", a.revisar))
            dato("Vegetación sana", String(format: "%.0f%%", 100 - a.revisar))
        }

        if let r = referencia, r.fecha != a.fecha {
            comparacion(r, a)
        }

        HStack(spacing: 10) {
            Button {
                referencia = a
            } label: {
                Label("Usar como referencia", systemImage: "pin").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            ShareLink(item: Image(uiImage: a.mapa), preview: SharePreview("Mapa VARI", image: Image(uiImage: a.mapa))) {
                Label("Guardar mapa", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
        }
        Text("«Usar como referencia» guarda esta foto para compararla con la siguiente (la misma planta otro día).")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func comparacion(_ r: ResultadoVARI, _ a: ResultadoVARI) -> some View {
        let cambio = r.promedio != 0 ? (a.promedio - r.promedio) / abs(r.promedio) * 100 : 0
        return VStack(alignment: .leading, spacing: 6) {
            Text("Comparación con la referencia").font(.headline)
            Text(String(format: "VARI promedio: %.2f → %.2f (%@%.0f%%)", r.promedio, a.promedio, cambio >= 0 ? "+" : "", cambio))
            Text(String(format: "Vegetación a revisar: %.0f%% → %.0f%%", r.revisar, a.revisar))
            Text(cambio <= -15 ? "Bajó de forma notable: conviene revisar esa zona."
                 : cambio >= 15 ? "Subió: la vegetación se ve más verde que en la referencia."
                 : "Sin cambio importante respecto a la referencia.")
                .foregroundStyle(cambio <= -15 ? amarillo : verde)
        }
        .font(.subheadline)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(carta, in: RoundedRectangle(cornerRadius: 12))
    }

    private func dato(_ titulo: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(valor).font(.title2.bold()).foregroundStyle(.white)
            Text(titulo).font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(carta, in: RoundedRectangle(cornerRadius: 12))
    }

    private var consejos: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cómo tomar la foto").font(.headline)
            Text("• De día y con luz pareja, sin sombras fuertes ni flash.")
            Text("• Pon juntas plantas sanas y plantas secas o amarillas para ver la diferencia.")
            Text("• Para comparar días, toma la foto desde el mismo lugar y a la misma hora.")
        }
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.85))
    }

    private func analizar(_ img: UIImage) {
        calculando = true
        error = nil
        Task {
            let r = await Task.detached(priority: .userInitiated) { AnalisisVARI.calcular(img) }.value
            calculando = false
            if let r {
                actual = r
                verMapa = true
            } else {
                error = "No se pudo analizar la imagen."
            }
        }
    }
}

/// Cámara del iPhone (UIImagePickerController), porque SwiftUI no trae una propia.
struct CamaraPicker: UIViewControllerRepresentable {
    let alTomar: (UIImage) -> Void
    @Environment(\.dismiss) private var cerrar

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let padre: CamaraPicker
        init(_ padre: CamaraPicker) { self.padre = padre }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { padre.alTomar(img) }
            padre.cerrar()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { padre.cerrar() }
    }
}
