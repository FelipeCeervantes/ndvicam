/// <reference path="../pb_data/types.d.ts" />
// Miniaturas 640x480 para la galeria y el admin (las fotos originales pesan ~550 KB cada una).
migrate((app) => {
  const collection = app.findCollectionByNameOrId("pbc_4022843975")
  for (const nombre of ["img_rgb", "img_ir"]) {
    collection.fields.getByName(nombre).thumbs = ["640x480"]
  }
  return app.save(collection)
}, (app) => {
  const collection = app.findCollectionByNameOrId("pbc_4022843975")
  for (const nombre of ["img_rgb", "img_ir"]) {
    collection.fields.getByName(nombre).thumbs = []
  }
  return app.save(collection)
})
