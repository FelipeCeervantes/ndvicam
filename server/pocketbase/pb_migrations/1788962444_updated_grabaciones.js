/// <reference path="../pb_data/types.d.ts" />
migrate((app) => {
  const collection = app.findCollectionByNameOrId("pbc_251324197")

  // add field
  collection.fields.addAt(1, new Field({
    "help": "",
    "hidden": false,
    "id": "file2904560743",
    "maxSelect": 0,
    "maxSize": 52428800,
    "mimeTypes": [],
    "name": "clip",
    "presentable": false,
    "protected": false,
    "required": false,
    "system": false,
    "thumbs": [],
    "type": "file"
  }))

  // add field
  collection.fields.addAt(2, new Field({
    "autogeneratePattern": "",
    "help": "",
    "hidden": false,
    "id": "text457564699",
    "max": 0,
    "min": 0,
    "name": "sesion",
    "pattern": "",
    "presentable": false,
    "primaryKey": false,
    "required": false,
    "system": false,
    "type": "text"
  }))

  // add field
  collection.fields.addAt(3, new Field({
    "help": "",
    "hidden": false,
    "id": "number413991743",
    "max": null,
    "min": null,
    "name": "secuencia",
    "onlyInt": false,
    "presentable": false,
    "required": false,
    "system": false,
    "type": "number"
  }))

  // add field
  collection.fields.addAt(4, new Field({
    "help": "",
    "hidden": false,
    "id": "number1267855334",
    "max": null,
    "min": null,
    "name": "duracion",
    "onlyInt": false,
    "presentable": false,
    "required": false,
    "system": false,
    "type": "number"
  }))

  // add field
  collection.fields.addAt(5, new Field({
    "help": "",
    "hidden": false,
    "id": "select3224809760",
    "maxSelect": 0,
    "name": "espectro",
    "presentable": false,
    "required": false,
    "system": false,
    "type": "select",
    "values": [
      "rgb",
      "ir"
    ]
  }))

  // add field
  collection.fields.addAt(6, new Field({
    "autogeneratePattern": "",
    "help": "",
    "hidden": false,
    "id": "text1702323080",
    "max": 0,
    "min": 0,
    "name": "notas",
    "pattern": "",
    "presentable": false,
    "primaryKey": false,
    "required": false,
    "system": false,
    "type": "text"
  }))

  return app.save(collection)
}, (app) => {
  const collection = app.findCollectionByNameOrId("pbc_251324197")

  // remove field
  collection.fields.removeById("file2904560743")

  // remove field
  collection.fields.removeById("text457564699")

  // remove field
  collection.fields.removeById("number413991743")

  // remove field
  collection.fields.removeById("number1267855334")

  // remove field
  collection.fields.removeById("select3224809760")

  // remove field
  collection.fields.removeById("text1702323080")

  return app.save(collection)
})
