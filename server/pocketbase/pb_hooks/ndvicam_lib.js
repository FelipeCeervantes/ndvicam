// Modulo compartido por los hooks (los handlers de PocketBase no ven variables globales, por eso se usa require).
const SCRIPT = "/home/pi/Desktop/NDVIPhotos/ndvicam_subir.py"
const LOG = $os.getenv("NDVICAM_LOG") || "/home/pi/ndvicam_capturas.log"
const ALMACEN = $os.getenv("NDVICAM_ALMACEN") || "/home/pi/Desktop/NDVIPhotos/capturas"

module.exports = {
  // Lanza ndvicam_subir.py en segundo plano y regresa de inmediato.
  // Los valores van como argumentos posicionales de sh ($0..$4), nunca pegados al comando.
  // ponytail: flock -n descarta una toma si la camara ya esta ocupada; agregar una cola si hace falta encadenarlas.
  capturar: (sesion, parcela, pares, cada, notas) => {
    $os.cmd("sh", "-c",
      'nohup flock -n /tmp/ndvicam.lock python3 "$0" --sesion "$1" --parcela "$2" --pares "$3" --cada "$4" --notas "$5" >> ' + LOG + ' 2>&1 &',
      SCRIPT, String(sesion || ""), String(parcela || ""), String(pares), String(cada), String(notas || "").slice(0, 200)).run()
  },

  // Copia local de la Pi: las 4 carpetas mas recientes con sus archivos, total de pares y uso de la SD.
  almacen: () => {
    const salida = { ruta: ALMACEN, pares: 0, bytes: 0, carpetas: [], disco: "" }
    let entradas = []
    try { entradas = $os.readDir(ALMACEN).filter((d) => d.isDir()) } catch (_) { return salida }
    salida.pares = entradas.length
    const nombres = entradas.map((d) => d.name()).sort().reverse()
    for (const nombre of nombres) {
      let archivos = []
      try {
        archivos = $os.readDir(ALMACEN + "/" + nombre).map((f) => ({ nombre: f.name(), bytes: f.info().size() }))
      } catch (_) {}
      salida.bytes += archivos.reduce((s, f) => s + f.bytes, 0)
      if (salida.carpetas.length < 4) salida.carpetas.push({ nombre: nombre, archivos: archivos })
    }
    try {
      const df = toString($os.cmd("df", "-h", "/").output()).trim().split("\n").pop().split(/\s+/)
      salida.disco = `${df[2]} usados de ${df[1]} (${df[4]})`
    } catch (_) {}
    return salida
  },

  // Lineas del log de capturas a partir de `desde` (para mostrar en vivo lo que imprime el script).
  log: (desde) => {
    let lineas = []
    try { lineas = toString($os.readFile(LOG)).split("\n") } catch (_) {}
    if (lineas.length && lineas[lineas.length - 1] === "") lineas.pop()
    const inicio = Math.min(Math.max(0, desde), lineas.length)
    return { total: lineas.length, lineas: lineas.slice(inicio, inicio + 200) }
  },

  // Limita un numero al rango [min, max]; si no es numero usa `defecto`.
  rango: (valor, min, max, defecto) => {
    const n = Number(valor)
    return isFinite(n) ? Math.min(Math.max(n, min), max) : defecto
  },
}
