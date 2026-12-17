/// <reference path="../pb_data/types.d.ts" />
// Galeria publica: cualquiera puede listar y ver capturas sin iniciar sesion.
// Subir/editar sigue requiriendo la cuenta del dispositivo; borrar, superusuario.
migrate((app) => {
  const collection = app.findCollectionByNameOrId("pbc_4022843975")

  unmarshal({
    "listRule": "",
    "viewRule": ""
  }, collection)

  return app.save(collection)
}, (app) => {
  const collection = app.findCollectionByNameOrId("pbc_4022843975")

  unmarshal({
    "listRule": "@request.auth.id != \"\"",
    "viewRule": "@request.auth.id != \"\""
  }, collection)

  return app.save(collection)
})
